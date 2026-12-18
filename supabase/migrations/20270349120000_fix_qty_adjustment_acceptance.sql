-- Corrección integral de aceptación de Ajuste de cantidad:
-- 1) `order_proposal_quote`: calcula `subtotal` en la moneda acordada del pedido (USD vs REF)
--    para que el subtotal previo a aceptar coincida al centavo con las partidas persistidas.
-- 2) `aliado_respond_catalog_adjustment`:
--    - Conserva `original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id, group_id)`
--      en partidas retiradas/sustituidas (incluyendo pedidos de una sola línea).
--    - Copia metadatos de entrega/retiro y condición de pago a los sustitutos/complementos insertados.
--    - Si todas las líneas originales quedan en 0 (sustitución 100%, p. ej. 5 de A -> 3 de B),
--      usa la nueva partida activa como ancla de chat y notificación.
--    - Mantiene transacción atómica, idempotencia y validación de stock/vigencia.

create or replace function public.order_proposal_quote(
  p_request_id uuid,
  p_quantities jsonb,
  p_additions jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_is_admin boolean := false;
  a public.transaction_requests%rowtype;
  l public.transaction_requests%rowtype;
  p public.products%rowtype;
  supplier public.profiles%rowtype;
  ref numeric;
  usd numeric;
  unit numeric;
  promo record;
  pct numeric;
  entry record;
  q integer;
  item jsonb;
  items jsonb := '[]';
  groups jsonb := '{}';
  variant_families jsonb := '{}';
  v_parent text;
  v_fam_count integer;
  v_fam_min integer;
  v_fam_stock bigint;
  v_fam_name text;
  subtotal numeric := 0;
  ref_total numeric := 0;
  units integer := 0;
  issues text[] := '{}';
  min_issues text[] := '{}';
begin
  select exists (
    select 1 from public.profiles where id = v_uid and role = 'administrador'
  ) into v_is_admin;

  select * into strict a
  from transaction_requests
  where id = p_request_id
    and (v_is_admin or v_uid in (importador_id, aliado_id));

  select * into strict supplier from profiles where id = a.importador_id;

  for entry in
    select tr.product_id as pid, tr.id as lid,
      coalesce((p_quantities ->> tr.id::text)::integer, tr.cantidad) as qty,
      null::uuid as replaces
    from transaction_requests tr
    where (tr.id = a.id or tr.checkout_group_id = a.checkout_group_id)
      and tr.aliado_id = a.aliado_id
      and tr.importador_id = a.importador_id
      and tr.status = 'pendiente'
    union all
    select e.key::uuid, null::uuid,
      case when jsonb_typeof(e.value) = 'object' then (e.value ->> 'qty')::integer
           else (e.value #>> '{}')::integer end,
      case when jsonb_typeof(e.value) = 'object' then nullif(e.value ->> 'replaces', '')::uuid
           else null::uuid end
    from jsonb_each(coalesce(p_additions, '{}'::jsonb)) e
    order by pid, lid
  loop
    q := entry.qty;
    select * into strict p from products where id = entry.pid and owner_id = a.importador_id;
    if q < 0 or q is null then
      raise exception 'Cantidad inválida.';
    end if;

    if entry.lid is null then
      if q = 0 or exists (
        select 1 from transaction_requests t
        where (t.id = a.id or t.checkout_group_id = a.checkout_group_id)
          and t.importador_id = a.importador_id
          and t.product_id = p.id
          and t.status = 'pendiente'
      ) then
        raise exception 'Elija un repuesto distinto a los del pedido.';
      end if;
      if entry.replaces is not null and not exists (
        select 1 from transaction_requests t
        where t.id = entry.replaces
          and t.aliado_id = a.aliado_id
          and t.importador_id = a.importador_id
          and (t.id = a.id or t.checkout_group_id = a.checkout_group_id)
      ) then
        issues := array_append(issues, 'La alternativa no corresponde a una línea de este pedido.');
      elsif entry.replaces is not null and coalesce(
        (p_quantities ->> entry.replaces::text)::integer,
        (select cantidad from transaction_requests where id = entry.replaces)
      ) <> 0 then
        issues := array_append(issues, 'Marque agotada la línea original antes de sustituirla.');
      end if;
      if not p.is_active or q > p.stock - coalesce(p.stock_reserved, 0) then
        issues := array_append(issues, format('Stock insuficiente para %s.', p.name));
      end if;
      select campaign_id, discount_percent into promo
      from public.promo_resolve_discount_for_product(p.id, p.owner_id, null)
      limit 1;
      pct := case
        when public.motoconecta_product_volume_discount_pct(p.discount_rules, q) > 0 then null
        else promo.discount_percent
      end;
      ref := public.mc_checkout_ref_unit_v1(p.price_usd, p.discount_rules, q, pct);
      usd := public.mc_checkout_usd_unit_v1(ref, p.sale_price_usd, p.discount_rules, coalesce(supplier.pago_solo_divisas, false));
      unit := case when a.metodo_pago_moneda = 'DIVISAS' then usd else ref end;
      item := jsonb_build_object(
        'id', p.id, 'name', p.name, 'sku', p.sku, 'image', p.image_url,
        'qty', q, 'unit', unit, 'ref', ref, 'usd', usd,
        'campaign_id', promo.campaign_id, 'base', p.price_usd
      );
      if entry.replaces is not null then
        item := item || jsonb_build_object('kind', 'substitute', 'replaces', entry.replaces);
      end if;
      items := items || jsonb_build_array(item);
    else
      select * into strict l from transaction_requests where id = entry.lid;
      ref := coalesce((l.discount_rules ->> 'checkout_ref_unit')::numeric, l.total_ref / l.cantidad, l.precio_total_usd / l.cantidad);
      unit := case
        when a.metodo_pago_moneda = 'DIVISAS' then l.precio_total_usd / l.cantidad
        else ref
      end;
    end if;

    if q > 0 then
      if p.minimum_group_id is not null then
        groups := groups || jsonb_build_object(
          p.minimum_group_id::text,
          coalesce((groups ->> p.minimum_group_id::text)::integer, 0) + q
        );
      else
        v_parent := nullif(lower(btrim(coalesce(p.parent_sku, ''))), '');
        v_fam_count := 0;
        if v_parent is not null then
          select count(*)::integer into v_fam_count
          from public.products p2
          where p2.owner_id = a.importador_id
            and p2.minimum_group_id is null
            and p2.is_active = true
            and lower(btrim(coalesce(p2.parent_sku, ''))) = v_parent;
        end if;

        if v_fam_count >= 2 then
          variant_families := variant_families || jsonb_build_object(
            v_parent,
            coalesce((variant_families ->> v_parent)::integer, 0) + q
          );
        elsif coalesce(supplier.min_order_units, 0) < 1
              and q < coalesce(p.min_order_qty, 1) then
          min_issues := array_append(
            min_issues,
            format('%s requiere %s unidades (propuestas: %s).', p.name, p.min_order_qty, q)
          );
        end if;
      end if;
    end if;

    subtotal := subtotal + q * unit;
    ref_total := ref_total + q * ref;
    units := units + q;
  end loop;

  for entry in
    select g.name, g.minimum_units - e.value::integer as missing
    from jsonb_each_text(groups) e
    join product_minimum_groups g on g.id = e.key::uuid
    where e.value::integer < g.minimum_units
  loop
    min_issues := array_append(
      min_issues,
      case when entry.missing = 1
        then format('Falta 1 unidad para el mínimo combinado de «%s».', entry.name)
        else format('Faltan %s unidades para el mínimo combinado de «%s».', entry.missing, entry.name)
      end
    );
  end loop;

  if coalesce(supplier.min_order_units, 0) < 1 then
    for entry in select key as parent_key, value::integer as fam_units from jsonb_each_text(variant_families) loop
      select
        max(greatest(coalesce(p2.min_order_qty, 1), 1))::integer,
        min(p2.name),
        coalesce(sum(greatest(p2.stock - coalesce(p2.stock_reserved, 0), 0)), 0)
      into v_fam_min, v_fam_name, v_fam_stock
      from public.products p2
      where p2.owner_id = a.importador_id
        and p2.minimum_group_id is null
        and p2.is_active = true
        and lower(btrim(coalesce(p2.parent_sku, ''))) = entry.parent_key;

      if v_fam_min > 1 and entry.fam_units < v_fam_min then
        min_issues := array_append(
          min_issues,
          case when (v_fam_min - entry.fam_units) = 1
            then format('Falta 1 unidad para el mínimo combinado de variantes «%s» (mínimo %s, propuestas %s).',
              coalesce(v_fam_name, entry.parent_key), v_fam_min, entry.fam_units)
            else format('Faltan %s unidades para el mínimo combinado de variantes «%s» (mínimo %s, propuestas %s).',
              v_fam_min - entry.fam_units, coalesce(v_fam_name, entry.parent_key), v_fam_min, entry.fam_units)
          end
        );
      end if;
    end loop;
  end if;

  if units = 0 then
    issues := array_append(issues, 'Conserve al menos un producto en el pedido.');
  else
    if coalesce(supplier.min_order_units, 0) > 0 and units < supplier.min_order_units then
      min_issues := array_append(
        min_issues,
        format('El proveedor requiere %s unidades mínimas (propuestas: %s; faltan %s).',
          supplier.min_order_units, units, supplier.min_order_units - units)
      );
    end if;
    if coalesce(supplier.min_order_amount_ref, 0) > 0 and ref_total < supplier.min_order_amount_ref then
      min_issues := array_append(
        min_issues,
        format('El pedido queda por debajo del mínimo comercial de %s REF (faltan %s REF).',
          round(supplier.min_order_amount_ref, 2),
          round(supplier.min_order_amount_ref - ref_total, 2))
      );
    end if;
  end if;

  return jsonb_build_object(
    'items', items,
    'subtotal', round(subtotal, 2),
    'units', units,
    'issues', to_jsonb(issues),
    'minimum_issues', to_jsonb(min_issues)
  );
end;
$$;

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

  -- Idempotencia ante doble clic o reintento de la misma respuesta.
  if (p_accept and v_prop.status = 'aceptado')
     or (not p_accept and v_prop.status = 'rechazado_aliado') then
    return;
  end if;

  -- Solo es accionable si está vigente y B2B ya la envió al Aliado.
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

  -- Si todas las líneas originales fueron retiradas/sustituidas (offered = 0), usar la primera
  -- partida sustituta activa como ancla de notificación y chat.
  if p_accept and v_anchor.qty_adjustment_offered = 0 and v_first_inserted_id is not null then
    select * into v_anchor from public.transaction_requests where id = v_first_inserted_id;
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

-- Permite que `aliado_respond_catalog_adjustment` inserte/actualice cantidades aprobadas
-- explícitamente por B2B Conecta (incluso cuando un sustituto o reducción queda bajo MOQ
-- tras revisión de `minimum_issues`), sin relajar el checkout normal.
create or replace function public.mc_tr_enforce_min_order_qty()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_min integer;
  v_name text;
  v_group_id uuid;
  v_owner uuid;
  v_stock integer;
  v_product_moq integer;
  v_supplier_units integer;
  v_parent_sku text;
  v_has_variant_family boolean := false;
begin
  if new.promo_combo_id is not null then
    return new;
  end if;

  if current_setting('b2b.applying_approved_qty_adjustment', true) = 'true' then
    return new;
  end if;

  select
    case
      when g.id is null then greatest(coalesce(p.min_order_qty, 1), 1)
      when new.checkout_group_id is null then g.minimum_units
      else 1
    end,
    coalesce(g.name, p.name),
    g.id,
    p.owner_id,
    greatest(p.stock - coalesce(p.stock_reserved, 0), 0),
    greatest(coalesce(p.min_order_qty, 1), 1),
    pf.min_order_units,
    nullif(lower(btrim(coalesce(p.parent_sku, ''))), '')
  into v_min, v_name, v_group_id, v_owner, v_stock, v_product_moq,
       v_supplier_units, v_parent_sku
  from public.products p
  left join public.product_minimum_groups g
    on g.id = p.minimum_group_id and g.owner_id = p.owner_id
  left join public.profiles pf on pf.id = p.owner_id
  where p.id = new.product_id;

  if v_group_id is not null and new.importador_id is distinct from v_owner then
    raise exception 'El producto no corresponde al proveedor del pedido.'
      using errcode = '23514';
  end if;

  if v_group_id is null
     and v_parent_sku is not null
     and new.checkout_group_id is not null then
    select count(*) >= 2
      into v_has_variant_family
    from public.products p2
    where p2.owner_id = v_owner
      and p2.minimum_group_id is null
      and p2.is_active = true
      and lower(btrim(coalesce(p2.parent_sku, ''))) = v_parent_sku;
  end if;

  if v_group_id is not null and new.checkout_group_id is not null then
    v_min := 1;
  elsif v_has_variant_family then
    v_min := 1;
  elsif v_supplier_units is not null and v_supplier_units >= 1 then
    v_min := 1;
  elsif v_stock > 0 and v_stock < v_product_moq then
    v_min := 1;
  elsif v_group_id is null then
    v_min := v_product_moq;
  end if;

  if new.cantidad < v_min then
    raise exception 'Cantidad mínima de pedido para «%» es % unidad(es).',
      v_name, v_min;
  end if;
  return new;
end;
$$;
