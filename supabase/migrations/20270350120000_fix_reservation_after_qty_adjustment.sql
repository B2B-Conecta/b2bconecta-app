-- Corrección de Admin → Pedidos → Reserva tras aceptar un Ajuste de cantidad:
-- 1) `admin_propone_reserva_pedido`: resuelve la partida ancla a partir de las partidas
--    ACTIVAS del grupo de pedido y proveedor (no falla si `p_request_id` apunta a una
--    partida retirada por ajuste). Mantiene bloqueos reales: grupo cancelado, sin
--    mercancía activa (sum(cantidad) <= 0) o etapa no reservable (`en_transito`,
--    `enviado`, `entregado`).
-- 2) `aliado_respond_catalog_adjustment`: si al aceptar el ajuste existía una reserva
--    anterior (pendiente o aceptada) sobre las cantidades previas del grupo, conserva el
--    acuerdo previo en historial (`order_reservation_proposals.status = 'superseded'`) y
--    libera los campos de reserva de las partidas vigentes para solicitar nueva confirmación.

create or replace function public.admin_propone_reserva_pedido(
  p_request_id uuid,
  p_vence_fecha date
)
returns jsonb
language plpgsql
security definer
set search_path = 'public'
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_anchor uuid;
  v_active_count integer := 0;
  v_active_units integer := 0;
  v_has_blocked_stage boolean := false;
  v_today_ccs date := (now() at time zone 'America/Caracas')::date;
  v_expires_at timestamptz;
  v_existing public.order_reservation_proposals%rowtype;
  v_prop_id uuid;
  v_msg_id uuid;
  v_updated integer := 0;
  v_folio text;
  v_fecha_es text;
  v_locked boolean := false;
