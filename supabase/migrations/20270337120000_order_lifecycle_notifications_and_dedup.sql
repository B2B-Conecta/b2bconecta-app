-- Notificaciones completas del ciclo de vida del pedido intermediado + deduplicación
-- por grupo de proveedor y reintento + badges activos fuera de «Por gestionar».
--
-- Alcance:
-- 1) Ancla exacta por grupo de proveedor (`mc_tr_group_anchor_line_id`) para que
--    en pedidos multiproveedor cada aviso abra el grupo afectado sin suprimir
--    eventos de otro proveedor del mismo carrito.
-- 2) Transiciones logísticas completas (`mc_notify_tr_insert`, `mc_notify_tr_status_changed`,
--    `mc_notify_tr_carrier_y_flete`, `mc_notify_tr_pago_y_factura`, incidencias de
--    entrega fallida y cancelaciones) con privacidad H-01/H-02 («Almacén [Estado]»
--    para el Aliado; sin PII minorista para el Importador).
-- 3) Eliminación de avisos duplicados por partida/reintento en cancelaciones y RPCs.
-- 4) `count_order_badge` actualizado para reflejar pedidos que requieren atención
--    incluso después de salir de `pendiente` («Por gestionar»).
-- 5) `REPLICA IDENTITY FULL` en `public.notifications` para Realtime UPDATE/DELETE
--    filtrado por `user_id` entre sesiones simultáneas.

alter table public.notifications replica identity full;

-- ---------------------------------------------------------------------------
-- 1) Ancla determinística por grupo de proveedor (línea representante del grupo)
-- ---------------------------------------------------------------------------
create or replace function public.mc_tr_group_anchor_line_id (
  p_row public.transaction_requests
)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (
      select tr.id
      from public.transaction_requests tr
      where tr.importador_id = p_row.importador_id
        and (
          tr.id = p_row.id
          or (
            coalesce(p_row.checkout_group_id, p_row.original_checkout_group_id) is not null
            and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) =
                coalesce(p_row.checkout_group_id, p_row.original_checkout_group_id)
          )
        )
      order by tr.created_at asc nulls last, tr.id asc
      limit 1
    ),
    p_row.id
  );
$$;

revoke all on function public.mc_tr_group_anchor_line_id (public.transaction_requests)
  from public;

create or replace function public.mc_tr_group_anchor_line_id (
  p_request_id uuid
)
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_row public.transaction_requests%rowtype;
begin
  select * into v_row
  from public.transaction_requests tr
  where tr.id = p_request_id;
  if not found then
    return p_request_id;
  end if;
  return public.mc_tr_group_anchor_line_id(v_row);
end;
$$;

revoke all on function public.mc_tr_group_anchor_line_id (uuid) from public;
grant execute on function public.mc_tr_group_anchor_line_id (uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- 2) Nuevo pedido (`INSERT`): Admin + Importador + confirmación al Aliado
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_tr_insert ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado_name text;
  v_imp_name text;
  v_warehouse text;
  v_product text;
  v_group_anchor text;
  v_checkout_anchor text;
  v_qty integer;
  v_total numeric;
  v_folio text;
begin
  perform set_config ('row_security', 'off', true);

  -- Un aviso por grupo de proveedor del carrito (no por cada partida).
  if new.checkout_group_id is not null then
    if exists (
      select 1
      from public.transaction_requests tr
      where tr.checkout_group_id = new.checkout_group_id
        and tr.importador_id = new.importador_id
        and tr.id <> new.id
    ) then
      return new;
    end if;
  end if;

  select nullif (btrim (p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  select nullif (btrim (p.business_name), '')
    into v_imp_name
  from public.profiles p
  where p.id = new.importador_id;

  v_warehouse := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');
  v_product := public.mc_tr_product_label (new);
  v_group_anchor := public.mc_tr_group_anchor_line_id (new)::text;
  v_checkout_anchor := coalesce (new.checkout_group_id, new.id)::text;
  v_qty := coalesce (new.cantidad, 0);
  v_total := round (coalesce (new.precio_total_usd, 0)::numeric, 2);
  v_folio := public.mc_tr_notif_folio (coalesce (new.checkout_group_id, new.id));

  -- 1) Administración: apunta a la línea ancla del proveedor afectado.
  perform public.mc_notify_all_admins_dedup (
    'Nuevo pedido intermediado',
    format (
      'La tienda %s solicitó «%s» hacia %s (pedido #%s — %s uds · %s REF). '
      'Gestione reserva, chat privado y avance en Pedidos.',
      coalesce (v_aliado_name, 'minorista'),
      v_product,
      coalesce (v_imp_name, 'proveedor'),
      v_folio,
      v_qty,
      v_total
    ),
    'supervision',
    v_group_anchor,
    null,
    'tr_insert:admin:' || v_group_anchor
  );

  -- 2) Importador del grupo: sin PII del minorista.
  perform public.mc_insert_notification_dedup (
    new.importador_id,
    'B2B Conecta solicita confirmar el pedido',
    format (
      'B2B Conecta solicita confirmar el pedido #%s — %s uds · %s REF. '
      'Conserve disponibilidad; Administración coordinará reserva, factura y retiro.',
      v_folio,
      v_qty,
      v_total
    ),
    'pedido',
    v_group_anchor,
    null,
    'tr_insert:imp:' || v_group_anchor
  );

  -- 3) Aliado: confirmación única del pedido enviado (con «Almacén [Estado]»).
  perform public.mc_insert_notification_dedup (
    new.aliado_id,
    format ('Pedido #%s registrado', v_folio),
    format (
      'Recibimos su pedido #%s hacia %s. B2B Conecta coordinará la confirmación y el envío.',
      v_folio,
      v_warehouse
    ),
    'pedido',
    v_checkout_anchor,
    null,
    'tr_insert:aliado:' || v_checkout_anchor
  );

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3) Transiciones logísticas reales (`UPDATE OF status`):
--    en_preparacion · pedido_listo · en_transito · entregado · rechazado
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_tr_status_changed ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_warehouse text;
  v_imp_real_name text;
  v_aliado_name text;
  v_carrier_name text;
  v_group_anchor text;
  v_product text;
  v_folio text;
  v_has_carriers boolean;
  v_motivo text;
