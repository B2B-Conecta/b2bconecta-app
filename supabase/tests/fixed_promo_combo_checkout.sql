-- Run against a test database after all migrations. Fixtures are rolled back.
begin;
do $test$
declare
  v_buyer constant uuid := 'c2000001-0000-4000-8000-000000000001';
  v_product_a constant uuid := 'd1000004-0000-4000-8000-000000000002';
  v_product_b constant uuid := 'd1000004-0000-4000-8000-000000000003';
  v_supplier uuid;
  v_campaign uuid := gen_random_uuid();
  v_order uuid;
  v_request uuid := gen_random_uuid();
  v_lines jsonb;
  v_currencies jsonb;
  v_stock_a integer;
  v_stock_b integer;
  v_bad jsonb;
  v_rejected boolean;
begin
  select owner_id, stock into strict v_supplier, v_stock_a
  from public.products where id = v_product_a;
  select stock into strict v_stock_b
  from public.products where id = v_product_b and owner_id = v_supplier;

  update public.profiles set min_order_amount_ref = 0 where id = v_supplier;
  update public.products set min_order_qty = 5, minimum_group_id = null, is_active = true
  where id in (v_product_a, v_product_b);

  insert into public.promo_campaigns (
    id, internal_title, display_title, campaign_type, image_storage_path, image_public_url,
    action_type, importador_id, product_id, product_ids, product_quantities,
    combo_currency_mode, combo_price_usd, starts_at, ends_at, is_active,
    sponsor_type, audience
  ) values (
    v_campaign, 'QA combo', 'QA combo', 'banner', 'qa.png', 'https://example.test/qa.png',
    'open_combo', v_supplier, v_product_a, array[v_product_a,v_product_b],
    jsonb_build_object(v_product_a::text,2,v_product_b::text,3),
    'usd', 10.01, now() - interval '1 day', now() + interval '1 day', true,
    'importador', 'aliado'
  );

  perform set_config('request.jwt.claim.sub',v_buyer::text,true);
  v_lines := jsonb_build_array(
    jsonb_build_object('product_id',v_product_a,'cantidad',4,'combo_campaign_id',v_campaign,'combo_price_cents',1001),
    jsonb_build_object('product_id',v_product_b,'cantidad',6,'combo_campaign_id',v_campaign,'combo_price_cents',1001),
    jsonb_build_object('product_id',v_product_a,'cantidad',5)
  );
  v_currencies := jsonb_build_object(v_supplier::text,'DIVISAS');

  foreach v_bad in array array[v_lines - 1,
    jsonb_set(v_lines,'{0,combo_price_cents}','1000'),
    jsonb_set(v_lines,'{0,cantidad}','5')] loop
    v_rejected := false;
    begin
      perform public.aliado_checkout_proveedores_v1(v_bad,true,p_moneda_by_importador=>v_currencies);
    exception when check_violation then v_rejected := true;
    end;
    if not v_rejected then raise exception 'QA aceptó un combo incompleto o desactualizado'; end if;
  end loop;

  v_rejected := false;
  begin
    perform public.aliado_checkout_proveedores_v1(v_lines,true,
      p_moneda_by_importador=>jsonb_build_object(v_supplier::text,'BOLIVARES'));
  exception when check_violation then v_rejected := true;
  end;
  if not v_rejected then raise exception 'QA aceptó otra moneda para el combo'; end if;

  v_rejected := false;
  begin
    perform public.aliado_checkout_proveedores_v1(
      jsonb_set(v_lines,'{2,cantidad}','1'),true,p_moneda_by_importador=>v_currencies);
  exception when raise_exception then
    if sqlerrm not like 'Cantidad mínima de pedido%' then raise; end if;
    v_rejected := true;
  end;
  if not v_rejected then raise exception 'QA omitió el mínimo para unidades sueltas'; end if;
  if (select stock from public.products where id=v_product_a) <> v_stock_a
     or (select stock from public.products where id=v_product_b) <> v_stock_b then
    raise exception 'QA modificó inventario al rechazar un combo';
  end if;

  update public.promo_campaigns set is_active = false where id = v_campaign;
  v_rejected := false;
  begin
    perform public.aliado_checkout_proveedores_v1(v_lines,true,p_moneda_by_importador=>v_currencies);
  exception when check_violation then v_rejected := true;
  end;
  if not v_rejected then raise exception 'QA aceptó un combo desactivado'; end if;
  update public.promo_campaigns set is_active = true where id = v_campaign;

  v_order := public.aliado_checkout_confirmar_combo_v1(
    v_request, v_lines, true, null, null, '{}', '{}', '{}',
    v_currencies, '{}', null
  )::uuid;
  if public.aliado_checkout_confirmar_combo_v1(
    v_request, v_lines, true, null, null, '{}', '{}', '{}',
    v_currencies, '{}', null
  )::uuid is distinct from v_order then
    raise exception 'QA duplicó un pedido tras reintentar la confirmación';
  end if;

  if (select count(*) from public.transaction_requests where checkout_group_id=v_order) <> 3
     or (select sum(precio_total_usd) from public.transaction_requests
         where checkout_group_id=v_order and promo_combo_id=v_campaign) <> 20.02
     or not exists (select 1 from public.transaction_requests where checkout_group_id=v_order
         and product_id=v_product_a and cantidad=5 and promo_combo_id is null)
     or (select stock from public.products where id=v_product_a) <> v_stock_a - 9
     or (select stock from public.products where id=v_product_b) <> v_stock_b - 6 then
    raise exception 'QA no conservó el precio exacto, stock o separación de SKU';
  end if;
end;
$test$;
rollback;
