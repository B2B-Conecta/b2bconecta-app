-- Aceptar una línea agotada escribía cancelado_por_importador, columna que
-- nunca existió. El cierre del proveedor se reconoce por
-- importador_cancelacion_motivo.

create or replace function public.aliado_respond_order_quantities(
  p_proposal_id uuid, p_accept boolean
)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_line public.transaction_requests%rowtype;
  v_anchor public.transaction_requests%rowtype;
  v_ratio numeric;
begin
  if p_accept is null or not exists (
    select 1 from public.profiles where id = v_user and role = 'aliado'
  ) then
    raise exception 'Respuesta inválida.';
  end if;
  for v_line in
    select * from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id and aliado_id = v_user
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
    if not p_accept or v_line.qty_adjustment_offered = v_line.cantidad then
      update public.transaction_requests set
        qty_adjustment_proposal_id = null, qty_adjustment_status = null,
        qty_adjustment_offered = null, qty_adjustment_note = null,
        qty_adjustment_solicitada_snapshot = null, updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = 0 then
      update public.transaction_requests set
        qty_adjustment_proposal_id = null, qty_adjustment_status = 'aceptado',
        status = 'rechazado', at_rechazado = now(),
        importador_cancelacion_motivo = 'Producto sin disponibilidad en la propuesta aceptada.',
        original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id),
        checkout_group_id = null, updated_at = now()
      where id = v_line.id;
    else
      v_ratio := v_line.qty_adjustment_offered::numeric / v_line.cantidad;
      update public.transaction_requests set
        qty_adjustment_proposal_id = null, qty_adjustment_status = 'aceptado',
        cantidad = v_line.qty_adjustment_offered,
        precio_total_usd = round(v_line.precio_total_usd * v_ratio, 4),
        precio_base_aliado_total = round(coalesce(v_line.precio_base_aliado_total,
          v_line.precio_total_usd) * v_ratio, 4),
        precio_unitario_proveedor = round(v_line.precio_total_usd / v_line.cantidad, 6),
        precio_unitario_aliado = round(coalesce(v_line.precio_base_aliado_total,
          v_line.precio_total_usd) / v_line.cantidad, 6),
        updated_at = now()
      where id = v_line.id;
    end if;
  end loop;
  if v_anchor.id is null then
    raise exception 'La propuesta ya no está pendiente.';
  end if;
  insert into public.notifications (user_id, title, body, type, related_id)
  values (v_anchor.importador_id,
    case when p_accept then 'Propuesta aceptada' else 'Propuesta rechazada' end,
    case when p_accept then 'La tienda aceptó las cantidades propuestas.'
      else 'La tienda rechazó el ajuste. El pedido conserva las cantidades originales.' end,
    'envio', v_anchor.id);
end;
$$;