begin
  perform set_config ('row_security', 'off', true);

  if tg_op <> 'UPDATE' then
    return new;
  end if;

  if old.status is not distinct from new.status then
    return new;
  end if;

  -- Evita duplicados por partida dentro del mismo grupo de proveedor.
  if not public.mc_tr_is_notification_anchor_row (new, 'aliado_importador') then
    return new;
  end if;

  v_warehouse := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');

  select nullif(btrim(p.business_name), '')
    into v_imp_real_name
  from public.profiles p
  where p.id = new.importador_id;

  select nullif(btrim(p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  select nullif(btrim(coalesce(new.carrier_company_name_snapshot, ic.company_name)), '')
    into v_carrier_name
  from public.importer_carriers ic
  where ic.id = new.importer_carrier_id;

  if v_carrier_name is null then
    v_carrier_name := nullif(btrim(coalesce(new.carrier_company_name_snapshot, '')), '');
  end if;

  v_group_anchor := public.mc_tr_group_anchor_line_id (new)::text;
  v_product := public.mc_tr_product_label (new);
  v_folio := public.mc_tr_notif_folio (
    coalesce (new.checkout_group_id, new.original_checkout_group_id, new.id)
  );
  v_has_carriers := public.motoconecta_importador_has_active_carriers (new.importador_id);

  -- ── A) En preparación ───────────────────────────────────────────────────
  if new.status = 'en_preparacion'::text then
    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      'Pedido en preparación',
      format(
        '%s confirmó el pedido #%s y está preparando %s.',
        v_warehouse,
        v_folio,
        v_product
      ),
      'pedido',
      v_group_anchor,
      null,
      'tr_status:en_preparacion:aliado:' || v_group_anchor
    );

    perform public.mc_insert_notification_dedup (
      new.importador_id,
      'Pedido en preparación',
      format(
        'B2B Conecta pasó el pedido #%s a preparación (%s). Aliste la mercancía y adjunte su factura a B2B Conecta.',
        v_folio,
        v_product
      ),
      'pedido',
      v_group_anchor,
      null,
      'tr_status:en_preparacion:imp:' || v_group_anchor
    );

  -- ── B) Listo para despacho ──────────────────────────────────────────────
  elsif new.status = 'pedido_listo'::text then
    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      'Listo para despacho',
      case
        when v_has_carriers then format(
          'Su pedido #%s (%s) está listo para despacho en %s. B2B Conecta coordinará el envío.',
          v_folio,
          v_product,
          v_warehouse
        )
        else format(
          'Su pedido #%s (%s) está listo para despacho en %s.',
          v_folio,
          v_product,
          v_warehouse
        )
      end,
      'pedido',
      v_group_anchor,
      null,
      'tr_status:pedido_listo:aliado:' || v_group_anchor
    );

    perform public.mc_insert_notification_dedup (
      new.importador_id,
      'Pedido listo para despacho',
      format(
        'B2B Conecta marcó el pedido #%s (%s) listo para despacho. Administración coordinará transporte y retiro.',
        v_folio,
        v_product
      ),
      'pedido',
      v_group_anchor,
      null,
      'tr_status:pedido_listo:imp:' || v_group_anchor
    );

  -- ── C) En tránsito / enviado ────────────────────────────────────────────
  elsif new.status in ('en_transito'::text, 'enviado'::text) then
    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      'Pedido en tránsito',
      case
        when v_carrier_name is not null then format(
          '%s despachó el pedido #%s (%s) con %s. Va en camino.',
          v_warehouse,
          v_folio,
          v_product,
          v_carrier_name
        )
        else format(
          '%s despachó el pedido #%s (%s). Va en camino.',
          v_warehouse,
          v_folio,
          v_product
        )
      end,
      'envio',
      v_group_anchor,
      null,
      'tr_status:en_transito:aliado:' || v_group_anchor
    );

    perform public.mc_insert_notification_dedup (
      new.importador_id,
      'Pedido en tránsito',
      format(
        'B2B Conecta registró el despacho del pedido #%s (%s).',
        v_folio,
        v_product
      ),
      'envio',
      v_group_anchor,
      null,
      'tr_status:en_transito:imp:' || v_group_anchor
    );

  -- ── D) Entregado (recepción física confirmada) ──────────────────────────
  elsif new.status = 'entregado'::text then
    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      'Pedido recibido',
      format(
        'Confirmó la recepción del pedido #%s (%s) de %s. Durante 7 días puede registrar una devolución o queja desde el detalle.',
        v_folio,
        v_product,
        v_warehouse
      ),
      'pedido',
      v_group_anchor,
      null,
      'tr_status:entregado:aliado:' || v_group_anchor
    );

    perform public.mc_insert_notification_dedup (
      new.importador_id,
      'Pedido entregado',
      format(
        'B2B Conecta confirmó la entrega física del pedido #%s (%s).',
        v_folio,
        v_product
      ),
      'pedido',
      v_group_anchor,
      null,
      'tr_status:entregado:imp:' || v_group_anchor
    );

    perform public.mc_notify_all_admins_dedup (
      'Entrega física confirmada',
      format(
        'Se confirmó la recepción del pedido #%s (%s · %s). Revise cobro al minorista e hitos de cierre.',
        v_folio,
        coalesce(v_aliado_name, 'tienda minorista'),
        coalesce(v_imp_real_name, 'proveedor')
      ),
      'supervision',
      v_group_anchor,
      null,
      'tr_status:entregado:admin:' || v_group_anchor
    );

  -- ── E) Cancelado / rechazado ────────────────────────────────────────────
  elsif new.status = 'rechazado'::text then
    if coalesce(new.anulado_por_motolink, false) then
      v_motivo := nullif(btrim(coalesce(new.motolink_anulacion_motivo, '')), '');

      perform public.mc_insert_notification_dedup (
        new.aliado_id,
        'Pedido anulado por B2B Conecta',
        format(
          'B2B Conecta anuló el pedido #%s (%s · %s).%s',
          v_folio,
          v_product,
          v_warehouse,
          case when v_motivo is not null then ' Motivo: ' || left(v_motivo, 140) else ' Revise el motivo en el detalle.' end
        ),
        'pedido',
        v_group_anchor,
        null,
        'tr_status:cancel_admin:aliado:' || v_group_anchor
      );

      perform public.mc_insert_notification_dedup (
        new.importador_id,
        'Pedido anulado por B2B Conecta',
        format(
          'B2B Conecta anuló el pedido #%s (%s).%s',
          v_folio,
          v_product,
          case when v_motivo is not null then ' Motivo: ' || left(v_motivo, 140) else ' Revise el motivo en el detalle.' end
        ),
        'pedido',
        v_group_anchor,
        null,
        'tr_status:cancel_admin:imp:' || v_group_anchor
      );

    elsif coalesce(new.cancelado_por_aliado, false) then
      v_motivo := nullif(btrim(coalesce(new.aliado_cancelacion_motivo, '')), '');

      perform public.mc_insert_notification_dedup (
        new.importador_id,
        'Pedido cancelado',
        format(
          'El pedido #%s (%s) fue cancelado antes de facturación.%s',
          v_folio,
          v_product,
          case when v_motivo is not null then ' Motivo: ' || left(v_motivo, 140) else '' end
        ),
        'pedido',
        v_group_anchor,
        null,
        'tr_status:cancel_aliado:imp:' || v_group_anchor
      );

      perform public.mc_notify_all_admins_dedup (
        'Cancelación por tienda minorista',
        format(
          'La tienda %s canceló el pedido #%s (%s · %s).%s',
          coalesce(v_aliado_name, 'minorista'),
          v_folio,
          v_product,
          coalesce(v_imp_real_name, 'proveedor'),
          case when v_motivo is not null then ' Motivo: ' || left(v_motivo, 140) else '' end
        ),
        'supervision',
        v_group_anchor,
        null,
        'tr_status:cancel_aliado:admin:' || v_group_anchor
      );

    elsif nullif(btrim(coalesce(new.importador_cancelacion_motivo, '')), '') is not null then
      v_motivo := btrim(new.importador_cancelacion_motivo);

      perform public.mc_insert_notification_dedup (
        new.aliado_id,
        'Pedido cancelado por el almacén',
        format(
          '%s canceló el pedido #%s (%s). Motivo: %s',
          v_warehouse,
          v_folio,
          v_product,
          left(v_motivo, 140)
        ),
        'pedido',
        v_group_anchor,
        null,
        'tr_status:cancel_imp:aliado:' || v_group_anchor
      );

      perform public.mc_notify_all_admins_dedup (
        'Cancelación por proveedor',
        format(
          '%s canceló el pedido #%s (%s · tienda %s). Motivo: %s',
          coalesce(v_imp_real_name, 'El proveedor'),
          v_folio,
          v_product,
          coalesce(v_aliado_name, 'minorista'),
          left(v_motivo, 140)
        ),
        'supervision',
        v_group_anchor,
        null,
        'tr_status:cancel_imp:admin:' || v_group_anchor
      );

    else
      perform public.mc_insert_notification_dedup (
        new.aliado_id,
        'Pedido cancelado',
        format(
          'El pedido #%s (%s · %s) fue cerrado como cancelado. Revíselo en Pedidos.',
          v_folio,
          v_product,
          v_warehouse
        ),
        'pedido',
        v_group_anchor,
        null,
        'tr_status:cancel_generic:aliado:' || v_group_anchor
      );

      perform public.mc_notify_all_admins_dedup (
        'Pedido cancelado',
        format(
          'El pedido #%s (%s · %s) cambió a cancelado.',
          v_folio,
          coalesce(v_aliado_name, 'minorista'),
          coalesce(v_imp_real_name, 'proveedor')
        ),
        'supervision',
        v_group_anchor,
        null,
        'tr_status:cancel_generic:admin:' || v_group_anchor
      );
    end if;
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4) Eliminar notificaciones duplicadas por partida en RPCs de cancelación
-- ---------------------------------------------------------------------------
create or replace function public._admin_anula_pedido_por_motolink_interno (
  p_request_id uuid,
  p_motivo text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_status text;
  v_motivo text := btrim(coalesce(p_motivo, ''));
  v_tr public.transaction_requests%rowtype;
  v_anchor uuid;
begin
  if v_uid is null then
    raise exception 'No hay sesión activa';
  end if;

  select role
    into v_role
  from public.profiles
  where id = v_uid
    and deactivated_at is null;

  if v_role is distinct from 'administrador' then
    raise exception 'Solo personal B2B Conecta puede anular pedidos';
  end if;

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  if length(v_motivo) < 3 then
    raise exception 'Indique un motivo de anulación de al menos 3 caracteres';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update of tr;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  v_status := v_tr.status;
  if v_status in ('pendiente', 'entregado', 'rechazado') then
    raise exception
      'Solo se puede anular pedidos en curso (no pendientes de primera gestión, ni entregados ni ya cerrados)';
  end if;

  v_anchor := public.mc_tr_group_anchor_line_id(v_tr);

  update public.transaction_requests
  set
    status = 'rechazado',
    at_rechazado = now(),
    anulado_por_motolink = true,
    motolink_anulacion_motivo = v_motivo,
    updated_at = now()
  where id = p_request_id;

  -- Un registro de auditoría en cada canal privado del grupo (evita N mensajes por N partidas).
  if p_request_id = v_anchor then
    insert into public.transaction_request_messages (
      transaction_request_id,
      author_id,
      author_role,
      audience,
      body
    )
    values
      (
        p_request_id,
        v_uid,
        'administrador',
        'admin_aliado',
        format('Pedido anulado por B2B Conecta. Motivo: %s', v_motivo)
      ),
      (
        p_request_id,
        v_uid,
        'administrador',
        'admin_importador',
        format('Pedido anulado por B2B Conecta. Motivo: %s', v_motivo)
      );
  end if;
  -- Las notificaciones deduplicadas se emiten automáticamente vía trg_mc_notify_tr_status.
end;
$$;

revoke all on function public._admin_anula_pedido_por_motolink_interno (uuid, text)
  from public, anon, authenticated, service_role;

create or replace function public.admin_anula_pendientes_cuenta_suspendida(
  p_request_ids uuid[],
  p_motivo text
)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_admin uuid := auth.uid();
  v_motivo text := btrim(coalesce(p_motivo, ''));
  v_buyer uuid;
  v_group uuid;
  v_count integer;
begin
  if not exists (
    select 1 from public.profiles p
    where p.id = v_admin and p.role = 'administrador'
      and p.deactivated_at is null
      and p.account_access_status is distinct from 'rejected'
  ) then
    raise exception 'Solo un administrador activo puede anular estos pedidos.'
      using errcode = '42501';
  end if;

  if coalesce(cardinality(p_request_ids), 0) = 0
      or length(v_motivo) not between 3 and 4000 then
    raise exception 'Selecciona las partidas e indica un motivo de entre 3 y 4000 caracteres.';
  end if;

  select tr.aliado_id, coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id)
  into v_buyer, v_group
  from public.transaction_requests tr
  where tr.id = p_request_ids[1];

  perform 1 from public.profiles p
  where p.id = v_buyer and p.role = 'aliado'
    and p.account_access_status = 'rejected' and p.deactivated_at is null
  for share;
  if not found then
    raise exception 'La cuenta del minorista ya no está suspendida o el pedido no existe.';
  end if;

  perform 1 from public.transaction_requests tr
  where tr.aliado_id = v_buyer
    and coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id) = v_group
  order by tr.id
  for update;

  select count(*) into v_count
  from public.transaction_requests tr
  where tr.id = any(p_request_ids) and tr.aliado_id = v_buyer
    and coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id) = v_group
    and tr.status = 'pendiente';
  if v_count <> cardinality(p_request_ids) then
    raise exception 'Las partidas deben pertenecer al mismo pedido y seguir pendientes. Actualiza el listado.';
  end if;

  if exists (
    select 1
    from public.transaction_requests tr
    where tr.aliado_id = v_buyer
      and coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id) = v_group
      and tr.importador_id in (
        select selected.importador_id
        from public.transaction_requests selected
        where selected.id = any(p_request_ids)
      )
      and (
        nullif(btrim(tr.proveedor_factura_storage_path), '') is not null
        or tr.proveedor_factura_submitted_at is not null
        or nullif(btrim(tr.comprobante_pago_storage_path), '') is not null
        or tr.comprobante_pago_submitted_at is not null
        or tr.pago_aprobado_at is not null
        or btrim(tr.pago_estado_revision) in ('en_revision', 'aprobado')
        or nullif(btrim(to_jsonb(tr) ->> 'efectivo_respaldo_storage_path'), '') is not null
        or (to_jsonb(tr) ->> 'efectivo_respaldo_submitted_at') is not null
        or nullif(btrim(tr.flete_factura_storage_path), '') is not null
        or tr.flete_factura_submitted_at is not null
        or nullif(btrim(tr.flete_comprobante_pago_storage_path), '') is not null
        or tr.flete_comprobante_submitted_at is not null
        or tr.flete_pago_aprobado_at is not null
        or btrim(tr.flete_pago_estado_revision) in ('en_revision', 'aprobado')
        or tr.credito_aplicado_monto > 0
      )
  ) then
    raise exception 'Uno de los proveedores seleccionados tiene una factura o un pago registrado. Actualiza el listado.';
  end if;

  perform 1 from public.products p
  where p.id in (
    select tr.product_id from public.transaction_requests tr
    where tr.id = any(p_request_ids) and tr.checkout_stock_debited_qty > 0
  )
  order by p.id
  for no key update;

  update public.transaction_requests
  set status = 'rechazado',
      at_rechazado = now(),
      updated_at = now(),
      anulado_por_motolink = true,
      motolink_anulacion_motivo = v_motivo
  where id = any(p_request_ids);

  -- Un mensaje por grupo de proveedor y canal privado.
  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, audience, body
  )
  select distinct on (tr.importador_id)
    tr.id, v_admin, 'administrador', aud.audience,
    format('Pedido anulado por B2B Conecta. Motivo: %s', v_motivo)
  from public.transaction_requests tr
  cross join (values ('admin_aliado'), ('admin_importador')) as aud(audience)
  where tr.id = any(p_request_ids)
  order by tr.importador_id, tr.created_at asc nulls last, tr.id asc;

  -- Las notificaciones deduplicadas por grupo de proveedor las emite trg_mc_notify_tr_status.
  return v_count;
