-- Sustitución de una línea agotada. La firma de tres argumentos no cambia.
-- Un complemento sigue siendo un número. Una sustitución es
-- {"qty": n, "replaces": "<línea>"}. Las propuestas ya guardadas no tienen
-- "kind" ni "replaces", y la recotización de un complemento sigue produciendo
-- el mismo objeto.

create or replace function public.order_proposal_quote(
  p_request_id uuid, p_quantities jsonb, p_additions jsonb
)
returns jsonb language plpgsql security definer set search_path = public
as $$
declare
  a transaction_requests%rowtype;
  supplier profiles%rowtype;
  p products%rowtype;
  l transaction_requests%rowtype;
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
  subtotal numeric := 0;
  ref_total numeric := 0;
  units integer := 0;
  issues text[] := '{}';
begin
  select * into strict a from transaction_requests where id=p_request_id
    and auth.uid() in (importador_id, aliado_id);
  select * into strict supplier from profiles where id=a.importador_id;
  for entry in
    select tr.product_id as pid, tr.id as lid,
      coalesce((p_quantities->>tr.id::text)::integer,tr.cantidad) as qty,
      null::uuid as replaces
    from transaction_requests tr where (tr.id=a.id or tr.checkout_group_id=a.checkout_group_id)
      and tr.aliado_id=a.aliado_id and tr.importador_id=a.importador_id
    union all
    select e.key::uuid, null::uuid,
      case when jsonb_typeof(e.value) = 'object' then (e.value->>'qty')::integer
           else (e.value #>> '{}')::integer end,
      case when jsonb_typeof(e.value) = 'object' then nullif(e.value->>'replaces','')::uuid
           else null::uuid end
    from jsonb_each(coalesce(p_additions, '{}'::jsonb)) e
    order by pid, lid
  loop
    q := entry.qty;
    select * into strict p from products where id=entry.pid and owner_id=a.importador_id;
    if q < 0 or q is null then raise exception 'Cantidad inválida.'; end if;
    if entry.lid is null then
      if q=0 or exists(select 1 from transaction_requests t where
        (t.id=a.id or t.checkout_group_id=a.checkout_group_id) and t.product_id=p.id) then
        raise exception 'Elija un repuesto distinto a los del pedido.';
      end if;
      if entry.replaces is not null and not exists (
        select 1 from transaction_requests t
        where t.id = entry.replaces and t.aliado_id = a.aliado_id
          and t.importador_id = a.importador_id
          and (t.id = a.id or t.checkout_group_id = a.checkout_group_id)
      ) then
        issues := array_append(issues, 'La alternativa no corresponde a una línea de este pedido.');
      elsif entry.replaces is not null and coalesce(
        (p_quantities->>entry.replaces::text)::integer,
        (select cantidad from transaction_requests where id = entry.replaces)
      ) <> 0 then
        issues := array_append(issues, 'Marque agotada la línea original antes de sustituirla.');
      end if;
      if not p.is_active or q > p.stock-coalesce(p.stock_reserved,0) then
        issues := array_append(issues,format('Stock insuficiente para %s.',p.name));
      end if;
      select campaign_id,discount_percent into promo from
        public.promo_resolve_discount_for_product(p.id,p.owner_id,null) limit 1;
      pct := case when public.motoconecta_product_volume_discount_pct(p.discount_rules,q)>0
        then null else promo.discount_percent end;
      ref := public.mc_checkout_ref_unit_v1(p.price_usd,p.discount_rules,q,pct);
      usd := public.mc_checkout_usd_unit_v1(ref,p.sale_price_usd,p.discount_rules,coalesce(supplier.pago_solo_divisas,false));
      unit := case when a.metodo_pago_moneda='DIVISAS' then usd else ref end;
      item := jsonb_build_object('id',p.id,'name',p.name,
        'sku',p.sku,'image',p.image_url,'qty',q,'unit',unit,'ref',ref,'usd',usd,
        'campaign_id',promo.campaign_id,'base',p.price_usd);
      if entry.replaces is not null then
        item := item || jsonb_build_object('kind','substitute','replaces',entry.replaces);
      end if;
      items := items || jsonb_build_array(item);
    else
      select * into strict l from transaction_requests where id=entry.lid;
      unit := l.precio_total_usd/l.cantidad;
      ref := coalesce((l.discount_rules->>'checkout_ref_unit')::numeric,l.total_ref/l.cantidad,unit);
    end if;
    if q>0 and p.minimum_group_id is null and q<coalesce(p.min_order_qty,1) then
      issues := array_append(issues,format('%s requiere %s unidades.',p.name,p.min_order_qty));
    end if;
    if q>0 and p.minimum_group_id is not null then
      groups := groups || jsonb_build_object(p.minimum_group_id::text,
        coalesce((groups->>p.minimum_group_id::text)::integer,0)+q);
    end if;
    subtotal := subtotal+q*unit;
    ref_total := ref_total+q*ref;
    units := units+q;
  end loop;
  for entry in select g.name,g.minimum_units-e.value::integer as missing
    from jsonb_each_text(groups) e join product_minimum_groups g on g.id=e.key::uuid
    where e.value::integer<g.minimum_units loop
    issues := array_append(issues,format('Faltan %s unidades de %s.',entry.missing,entry.name));
  end loop;
  if units = 0 then
    issues := array_append(issues,'Agregue al menos un repuesto disponible.');
  end if;
  if units<coalesce(supplier.min_order_units,0) then
    issues := array_append(issues,format('Faltan %s unidades.',supplier.min_order_units-units));
  end if;
  if ref_total<coalesce(supplier.min_order_amount_ref,0) then
    issues := array_append(issues,format('Faltan %s REF para el mínimo.',round(supplier.min_order_amount_ref-ref_total,2)));
  end if;
  return jsonb_build_object('items',items,'subtotal',round(subtotal,2),'units',units,'issues',to_jsonb(issues));
end;
$$;

-- Al aceptar, una sustitución vuelve a cotizarse con la misma línea que reemplaza.
-- Un complemento histórico sigue yendo como número.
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
        cancelado_por_importador = true,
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