create or replace function public.aliado_respond_catalog_adjustment(
  p_proposal_id uuid, p_accept boolean, p_expected jsonb
)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_line public.transaction_requests%rowtype;
  v_anchor public.transaction_requests%rowtype;
  saved jsonb;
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
  select items into saved from public.order_proposal_catalog
    where proposal_id=p_proposal_id and buyer_id=v_user for update;
  if saved is null or saved is distinct from p_expected then
    raise exception 'Actualice el detalle de la propuesta.';
  end if;
  if p_accept then
    select * into strict v_anchor from transaction_requests where
      qty_adjustment_proposal_id=p_proposal_id and aliado_id=v_user order by id limit 1 for update;
    select jsonb_object_agg(id::text,qty_adjustment_offered) into quantities
      from transaction_requests where qty_adjustment_proposal_id=p_proposal_id;
    select coalesce(jsonb_object_agg(
      x->>'id',
      case when x ? 'replaces'
        then jsonb_build_object('qty', x->'qty', 'replaces', x->'replaces')
        else x->'qty' end
    ), '{}') into additions
      from jsonb_array_elements(saved->'items') x;
    perform id from public.products where id in (
      select key::uuid from jsonb_each(additions)
    ) order by id for update;
    if public.order_proposal_quote(v_anchor.id,quantities,additions) is distinct from saved then
      raise exception 'El stock, el precio o los mínimos cambiaron. Rechace esta propuesta y solicite una actualizada.';
    end if;
    group_id := coalesce(v_anchor.checkout_group_id,v_anchor.id);
    perform set_config('b2b.checkout_delivery_v2',jsonb_build_object('user_id',v_user,
      'suppliers',jsonb_build_object(v_anchor.importador_id::text,jsonb_build_object(
      'mode',v_anchor.customer_delivery_mode,'location_id',v_anchor.customer_pickup_location_id,
      'snapshot',v_anchor.customer_delivery_snapshot)))::text,true);
    for item in select value from jsonb_array_elements(saved->'items') loop
      insert into public.transaction_requests(aliado_id,importador_id,product_id,status,cantidad,
        precio_total_usd,precio_base_aliado_total,precio_unitario_proveedor,precio_unitario_aliado,
        destino_entrega_usa_perfil,destino_entrega_texto,destino_entrega_maps_url,checkout_group_id,
        discount_rules,commission_rate_snapshot,promo_campaign_id,importer_carrier_id,
        importer_carrier_driver_id,metodo_pago_moneda,tasa_bcv_aplicada,total_ref,total_bs)
      select v_user,v_anchor.importador_id,(item->>'id')::uuid,'pendiente',q,u*q,u*q,
        (item->>'base')::numeric,u,v_anchor.destino_entrega_usa_perfil,v_anchor.destino_entrega_texto,
        v_anchor.destino_entrega_maps_url,group_id,jsonb_build_object('checkout_pricing_version',1,
        'checkout_payment_currency',v_anchor.metodo_pago_moneda,'checkout_ref_unit',r,
        'checkout_usd_unit',(item->>'usd')::numeric),v_anchor.commission_rate_snapshot,
        (item->>'campaign_id')::uuid,v_anchor.importer_carrier_id,v_anchor.importer_carrier_driver_id,
        v_anchor.metodo_pago_moneda,v_anchor.tasa_bcv_aplicada,round(r*q,2),
        round(r*q*v_anchor.tasa_bcv_aplicada,2)
      from (select (item->>'qty')::integer q,(item->>'unit')::numeric u,(item->>'ref')::numeric r) prices;
    end loop;
  end if;
  for v_line in
    select * from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id and aliado_id = v_user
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
    if not p_accept or v_line.qty_adjustment_offered = v_line.cantidad then
      update public.transaction_requests set
        checkout_group_id = case when p_accept and additions <> '{}'::jsonb then group_id else checkout_group_id end,
        proposal_catalog_summary=null, qty_adjustment_proposal_id = null, qty_adjustment_status = null,
        qty_adjustment_offered = null, qty_adjustment_note = null,
        qty_adjustment_solicitada_snapshot = null, updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = 0 then
      update public.transaction_requests set
        proposal_catalog_summary=null, qty_adjustment_proposal_id = null, qty_adjustment_status = 'aceptado',
        status = 'rechazado', at_rechazado = now(),
        importador_cancelacion_motivo = 'Producto sin disponibilidad en la propuesta aceptada.',
        original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id),
        checkout_group_id = null, updated_at = now()
      where id = v_line.id;
    else
      v_ratio := v_line.qty_adjustment_offered::numeric / v_line.cantidad;
      update public.transaction_requests set
        checkout_group_id = case when additions <> '{}'::jsonb then group_id else checkout_group_id end,
        proposal_catalog_summary=null, qty_adjustment_proposal_id = null, qty_adjustment_status = 'aceptado',
        cantidad = v_line.qty_adjustment_offered,
        precio_total_usd = round(v_line.precio_total_usd * v_ratio, 4),
        precio_base_aliado_total = round(coalesce(v_line.precio_base_aliado_total,
          v_line.precio_total_usd) * v_ratio, 4),
        precio_unitario_proveedor = round(v_line.precio_total_usd / v_line.cantidad, 6),
        precio_unitario_aliado = round(coalesce(v_line.precio_base_aliado_total,
          v_line.precio_total_usd) / v_line.cantidad, 6),
        updated_at = now()
      where id = v_line.id;
    end if;
  end loop;
  if v_anchor.id is null then
    raise exception 'La propuesta ya no está pendiente.';
  end if;
  insert into public.notifications (user_id, title, body, type, related_id)
  values (v_anchor.importador_id,
    case when p_accept then 'Propuesta aceptada' else 'Propuesta rechazada' end,
    case when p_accept then 'La tienda aceptó las cantidades propuestas.'
      else 'La tienda rechazó el ajuste. El pedido conserva las cantidades originales.' end,
    'envio', v_anchor.id);
end;
$$;