end;
$function$;

revoke all on function public.admin_anula_pendientes_cuenta_suspendida(uuid[], text) from public;
grant execute on function public.admin_anula_pendientes_cuenta_suspendida(uuid[], text) to authenticated;

-- Evita doble aviso cuando Aliado o Importador cancelan (el trigger deduplicado ya avisa).
create or replace function public.aliado_cancela_pedido_pendiente (
  p_request_id uuid,
  p_motivo text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_aliado uuid;
  v_status text;
  v_factura text;
  v_adj text;
  v_motivo text := btrim(coalesce(p_motivo, ''));
begin
  if v_uid is null then
    raise exception 'No hay sesión activa';
  end if;

  select role into v_role from public.profiles where id = v_uid;
  if v_role is distinct from 'aliado' then
    raise exception 'Solo el aliado puede cancelar este pedido de esta forma';
  end if;

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  if length(v_motivo) < 3 then
    raise exception 'Debe indicar un motivo de al menos 3 caracteres';
  end if;

  select
    tr.aliado_id,
    tr.status,
    coalesce(btrim(tr.proveedor_factura_storage_path), ''),
    coalesce(tr.qty_adjustment_status, '')
    into v_aliado, v_status, v_factura, v_adj
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update of tr;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  if v_aliado is distinct from v_uid then
    raise exception 'Este pedido no corresponde a su cuenta';
  end if;

  if v_status in ('entregado', 'rechazado') then
    raise exception 'El pedido ya está cerrado';
  end if;

  if v_factura <> '' then
    raise exception
      'No puede cancelar después de que el proveedor emitió su factura';
  end if;

  if v_adj = 'pendiente_aliado' then
    raise exception
      'Responda primero a la propuesta de cantidad del proveedor';
  end if;

  update public.transaction_requests
  set
    status = 'rechazado',
    at_rechazado = now(),
    cancelado_por_aliado = true,
    aliado_cancelacion_motivo = v_motivo,
    importador_cancelacion_motivo = null,
    original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id),
    checkout_group_id = null,
    updated_at = now()
  where id = p_request_id;

  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, audience, body
  )
  values (
    p_request_id,
    v_uid,
    'aliado',
    'admin_aliado',
    format('Pedido cancelado por la tienda minorista. Motivo: %s', v_motivo)
  );
  -- trg_mc_notify_tr_status notifica de forma deduplicada a Admin e Importador (sin PII).