begin
  perform public._assert_administrador ();

  if p_vence_fecha is null then
    raise exception 'Indique la fecha de vencimiento de la reserva.'
      using errcode = 'P0001';
  end if;

  if p_vence_fecha < v_today_ccs then
    raise exception 'La fecha de vencimiento de la reserva no puede ser anterior a hoy.'
      using errcode = 'P0001';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  -- Bloquear filas activas del grupo de este proveedor y calcular ancla activa,
  -- conteo de mercancía vigente y etapas.
  perform 1
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
  for update;

  select
    count(*)::integer,
    coalesce(sum(tr.cantidad), 0)::integer,
    coalesce(bool_or(tr.status in ('en_transito', 'enviado', 'entregado')), false)
  into v_active_count, v_active_units, v_has_blocked_stage
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  if v_active_count = 0 then
    raise exception 'No se puede proponer reserva en un pedido cancelado.'
      using errcode = 'P0001';
  end if;

  if v_active_units <= 0 then
    raise exception 'No se puede proponer reserva sin mercancía activa.'
      using errcode = 'P0001';
  end if;

  if v_has_blocked_stage then
    raise exception 'La etapa actual del pedido no permite proponer reserva.'
      using errcode = 'P0001';
  end if;

  -- Ancla activa del grupo del proveedor (nunca una partida retirada/rechazada).
  select tr.id
    into v_anchor
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
  order by tr.created_at asc, tr.id asc
  limit 1;

  -- Si existe una reserva aceptada por el importador y aún vigente, está bloqueada.
  select exists (
    select 1
    from public.transaction_requests tr
    where tr.importador_id = v_imp
      and (
        tr.id = v_anchor
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
      and tr.status not in ('rechazado', 'cancelado')
      and tr.reserva_propuesta_estado = 'aceptada'
      and tr.reserva_vence_at is not null
      and tr.reserva_vence_at >= now()
  ) into v_locked;

  if v_locked then
    raise exception
      'La reserva ya fue aceptada por el importador y está bloqueada hasta su vencimiento.'
      using errcode = 'P0001';
  end if;

  -- Convención del proyecto: cierre del día en America/Caracas (23:59:59 VET).
  v_expires_at := ((p_vence_fecha::timestamp + time '23:59:59') at time zone 'America/Caracas');
  v_fecha_es := to_char(p_vence_fecha, 'DD/MM/YYYY');
  v_folio := public.mc_tr_notif_folio(coalesce(v_group, v_anchor));

  -- Idempotencia: si ya hay una propuesta pendiente vigente con la misma fecha, no duplicar.
  select * into v_existing
  from public.order_reservation_proposals p
  where p.importador_id = v_imp
    and p.status = 'pendiente'
    and (
      (v_group is not null and p.checkout_group_id = v_group)
      or (v_group is null and p.anchor_request_id = v_anchor)
    )
  order by p.created_at desc
  limit 1;

  if found and v_existing.proposed_date = p_vence_fecha then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'proposal_id', v_existing.id,
      'message_id', v_existing.message_id,
      'proposed_date', v_existing.proposed_date,
      'expires_at', v_existing.expires_at,
      'status', v_existing.status
    );
  end if;

  -- Reemplaza cualquier propuesta pendiente anterior de este grupo de proveedor.
  update public.order_reservation_proposals p
  set status = 'superseded'
  where p.importador_id = v_imp
    and p.status = 'pendiente'
    and (
      (v_group is not null and p.checkout_group_id = v_group)
      or (v_group is null and p.anchor_request_id = v_anchor)
    );

  insert into public.order_reservation_proposals (
    anchor_request_id,
    checkout_group_id,
    importador_id,
    proposed_date,
    expires_at,
    status,
    proposed_by
  )
  values (
    v_anchor,
    v_group,
    v_imp,
    p_vence_fecha,
    v_expires_at,
    'pendiente',
    v_uid
  )
  returning id into v_prop_id;

  -- Inserta tarjeta de propuesta en el chat privado Admin ↔ Importador del grupo exacto.
  insert into public.transaction_request_messages (
    transaction_request_id,
    author_id,
    author_role,
    body,
    audience
  )
  values (
    v_anchor,
    v_uid,
    'administrador',
    'Propuesta de reserva · vence ' || v_fecha_es || ' [reserva_propuesta:' || v_prop_id::text || ']',
    'admin_importador'
  )
  returning id into v_msg_id;

  update public.order_reservation_proposals
  set message_id = v_msg_id
  where id = v_prop_id;

  update public.transaction_requests tr
  set
    reserva_propuesta_id = v_prop_id,
    reserva_propuesta_estado = 'pendiente',
    reserva_propuesta_vence_at = v_expires_at,
    reserva_propuesta_respondida_at = null,
    reserva_propuesta_rechazo_nota = null,
    updated_at = now()
  where tr.importador_id = v_imp
    and (
      tr.id = v_anchor
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  get diagnostics v_updated = row_count;

  -- Aviso deduplicado al importador apuntando al chat privado del grupo correcto.
  perform public.mc_insert_notification_dedup(
    v_imp,
    'Propuesta de reserva de B2B Conecta',
    format(
      'B2B Conecta propone vencer la reserva del pedido #%s el %s. Acepte o rechace en el chat privado.',
      v_folio,
      v_fecha_es
    ),
    'reserva_propuesta',
    v_anchor::text,
    'admin_importador',
    'reserva_propuesta:' || v_prop_id::text
  );

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'updated', v_updated,
    'proposal_id', v_prop_id,
    'message_id', v_msg_id,
    'proposed_date', p_vence_fecha,
    'expires_at', v_expires_at,
    'status', 'pendiente'
  );
end;
$$;

-- Actualizar `aliado_respond_catalog_adjustment` para invalidar (y conservar en historial)
-- cualquier reserva previa que cubría cantidades distintas al nuevo ajuste aceptado.
create or replace function public.aliado_respond_catalog_adjustment(
  p_proposal_id uuid,
  p_accept boolean,
  p_expected jsonb
)
returns void
language plpgsql
security definer
set search_path = 'public'
as $$
declare
  v_user uuid := auth.uid();
  v_prop public.order_proposal_catalog%rowtype;
  v_line public.transaction_requests%rowtype;
  v_anchor public.transaction_requests%rowtype;
  v_inserted_id uuid;
  v_first_inserted_id uuid;
  saved jsonb;
  v_live jsonb;
  quantities jsonb;
  additions jsonb;
  item jsonb;
  group_id uuid;
  v_ratio numeric;