end;
$$;

grant execute on function public.aliado_cancela_pedido_pendiente (uuid, text)
  to authenticated;

create or replace function public.importer_cancela_pedido_en_gestion (
  p_request_id uuid,
  p_motivo text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_owner uuid;
  v_status text;
  v_motivo text := btrim(coalesce(p_motivo, ''));
begin
  if v_uid is null then
    raise exception 'No hay sesión activa';
  end if;

  select role into v_role from public.profiles where id = v_uid;
  if v_role is distinct from 'importador' then
    raise exception 'Solo el importador puede cancelar este pedido';
  end if;

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  if length(v_motivo) < 3 then
    raise exception 'Debe indicar un motivo de al menos 3 caracteres';
  end if;

  select tr.importador_id, tr.status
    into v_owner, v_status
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update of tr;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  if v_owner is distinct from v_uid then
    raise exception 'Este pedido no pertenece a su inventario';
  end if;

  if v_status not in ('pendiente', 'en_preparacion', 'pedido_listo') then
    raise exception
      'Solo se puede cancelar mientras el pedido está pendiente, en preparación o listo para despacho';
  end if;

  update public.transaction_requests
  set
    status = 'rechazado',
    at_rechazado = now(),
    importador_cancelacion_motivo = v_motivo,
    qty_adjustment_status = null,
    qty_adjustment_offered = null,
    qty_adjustment_note = null,
    qty_adjustment_solicitada_snapshot = null,
    original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id),
    checkout_group_id = null,
    updated_at = now()
  where id = p_request_id;

  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, audience, body
  )
  values (
    p_request_id,
    v_uid,
    'importador',
    'admin_importador',
    format('Pedido cancelado por el proveedor. Motivo: %s', v_motivo)
  );
  -- trg_mc_notify_tr_status notifica de forma deduplicada a Admin y Aliado (con Almacén [Estado]).
end;
$$;

grant execute on function public.importer_cancela_pedido_en_gestion (uuid, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 5) Transporte, punto de recolección y flete (deduplicado + sin PII minorista)
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_tr_carrier_y_flete ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_warehouse text;
  v_carrier_name text;
  v_group_anchor text;
  v_pickup_line text;
  v_product text;
  v_folio text;
  v_stamp text;
begin
  perform set_config ('row_security', 'off', true);

  if tg_op <> 'UPDATE' then
    return new;
  end if;

  -- Un aviso por grupo de proveedor (evita duplicados por partida).
  if not public.mc_tr_is_notification_anchor_row (new, 'aliado_importador') then
    return new;
  end if;

  v_warehouse := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');

  select nullif(btrim(coalesce(new.carrier_company_name_snapshot, ic.company_name)), '')
    into v_carrier_name
  from public.importer_carriers ic
  where ic.id = new.importer_carrier_id;

  if v_carrier_name is null then
    v_carrier_name := nullif(btrim(coalesce(new.carrier_company_name_snapshot, '')), '');
  end if;

  v_group_anchor := public.mc_tr_group_anchor_line_id (new)::text;
  v_product := public.mc_tr_product_label (new);
  v_folio := public.mc_tr_notif_folio (
    coalesce (new.checkout_group_id, new.original_checkout_group_id, new.id)
  );

  -- A) Transporte asignado por Administración
  if new.importer_carrier_id is not null
     and new.carrier_selected_at is not null
     and (
       old.importer_carrier_id is distinct from new.importer_carrier_id
       or old.carrier_selected_at is distinct from new.carrier_selected_at
     ) then
    v_stamp := coalesce(new.importer_carrier_id::text, '') || ':' ||
      coalesce(extract(epoch from new.carrier_selected_at)::bigint::text, '');

    -- Importador: sin PII del minorista.
    perform public.mc_insert_notification_dedup (
      new.importador_id,
      'Transporte asignado por B2B Conecta',
      format(
        'B2B Conecta asignó %s para el despacho del pedido #%s (%s).',
        coalesce(v_carrier_name, 'un transportista'),
        v_folio,
        v_product
      ),
      'envio',
      v_group_anchor,
      null,
      'tr_carrier_sel:imp:' || v_group_anchor || ':' || v_stamp
    );

    -- Aliado: con «Almacén [Estado]».
    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      'Transporte asignado',
      format(
        'B2B Conecta asignó %s para el envío del pedido #%s desde %s.',
        coalesce(v_carrier_name, 'el transportista'),
        v_folio,
        v_warehouse
      ),
      'envio',
      v_group_anchor,
      null,
      'tr_carrier_sel:aliado:' || v_group_anchor || ':' || v_stamp
    );
  end if;

  -- B) Despacho coordinado sin transportista de catálogo (`skipped`)
  if new.carrier_decision = 'skipped'
     and old.carrier_decision is distinct from 'skipped' then
    v_stamp := coalesce(extract(epoch from coalesce(new.carrier_decision_at, now()))::bigint::text, '');

    perform public.mc_insert_notification_dedup (
      new.importador_id,
      'Coordinación de despacho registrada',
      format(
        'B2B Conecta registró coordinación de despacho para el pedido #%s (%s). Confirme el punto de recolección si aplica.',
        v_folio,
        v_product
      ),
      'envio',
      v_group_anchor,
      null,
      'tr_carrier_skip:imp:' || v_group_anchor || ':' || v_stamp
    );

    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      'Despacho coordinado',
      format(
        'B2B Conecta coordinó el despacho del pedido #%s desde %s.',
        v_folio,
        v_warehouse
      ),
      'envio',
      v_group_anchor,
      null,
      'tr_carrier_skip:aliado:' || v_group_anchor || ':' || v_stamp
    );
  end if;

  -- C) Punto de recolección confirmado por Importador → Aliado + Admins
  if new.pickup_confirmed_at is not null
     and old.pickup_confirmed_at is null then
    v_pickup_line := coalesce(
      nullif(btrim(concat_ws(', ', new.pickup_ciudad, new.pickup_estado)), ''),
      nullif(btrim(new.pickup_label), ''),
      'ubicación confirmada'
    );

    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      'Punto de recolección confirmado',
      format(
        '%s confirmó el punto de recolección del pedido #%s: %s.',
        v_warehouse,
        v_folio,
        v_pickup_line
      ),
      'envio',
      v_group_anchor,
      null,
      'tr_pickup:aliado:' || v_group_anchor
    );

    perform public.mc_notify_all_admins_dedup (
      'Punto de recolección confirmado',
      format(
        'El proveedor confirmó el punto de recolección del pedido #%s (%s).',
        v_folio,
        v_pickup_line
      ),
      'supervision',
      v_group_anchor,
      null,
      'tr_pickup:admin:' || v_group_anchor
    );
  end if;

  -- D) Factura de flete disponible/actualizada → Aliado
  if new.flete_factura_storage_path is not null
     and length(btrim(new.flete_factura_storage_path)) > 0
     and old.flete_factura_storage_path is distinct from new.flete_factura_storage_path then
    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      case
        when old.flete_factura_storage_path is not null
             and length(btrim(old.flete_factura_storage_path)) > 0
          then 'Factura del flete actualizada'
        else 'Factura del flete disponible'
      end,
      format(
        '%s adjuntó la factura del transporte del pedido #%s. Revise el monto en Pedidos.',
        v_warehouse,
        v_folio
      ),
      'pago',
      v_group_anchor,
      null,
      'tr_flete_fac:aliado:' || v_group_anchor || ':' || md5(new.flete_factura_storage_path)
    );
  end if;

  -- E) Comprobante de pago del flete → Admins e Importador (sin PII minorista)
  if new.flete_comprobante_pago_storage_path is not null
     and length(btrim(new.flete_comprobante_pago_storage_path)) > 0
     and old.flete_comprobante_pago_storage_path is distinct from new.flete_comprobante_pago_storage_path then
    perform public.mc_insert_notification_dedup (
      new.importador_id,
      'Comprobante de pago del flete',
      format(
        'Se registró un comprobante de pago del flete para el pedido #%s (%s). Revíselo en Pedidos.',
        v_folio,
        v_product
      ),
      'pago',
      v_group_anchor,
      null,
      'tr_flete_comp:imp:' || v_group_anchor || ':' || md5(new.flete_comprobante_pago_storage_path)
    );

    perform public.mc_notify_all_admins_dedup (
      'Comprobante de pago del flete',
      format(
        'Se adjuntó comprobante de pago del flete en el pedido #%s.',
        v_folio
      ),
      'pago',
      v_group_anchor,
      null,
      'tr_flete_comp:admin:' || v_group_anchor || ':' || md5(new.flete_comprobante_pago_storage_path)
    );
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 6) Pago y factura (deduplicación total + related_id exacto por proveedor)
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_tr_pago_y_factura ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado_name text;
  v_imp_name text;
  v_group_anchor text;
  v_product text;
  v_nota text;
  v_folio text;