begin
  if p_accept is null or not exists (
    select 1 from public.profiles where id = v_user and role = 'aliado'
  ) then
    raise exception 'Respuesta inválida.';
  end if;

  select * into v_prop
  from public.order_proposal_catalog
  where proposal_id = p_proposal_id and buyer_id = v_user
  for update;

  if not found then
    raise exception 'Propuesta no disponible.';
  end if;

  if (p_accept and v_prop.status = 'aceptado')
     or (not p_accept and v_prop.status = 'rechazado_aliado') then
    return;
  end if;

  if v_prop.status <> 'pendiente_aliado' then
    raise exception 'Esta propuesta ya no está vigente para responder (estado: %).', v_prop.status;
  end if;

  saved := v_prop.items;
  if saved is null or saved is distinct from p_expected then
    raise exception 'Actualice el detalle de la propuesta.';
  end if;

  if p_accept then
    select * into strict v_anchor
    from transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id
      and aliado_id = v_user
    order by id limit 1 for update;

    select jsonb_object_agg(id::text, qty_adjustment_offered)
      into quantities
    from transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id;

    select coalesce(jsonb_object_agg(
      x ->> 'id',
      case when x ? 'replaces'
        then jsonb_build_object('qty', x -> 'qty', 'replaces', x -> 'replaces')
        else x -> 'qty' end
    ), '{}') into additions
    from jsonb_array_elements(saved -> 'items') x;

    perform id from public.products where id in (
      select key::uuid from jsonb_each(additions)
    ) order by id for update;

    v_live := public.order_proposal_quote(v_anchor.id, quantities, additions);
    if v_live is distinct from saved or (v_live -> 'issues') <> '[]'::jsonb then
      raise exception 'El stock, el precio o las condiciones cambiaron. Rechace esta propuesta para que B2B la actualice.';
    end if;

    group_id := coalesce(v_anchor.checkout_group_id, v_anchor.id);
    perform set_config('b2b.applying_approved_qty_adjustment', 'true', true);
    perform set_config(
      'b2b.checkout_delivery_v2',
      jsonb_build_object(
        'user_id', v_user,
        'suppliers', jsonb_build_object(
          v_anchor.importador_id::text,
          jsonb_build_object(
            'mode', v_anchor.customer_delivery_mode,
            'location_id', v_anchor.customer_pickup_location_id,
            'snapshot', v_anchor.customer_delivery_snapshot
          )
        )
      )::text,
      true
    );

    for item in select value from jsonb_array_elements(saved -> 'items') loop
      insert into public.transaction_requests (
        aliado_id, importador_id, product_id, status, cantidad,
        precio_total_usd, precio_base_aliado_total, precio_unitario_proveedor, precio_unitario_aliado,
        destino_entrega_usa_perfil, destino_entrega_texto, destino_entrega_maps_url, checkout_group_id,
        discount_rules, commission_rate_snapshot, promo_campaign_id, importer_carrier_id,
        importer_carrier_driver_id, metodo_pago_moneda, tasa_bcv_aplicada, total_ref, total_bs,
        customer_delivery_mode, customer_pickup_location_id, customer_delivery_snapshot,
        pickup_location_id, pickup_location_mode, pickup_carrier_id,
        pickup_label, pickup_direccion, pickup_ciudad, pickup_estado, pickup_maps_url,
        minorista_pago_condicion, proveedor_pago_condicion
      )
      select
        v_user, v_anchor.importador_id, (item ->> 'id')::uuid, 'pendiente', q,
        round((item ->> 'usd')::numeric * q, 4),
        round((item ->> 'usd')::numeric * q, 4),
        (item ->> 'base')::numeric,
        (item ->> 'usd')::numeric,
        v_anchor.destino_entrega_usa_perfil, v_anchor.destino_entrega_texto,
        v_anchor.destino_entrega_maps_url, group_id,
        jsonb_build_object(
          'checkout_pricing_version', 1,
          'checkout_payment_currency', v_anchor.metodo_pago_moneda,
          'checkout_ref_unit', r,
          'checkout_usd_unit', (item ->> 'usd')::numeric
        ),
        v_anchor.commission_rate_snapshot, (item ->> 'campaign_id')::uuid,
        v_anchor.importer_carrier_id, v_anchor.importer_carrier_driver_id,
        v_anchor.metodo_pago_moneda, v_anchor.tasa_bcv_aplicada,
        round(r * q, 2),
        case when v_anchor.tasa_bcv_aplicada is not null
          then round(r * q * v_anchor.tasa_bcv_aplicada, 2)
          else null end,
        v_anchor.customer_delivery_mode, v_anchor.customer_pickup_location_id, v_anchor.customer_delivery_snapshot,
        v_anchor.pickup_location_id, v_anchor.pickup_location_mode, v_anchor.pickup_carrier_id,
        v_anchor.pickup_label, v_anchor.pickup_direccion, v_anchor.pickup_ciudad, v_anchor.pickup_estado, v_anchor.pickup_maps_url,
        v_anchor.minorista_pago_condicion, v_anchor.proveedor_pago_condicion
      from (
        select (item ->> 'qty')::integer q,
               (item ->> 'ref')::numeric r
      ) prices
      returning id into v_inserted_id;

      if v_first_inserted_id is null then
        v_first_inserted_id := v_inserted_id;
      end if;
    end loop;
  end if;

  for v_line in
    select * from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id
      and aliado_id = v_user
    order by id for update
  loop
    if v_anchor.id is null or v_anchor.qty_adjustment_offered = 0 then
      v_anchor := v_line;
    end if;
    if v_line.status <> 'pendiente'
       or v_line.qty_adjustment_status is distinct from 'pendiente_aliado'
       or v_line.qty_adjustment_solicitada_snapshot is distinct from v_line.cantidad
       or v_line.qty_adjustment_offered is null then
      raise exception 'El pedido cambió. Actualice la ficha.';
    end if;

    if not p_accept then
      update public.transaction_requests
      set qty_adjustment_status = 'rechazado_aliado',
          updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = v_line.cantidad then
      update public.transaction_requests
      set checkout_group_id = case when additions <> '{}'::jsonb then group_id else checkout_group_id end,
          proposal_catalog_summary = null,
          qty_adjustment_proposal_id = null,
          qty_adjustment_status = null,
          qty_adjustment_offered = null,
          qty_adjustment_note = null,
          qty_adjustment_solicitada_snapshot = null,
          updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = 0 then
      update public.transaction_requests
      set proposal_catalog_summary = null,
          qty_adjustment_proposal_id = null,
          qty_adjustment_status = 'aceptado',
          status = 'rechazado',
          at_rechazado = now(),
          importador_cancelacion_motivo = 'Producto sin disponibilidad en el ajuste aceptado.',
          original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id, group_id),
          checkout_group_id = null,
          updated_at = now()
      where id = v_line.id;
    else
      v_ratio := v_line.qty_adjustment_offered::numeric / v_line.cantidad;
      update public.transaction_requests
      set checkout_group_id = case when additions <> '{}'::jsonb then group_id else checkout_group_id end,
          proposal_catalog_summary = null,
          qty_adjustment_proposal_id = null,
          qty_adjustment_status = 'aceptado',
          cantidad = v_line.qty_adjustment_offered,
          precio_total_usd = round(v_line.precio_total_usd * v_ratio, 4),
          precio_base_aliado_total = round(coalesce(v_line.precio_base_aliado_total, v_line.precio_total_usd) * v_ratio, 4),
          precio_unitario_proveedor = round(v_line.precio_total_usd / v_line.cantidad, 6),
          precio_unitario_aliado = round(coalesce(v_line.precio_base_aliado_total, v_line.precio_total_usd) / v_line.cantidad, 6),
          total_ref = case when v_line.total_ref is not null then round(v_line.total_ref * v_ratio, 2) else null end,
          total_bs = case when v_line.total_bs is not null then round(v_line.total_bs * v_ratio, 2) else null end,
          updated_at = now()
      where id = v_line.id;
    end if;
  end loop;

  if v_anchor.id is null then
    raise exception 'La propuesta ya no está pendiente.';
  end if;

  if p_accept and v_anchor.qty_adjustment_offered = 0 and v_first_inserted_id is not null then
    select * into v_anchor from public.transaction_requests where id = v_first_inserted_id;
  end if;

  -- Si existía una reserva anterior (pendiente o aceptada) sobre las cantidades previas,
  -- conservar el acuerdo anterior en historial (`superseded`) y exigir nueva confirmación.
  if p_accept then
    update public.order_reservation_proposals p
    set status = 'superseded'
    where p.importador_id = v_anchor.importador_id
      and p.status in ('pendiente', 'aceptada')
      and (
        (group_id is not null and p.checkout_group_id = group_id)
        or (group_id is null and p.anchor_request_id = v_anchor.id)
      );

    update public.transaction_requests tr
    set
      reserva_confirmada_at = null,
      reserva_vence_at = null,
      reserva_confirmada_por = null,
      reserva_nota = null,
      reserva_propuesta_id = null,
      reserva_propuesta_estado = null,
      reserva_propuesta_vence_at = null,
      reserva_propuesta_respondida_at = null,
      reserva_propuesta_rechazo_nota = null,
      updated_at = now()
    where tr.importador_id = v_anchor.importador_id
      and (
        tr.id = v_anchor.id
        or (
          group_id is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = group_id
        )
      )
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.reserva_propuesta_id is not null
        or tr.reserva_propuesta_estado is not null
        or tr.reserva_vence_at is not null
        or tr.reserva_confirmada_at is not null
      );
  end if;

  update public.order_proposal_catalog
  set status = case when p_accept then 'aceptado' else 'rechazado_aliado' end,
      responded_by = v_user,
      responded_at = now()
  where proposal_id = p_proposal_id;

  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, body, audience
  ) values (
    v_anchor.id, v_user, 'aliado',
    case when p_accept
      then 'La tienda aceptó el ajuste de cantidad. Las partidas fueron actualizadas.'
      else 'La tienda rechazó el ajuste de cantidad. Se conservan las cantidades originales para revisión de B2B Conecta.'
    end,
    'admin_aliado'
  );

  insert into public.notifications (
    user_id, title, body, type, related_id, channel_audience, dedup_key
  )
  select
    p.id,
    case when p_accept then 'Ajuste de cantidad aceptado' else 'Ajuste de cantidad rechazado' end,
    case when p_accept
      then 'El aliado aceptó el ajuste de cantidad. Las partidas quedaron actualizadas.'
      else 'El aliado rechazó el ajuste de cantidad. Las cantidades originales se conservan; decide cómo continuar.'
    end,
    'envio',
    v_anchor.id::text,
    'admin_aliado',
    'qty_adj_resp:' || p_proposal_id::text || ':' || p.id::text
  from public.profiles p
  where p.role = 'administrador';

  if p_accept then
    insert into public.notifications (
      user_id, title, body, type, related_id, channel_audience, dedup_key
    ) values (
      v_anchor.importador_id,
      'Ajuste de cantidad confirmado por B2B',
      'B2B Conecta confirmó las cantidades ajustadas del pedido.',
      'envio',
      v_anchor.id::text,
      'admin_importador',
      'qty_adj_imp_ok:' || p_proposal_id::text
    );
  end if;
end;
$$;