begin
  perform set_config ('row_security', 'off', true);

  select nullif (btrim (p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  select nullif (btrim (p.business_name), '')
    into v_imp_name
  from public.profiles p
  where p.id = new.importador_id;

  v_group_anchor := public.mc_tr_group_anchor_line_id (new)::text;
  v_product := public.mc_tr_product_label (new);
  v_folio := public.mc_tr_notif_folio (
    coalesce (new.checkout_group_id, new.original_checkout_group_id, new.id)
  );

  -- A) Importador adjunta/actualiza su factura a B2B → Admin (no si fue carga asistida de Admin).
  if new.proveedor_factura_storage_path is not null
     and length (btrim (new.proveedor_factura_storage_path)) > 0
     and old.proveedor_factura_storage_path is distinct from new.proveedor_factura_storage_path
     and coalesce (new.proveedor_factura_uploaded_by_role, 'importador') <> 'administrador'
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador')
  then
    perform public.mc_notify_all_admins_dedup (
      case
        when old.proveedor_factura_storage_path is not null
             and length (btrim (old.proveedor_factura_storage_path)) > 0
          then 'Factura del importador actualizada'
        else 'Factura del importador recibida'
      end,
      format (
        '%s adjuntó su factura a nombre de B2B para el pedido #%s (%s). '
        'Consúltela y confirme recepción en Compra al mayorista.',
        coalesce (v_imp_name, 'El importador'),
        v_folio,
        coalesce (v_product, 'pedido')
      ),
      'factura_proveedor_recibida',
      v_group_anchor,
      null,
      'factura_prov_upload:' || v_group_anchor || ':' ||
        md5 (btrim (new.proveedor_factura_storage_path))
    );
  end if;

  -- B) Admin libera factura B2B → solo la tienda minorista.
  if new.factura_b2b_liberada_at is not null
     and old.factura_b2b_liberada_at is null
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador')
  then
    perform public.mc_insert_notification_dedup (
      new.aliado_id,
      'Factura de B2B Conecta disponible',
      format (
        'B2B Conecta envió la factura del pedido #%s%s. Revise el monto en Pedidos.',
        v_folio,
        case
          when new.checkout_group_id is not null
            then ' (su bloque en este carrito)'
          else ''
        end
      ),
      'pago',
      v_group_anchor,
      null,
      'factura_b2b_lib:' || v_group_anchor || ':' ||
        coalesce(extract(epoch from new.factura_b2b_liberada_at)::bigint::text, '')
    );
  end if;

  -- C) Comprobante / efectivo minorista → B2B: solo Admin (no el Importador).
  if new.pago_estado_revision = 'en_revision'
     and old.pago_estado_revision is distinct from 'en_revision'
     and public.mc_tr_is_notification_anchor_row (new, 'importador_comprobante')
  then
    if new.comprobante_pago_storage_path is not null
       and length (btrim (new.comprobante_pago_storage_path)) > 0
    then
      perform public.mc_notify_all_admins_dedup (
        'Comprobante de pago recibido',
        format (
          '%s adjuntó un comprobante del pedido #%s para revisar%s.',
          coalesce (v_aliado_name, 'La tienda'),
          v_folio,
          case
            when new.checkout_group_id is not null
              then ' (varias líneas del mismo carrito)'
            else ''
          end
        ),
        'pago',
        v_group_anchor,
        null,
        'pago_minorista_comp:' || v_group_anchor || ':' ||
          md5 (btrim (new.comprobante_pago_storage_path))
      );
    elsif btrim (coalesce (new.pago_metodo, '')) = 'efectivo' then
      perform public.mc_notify_all_admins_dedup (
        'Pago en efectivo declarado',
        format (
          '%s declaró pago en efectivo del pedido #%s%s. '
          'Confirme cuando haya recibido el dinero.',
          coalesce (v_aliado_name, 'La tienda'),
          v_folio,
          case
            when new.checkout_group_id is not null
              then ' (varias líneas del mismo carrito)'
            else ''
          end
        ),
        'pago',
        v_group_anchor,
        null,
        'pago_minorista_ef:' || v_group_anchor || ':' ||
          coalesce(extract(epoch from coalesce(new.comprobante_pago_submitted_at, now()))::bigint::text, '')
      );
    end if;
  end if;

  -- D) Resultado de revisión del cobro → solo la tienda minorista (copy B2B Conecta).
  if new.pago_estado_revision is distinct from old.pago_estado_revision
     and new.pago_estado_revision in ('aprobado', 'rechazado')
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador')
  then
    v_nota := nullif (btrim (new.pago_comprobante_rechazo_nota), '');

    if new.pago_estado_revision = 'aprobado' then
      perform public.mc_insert_notification_dedup (
        new.aliado_id,
        'Pago confirmado por B2B Conecta',
        format (
          case
            when btrim (coalesce (new.pago_metodo, '')) = 'efectivo'
              then 'B2B Conecta confirmó la recepción del pago en efectivo del pedido #%s.'
            else 'B2B Conecta confirmó su comprobante de pago del pedido #%s.'
          end,
          v_folio
        ),
        'pago',
        v_group_anchor,
        null,
        'pago_minorista_ok:' || v_group_anchor || ':' ||
          coalesce(extract(epoch from coalesce(new.pago_aprobado_at, now()))::bigint::text, '')
      );
    else
      perform public.mc_insert_notification_dedup (
        new.aliado_id,
        'Comprobante de pago rechazado',
        format (
          'B2B Conecta no aprobó su comprobante del pedido #%s.%s',
          v_folio,
          case
            when v_nota is not null then ' Motivo: ' || v_nota
            else ' Revise el pedido y adjunte un nuevo comprobante si corresponde.'
          end
        ),
        'pago',
        v_group_anchor,
        null,
        'pago_minorista_rej:' || v_group_anchor || ':' ||
          md5(coalesce(new.comprobante_pago_storage_path, '') || ':' || coalesce(v_nota, ''))
      );
    end if;
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7) Incidencias de entrega fallida / resolución: avisos deduplicados
-- ---------------------------------------------------------------------------
create or replace function public.admin_registra_entrega_fallida (
  p_request_id uuid,
  p_nota text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_anchor_row public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_nota text;
  v_incident uuid;
  v_updated integer := 0;
  v_group_anchor text;
  v_folio text;
  v_warehouse text;
begin
  perform public._assert_administrador ();

  select * into v_anchor_row
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_anchor_row.status not in ('en_transito', 'enviado', 'pedido_listo') then
    raise exception
      'Solo puede registrar entrega fallida en pedidos listos o en tránsito.';
  end if;

  if v_anchor_row.status = 'entregado' then
    raise exception 'El pedido ya tiene entrega física confirmada.';
  end if;

  v_nota := nullif (btrim (coalesce (p_nota, '')), '');
  if v_nota is null then
    v_nota := 'Entrega fallida · pendiente de reintento o conciliación.';
  end if;

  v_group := coalesce (v_anchor_row.checkout_group_id, v_anchor_row.original_checkout_group_id);
  v_imp := v_anchor_row.importador_id;
  v_group_anchor := public.mc_tr_group_anchor_line_id (v_anchor_row)::text;
  v_folio := public.mc_tr_notif_folio (coalesce (v_group, v_anchor_row.id));
  v_warehouse := coalesce(public.mc_warehouse_label(v_imp), 'Almacén');

  update public.transaction_requests tr
  set
    entrega_fallida_at = now (),
    entrega_fallida_nota = v_nota,
    entrega_fallida_por = auth.uid (),
    updated_at = now ()
  where tr.importador_id = v_imp
    and tr.status in ('en_transito', 'enviado', 'pedido_listo')
    and tr.status is distinct from 'entregado'
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );

  get diagnostics v_updated = row_count;

  for v_tr in
    select *
    from public.transaction_requests tr
    where tr.importador_id = v_imp
      and tr.status in ('en_transito', 'enviado', 'pedido_listo')
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
  loop
    v_incident := public._admin_open_order_incident (
      v_tr.id,
      'entrega_fallida',
      v_nota,
      auth.uid ()
    );
  end loop;

  -- Aviso al Aliado para coordinar reintento (con «Almacén [Estado]», sin datos internos).
  perform public.mc_insert_notification_dedup (
    v_anchor_row.aliado_id,
    'Intento de entrega fallido',
    format(
      'No se pudo completar la entrega del pedido #%s (%s). B2B Conecta coordinará el reintento.',
      v_folio,
      v_warehouse
    ),
    'envio',
    v_group_anchor,
    null,
    'tr_entrega_fallida:aliado:' || v_group_anchor || ':' ||
      coalesce(v_incident::text, md5(v_nota))
  );

  -- Aviso a Administradores (bandeja de supervisión / incidencias).
  perform public.mc_notify_all_admins_dedup (
    'Incidencia · entrega fallida',
    format(
      'Se registró entrega fallida en el pedido #%s. %s',
      v_folio,
      left(v_nota, 140)
    ),
    'incidencia_pedido',
    v_group_anchor,
    null,
    'tr_entrega_fallida:admin:' || v_group_anchor || ':' ||
      coalesce(v_incident::text, md5(v_nota))
  );

  return jsonb_build_object (
    'ok', true,
    'updated', v_updated,
    'incident_id', v_incident
  );
end;
$$;

revoke all on function public.admin_registra_entrega_fallida (uuid, text) from public;
grant execute on function public.admin_registra_entrega_fallida (uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 8) `count_order_badge`: refleja pedidos con acción pendiente también fuera de «Por gestionar»
-- ---------------------------------------------------------------------------
create or replace function public.count_order_badge (p_scope text)
returns integer
language sql
stable
security invoker
set search_path = public
as $$
  select count(distinct case when checkout_group_id is null
    then 'i:' || id::text else 'g:' || checkout_group_id::text end)::integer
  from public.transaction_requests
  where case p_scope
    when 'importador' then importador_id = auth.uid() and (
      status = 'pendiente'
      or reserva_propuesta_estado = 'pendiente'
      or (
        proveedor_pago_confirmado_at is not null
        and coalesce(proveedor_pago_revision_estado, 'pendiente') = 'pendiente'
        and status not in ('rechazado')
      )
      or (
        status in ('en_preparacion', 'pedido_listo')
        and nullif(btrim(coalesce(proveedor_factura_storage_path, '')), '') is null
      )
    )
    when 'aliado' then aliado_id = auth.uid() and (
      (status = 'pendiente' and qty_adjustment_status = 'pendiente_aliado')
      or status in ('en_transito', 'enviado')
      or (
        factura_b2b_liberada_at is not null
        and coalesce(pago_estado_revision, '') not in ('aprobado', 'en_revision')
        and status not in ('rechazado')
      )
    )
    when 'admin_active' then status in (
      'pendiente', 'aprobado_admin', 'en_preparacion', 'pedido_listo', 'en_transito', 'enviado'
    )
    when 'admin_pending' then status = 'pendiente'
    else false end;
$$;

revoke all on function public.count_order_badge(text) from public;
grant execute on function public.count_order_badge(text) to authenticated;

notify pgrst, 'reload schema';
