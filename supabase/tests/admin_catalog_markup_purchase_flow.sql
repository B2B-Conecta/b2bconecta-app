-- =============================================================================
-- End-to-End SQL Verification: Admin Catalog Publication Markup in Purchase Flow
-- Runs inside a transaction and rolls back cleanly (zero DB side effects).
-- =============================================================================
\set ON_ERROR_STOP on

begin;

do $$
declare
  v_admin uuid := 'c3000001-0000-4000-8000-000000000001';
  v_aliado uuid := 'c2000001-0000-4000-8000-000000000001';
  v_imp1 uuid := 'c1000001-0000-4000-8000-000000000001';
  v_imp2 uuid := 'c1000002-0000-4000-8000-000000000001';

  v_prod1 uuid;
  v_prod2 uuid;
  v_prod3 uuid;
  v_prod_bulk uuid;
  v_seed_tr uuid;
  v_seed_caso uuid;

  v_pub1 numeric;
  v_pub_sale1 numeric;
  v_pub2 numeric;
  v_base1 numeric;
  v_base2 numeric;

  v_tasa numeric;
  v_group1 uuid;
  v_group2 uuid;
  v_group_bcv uuid;
  v_tr1 public.transaction_requests%rowtype;
  v_tr2 public.transaction_requests%rowtype;
  v_tr_vol public.transaction_requests%rowtype;
  v_tr_after1 public.transaction_requests%rowtype;
  v_tr_after2 public.transaction_requests%rowtype;
  v_tr_bcv public.transaction_requests%rowtype;

  v_quote jsonb;
  v_bulk_res jsonb;
  v_err_code text;
  v_err_msg text;
  v_rejected boolean;
begin
  -- Ensure test retailer and suppliers are active/approved with clean minimums
  update public.profiles
  set kyc_status = 'aprobado',
      account_access_status = 'active',
      deactivated_at = null,
      pedidos_suspendidos_morosidad = false,
      rif = coalesce(nullif(trim(rif), ''), 'J-12345678-9'),
      estado = coalesce(nullif(trim(estado), ''), 'Miranda'),
      ciudad = coalesce(nullif(trim(ciudad), ''), 'Caracas'),
      direccion = coalesce(nullif(trim(direccion), ''), 'Av. Principal'),
      fiscal_maps_url = coalesce(nullif(trim(fiscal_maps_url), ''), 'https://maps.google.com/?q=10.5,-66.9')
  where id = v_aliado;

  update public.profiles
  set pago_solo_divisas = false,
      min_order_amount_ref = 0,
      min_order_units = null,
      catalog_publish_as_platform = false
  where id in (v_imp1, v_imp2);

  -- Ensure a valid BCV rate is active
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  perform public.admin_set_tasa_bcv(50.00, 'manual', null);
  select value_numeric into v_tasa from public.app_global_config where key = 'tasa_bcv';
  if v_tasa <> 50.00 then
    raise exception 'Expected tasa_bcv = 50.00, got %', v_tasa;
  end if;

  -- Step 1: Admin configures global default = 15%, Supplier 1 = NULL (inherits global 15%),
  --         Supplier 2 = 25% override.
  perform public.admin_set_global_catalog_markup_pct(15);
  perform public.admin_set_supplier_catalog_markup_pct(v_imp1, null, false);
  perform public.admin_set_supplier_catalog_markup_pct(v_imp2, 25, true);

  if public.effective_catalog_markup_pct(v_imp1) <> 15.00 then
    raise exception 'Expected imp1 effective markup 15.00, got %', public.effective_catalog_markup_pct(v_imp1);
  end if;
  if public.effective_catalog_markup_pct(v_imp2) <> 25.00 then
    raise exception 'Expected imp2 effective markup 25.00, got %', public.effective_catalog_markup_pct(v_imp2);
  end if;

  -- Create clean test products with known base prices
  insert into public.products (
    owner_id, sku, name, category, price_usd, sale_price_usd, stock, stock_reserved, is_active, min_order_qty,
    discount_rules
  ) values (
    v_imp1, 'AUDIT-MK-P1', 'Producto Base 100 Imp1', 'Frenos', 100.00, 90.00, 50, 0, true, 1,
    '{"volume_tiers":[{"min_units":5,"percent_discount":10}]}'::jsonb
  ) returning id into v_prod1;

  insert into public.products (
    owner_id, sku, name, category, price_usd, sale_price_usd, stock, stock_reserved, is_active, min_order_qty
  ) values (
    v_imp2, 'AUDIT-MK-P2', 'Producto Base 80 Imp2', 'Motor', 80.00, null, 50, 0, true, 1
  ) returning id into v_prod2;

  insert into public.products (
    owner_id, sku, name, category, price_usd, sale_price_usd, stock, stock_reserved, is_active, min_order_qty
  ) values (
    v_imp1, 'AUDIT-MK-P3', 'Producto Alternativo 50 Imp1', 'Frenos', 50.00, null, 50, 0, true, 1
  ) returning id into v_prod3;

  -- Step 2: Verify catalog computed columns match Admin effective markup while preserving price_usd
  select pr.price_usd, public.published_price_usd(pr), public.published_sale_price_usd(pr)
    into v_base1, v_pub1, v_pub_sale1
  from public.products pr where pr.id = v_prod1;

  select pr.price_usd, public.published_price_usd(pr)
    into v_base2, v_pub2
  from public.products pr where pr.id = v_prod2;

  if v_base1 <> 100.00 or v_pub1 <> 115.0000 or v_pub_sale1 <> 103.5000 then
    raise exception 'Catalog price mismatch for prod1: base=%, pub=%, pub_sale=%', v_base1, v_pub1, v_pub_sale1;
  end if;
  if v_base2 <> 80.00 or v_pub2 <> 100.0000 then
    raise exception 'Catalog price mismatch for prod2: base=%, pub=%', v_base2, v_pub2;
  end if;

  -- Seed a $30 credit note for aliado with imp2 to verify credits over published total
  delete from public.aliado_importer_credit_notes
  where aliado_id = v_aliado and importador_id = v_imp2 and status = 'vigente';

  insert into public.transaction_requests (
    aliado_id, importador_id, product_id, status, cantidad,
    precio_total_usd, precio_base_aliado_total, precio_unitario_proveedor, precio_unitario_aliado,
    destino_entrega_usa_perfil
  ) values (
    v_aliado, v_imp2, v_prod2, 'entregado', 1, 100.00, 100.00, 80.00, 100.00, true
  ) returning id into v_seed_tr;

  insert into public.order_postventa_casos (
    transaction_request_id, kind, body, opened_by, opened_role,
    status, resolution, credit_amount, resolved_at, resolved_by
  ) values (
    v_seed_tr, 'devolucion', 'Nota de credito auditoria markup', v_aliado, 'aliado',
    'aprobada_credito', 'credito', 30.00, now(), v_admin
  ) returning id into v_seed_caso;

  insert into public.aliado_importer_credit_notes (
    aliado_id, importador_id, caso_id, amount, remaining, status
  ) values (
    v_aliado, v_imp2, v_seed_caso, 30.00, 30.00, 'vigente'
  );

  -- Step 3: Multi-supplier checkout via aliado_checkout_confirmar_v2
  -- Imp1 in BOLIVARES (qty 2, expected_unit_ref_usd = 115.00)
  -- Imp2 in DIVISAS   (qty 2, expected_unit_ref_usd = 100.00, $30 credit applied)
  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);

  v_group1 := public.aliado_checkout_confirmar_v2(
    gen_random_uuid(),
    jsonb_build_array(
      jsonb_build_object('product_id', v_prod1, 'cantidad', 2, 'expected_unit_ref_usd', 115.00),
      jsonb_build_object('product_id', v_prod2, 'cantidad', 2, 'expected_unit_ref_usd', 100.00)
    ),
    true, null, null,
    '{}'::jsonb, '{}'::jsonb,
    jsonb_build_object(v_imp2::text, true),
    jsonb_build_object(v_imp1::text, 'BOLIVARES', v_imp2::text, 'DIVISAS'),
    '{}'::jsonb, null
  )::uuid;

  select * into strict v_tr1
  from public.transaction_requests
  where checkout_group_id = v_group1 and product_id = v_prod1;

  select * into strict v_tr2
  from public.transaction_requests
  where checkout_group_id = v_group1 and product_id = v_prod2;

  -- Assertions for Imp1 (global 15%, BOLIVARES, BCV = 50)
  if v_tr1.precio_unitario_proveedor <> 100.000000
     or v_tr1.precio_publicado_unitario <> 115.0000
     or v_tr1.catalog_markup_pct_snapshot <> 15.00
     or v_tr1.precio_unitario_aliado <> 115.000000
     or v_tr1.precio_total_usd <> 230.0000
     or v_tr1.total_ref <> 230.00
     or v_tr1.tasa_bcv_aplicada <> 50.00
     or v_tr1.total_bs <> 11500.00
     or (v_tr1.discount_rules ->> 'catalog_markup_pct')::numeric <> 15.00
     or (v_tr1.discount_rules ->> 'base_unit_usd')::numeric <> 100.00
     or (v_tr1.discount_rules ->> 'published_list_unit_usd')::numeric <> 115.00 then
    raise exception 'Imp1 order pricing/snapshot mismatch: prov=%, pub=%, mk=%, aliado=%, total=%, ref=%, bs=%, rules=%',
      v_tr1.precio_unitario_proveedor, v_tr1.precio_publicado_unitario, v_tr1.catalog_markup_pct_snapshot,
      v_tr1.precio_unitario_aliado, v_tr1.precio_total_usd, v_tr1.total_ref, v_tr1.total_bs, v_tr1.discount_rules;
  end if;

  -- Assertions for Imp2 (override 25%, DIVISAS, $30 credit applied -> 200 - 30 = 170)
  if v_tr2.precio_unitario_proveedor <> 80.000000
     or v_tr2.precio_publicado_unitario <> 100.0000
     or v_tr2.catalog_markup_pct_snapshot <> 25.00
     or v_tr2.precio_unitario_aliado <> 100.000000
     or v_tr2.credito_aplicado_monto <> 30.0000
     or v_tr2.precio_total_usd <> 170.0000
     or v_tr2.total_ref <> 170.00 then
    raise exception 'Imp2 order pricing/credit mismatch: prov=%, pub=%, mk=%, aliado=%, cred=%, total=%, ref=%',
      v_tr2.precio_unitario_proveedor, v_tr2.precio_publicado_unitario, v_tr2.catalog_markup_pct_snapshot,
      v_tr2.precio_unitario_aliado, v_tr2.credito_aplicado_monto, v_tr2.precio_total_usd, v_tr2.total_ref;
  end if;

  -- Step 4: Volume discount (10% at qty=5) + DIVISAS sale price must apply over published price (115 * 0.9 = 103.50)
  v_group2 := public.aliado_checkout_confirmar_v2(
    gen_random_uuid(),
    jsonb_build_array(
      jsonb_build_object('product_id', v_prod1, 'cantidad', 5, 'expected_unit_ref_usd', 103.50)
    ),
    true, null, null,
    '{}'::jsonb, '{}'::jsonb, '{}'::jsonb,
    jsonb_build_object(v_imp1::text, 'DIVISAS'),
    '{}'::jsonb, null
  )::uuid;

  select * into strict v_tr_vol
  from public.transaction_requests
  where checkout_group_id = v_group2 and product_id = v_prod1;

  if v_tr_vol.precio_unitario_proveedor <> 100.000000
     or v_tr_vol.precio_publicado_unitario <> 115.0000
     or v_tr_vol.precio_unitario_aliado <> 103.500000
     or v_tr_vol.precio_total_usd <> 517.5000 then
    raise exception 'Volume discount on published price mismatch: prov=%, pub=%, aliado=%, total=%',
      v_tr_vol.precio_unitario_proveedor, v_tr_vol.precio_publicado_unitario,
      v_tr_vol.precio_unitario_aliado, v_tr_vol.precio_total_usd;
  end if;

  -- Step 5: Server MUST reject client-manipulated amounts/prices
  -- 5a: Client tries to pay base price ($100) via expected_unit_ref_usd
  v_rejected := false;
  begin
    perform public.aliado_checkout_confirmar_v2(
      gen_random_uuid(),
      jsonb_build_array(
        jsonb_build_object('product_id', v_prod1, 'cantidad', 1, 'expected_unit_ref_usd', 100.00)
      ),
      true, null, null,
      '{}'::jsonb, '{}'::jsonb, '{}'::jsonb,
      jsonb_build_object(v_imp1::text, 'BOLIVARES'),
      '{}'::jsonb, null
    );
  exception when others then
    v_rejected := true;
    v_err_code := sqlstate;
    v_err_msg := sqlerrm;
  end;
  if not v_rejected or v_err_code <> '22023' then
    raise exception 'Expected 22023 PRICE_MISMATCH for forged expected_unit_ref_usd=100, got rejected=%, code=%, msg=%',
      v_rejected, v_err_code, v_err_msg;
  end if;

  -- 5b: Client tries to inject forged precio_unitario_aliado = 10
  v_rejected := false;
  begin
    perform public.aliado_checkout_confirmar_v2(
      gen_random_uuid(),
      jsonb_build_array(
        jsonb_build_object('product_id', v_prod1, 'cantidad', 1, 'precio_unitario_aliado', 10.00)
      ),
      true, null, null,
      '{}'::jsonb, '{}'::jsonb, '{}'::jsonb,
      jsonb_build_object(v_imp1::text, 'BOLIVARES'),
      '{}'::jsonb, null
    );
  exception when others then
    v_rejected := true;
    v_err_code := sqlstate;
  end;
  if not v_rejected or v_err_code <> '22023' then
    raise exception 'Expected 22023 PRICE_MISMATCH for forged precio_unitario_aliado=10, got rejected=%, code=%',
      v_rejected, v_err_code;
  end if;

  -- 5c: Client tries to inject forged total_usd = 50
  v_rejected := false;
  begin
    perform public.aliado_checkout_confirmar_v2(
      gen_random_uuid(),
      jsonb_build_array(
        jsonb_build_object('product_id', v_prod1, 'cantidad', 2, 'total_usd', 50.00)
      ),
      true, null, null,
      '{}'::jsonb, '{}'::jsonb, '{}'::jsonb,
      jsonb_build_object(v_imp1::text, 'BOLIVARES'),
      '{}'::jsonb, null
    );
  exception when others then
    v_rejected := true;
    v_err_code := sqlstate;
  end;
  if not v_rejected or v_err_code <> '22023' then
    raise exception 'Expected 22023 PRICE_MISMATCH for forged total_usd=50, got rejected=%, code=%',
      v_rejected, v_err_code;
  end if;

  -- 5d: Client tries to inject forged markup_pct = 0
  v_rejected := false;
  begin
    perform public.aliado_checkout_confirmar_v2(
      gen_random_uuid(),
      jsonb_build_array(
        jsonb_build_object('product_id', v_prod1, 'cantidad', 1, 'markup_pct', 0)
      ),
      true, null, null,
      '{}'::jsonb, '{}'::jsonb, '{}'::jsonb,
      jsonb_build_object(v_imp1::text, 'BOLIVARES'),
      '{}'::jsonb, null
    );
  exception when others then
    v_rejected := true;
    v_err_code := sqlstate;
  end;
  if not v_rejected or v_err_code <> '22023' then
    raise exception 'Expected 22023 PRICE_MISMATCH for forged markup_pct=0, got rejected=%, code=%',
      v_rejected, v_err_code;
  end if;

  -- Step 6: Admin edits percentages AFTER orders are confirmed (global 15% -> 40%, imp2 25% -> 5%)
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.admin_set_global_catalog_markup_pct(40);
  perform public.admin_set_supplier_catalog_markup_pct(v_imp2, 5, true);

  -- Verify historical orders & snapshots are 100% immutable
  select * into strict v_tr_after1 from public.transaction_requests where id = v_tr1.id;
  select * into strict v_tr_after2 from public.transaction_requests where id = v_tr2.id;

  if v_tr_after1.precio_total_usd <> v_tr1.precio_total_usd
     or v_tr_after1.precio_unitario_aliado <> v_tr1.precio_unitario_aliado
     or v_tr_after1.precio_unitario_proveedor <> v_tr1.precio_unitario_proveedor
     or v_tr_after1.precio_publicado_unitario <> v_tr1.precio_publicado_unitario
     or v_tr_after1.catalog_markup_pct_snapshot <> 15.00
     or v_tr_after1.total_ref <> v_tr1.total_ref
     or v_tr_after1.total_bs <> v_tr1.total_bs then
    raise exception 'Historical order 1 mutated after markup change!';
  end if;

  if v_tr_after2.precio_total_usd <> v_tr2.precio_total_usd
     or v_tr_after2.precio_unitario_aliado <> v_tr2.precio_unitario_aliado
     or v_tr_after2.precio_unitario_proveedor <> v_tr2.precio_unitario_proveedor
     or v_tr_after2.precio_publicado_unitario <> v_tr2.precio_publicado_unitario
     or v_tr_after2.catalog_markup_pct_snapshot <> 25.00
     or v_tr_after2.total_ref <> v_tr2.total_ref then
    raise exception 'Historical order 2 mutated after markup change!';
  end if;

  -- Verify products.price_usd remained untouched
  if (select price_usd from public.products where id = v_prod1) <> 100.00
     or (select price_usd from public.products where id = v_prod2) <> 80.00 then
    raise exception 'Base price products.price_usd was altered!';
  end if;

  -- Step 7: Verify order_proposal_quote preserves existing line's frozen price (115)
  --         while quoting a newly added catalog item (base 50) at current 40% markup (70)!
  v_quote := public.order_proposal_quote(
    v_tr1.id,
    jsonb_build_object(v_tr1.id::text, 1),
    jsonb_build_object(v_prod3::text, 2)
  );
  -- Expected subtotal: 1 * 115 (frozen existing line) + 2 * 70 (new line at 40% markup) = 255.00
  if (v_quote ->> 'subtotal')::numeric <> 255.00
     or ((v_quote -> 'items' -> 0) ->> 'base')::numeric <> 50.00
     or ((v_quote -> 'items' -> 0) ->> 'published')::numeric <> 70.00
     or ((v_quote -> 'items' -> 0) ->> 'markup_pct')::numeric <> 40.00
     or ((v_quote -> 'items' -> 0) ->> 'ref')::numeric <> 70.00 then
    raise exception 'order_proposal_quote mismatch: %', v_quote;
  end if;

  -- Step 8: Bulk import cannot manipulate markup or published price
  perform set_config('request.jwt.claim.sub', v_imp1::text, true);
  v_bulk_res := public.importador_bulk_upsert_products(
    jsonb_build_array(
      jsonb_build_object(
        'sku', 'AUDIT-BULK-MK-1',
        'name', 'Producto Bulk 60',
        'category', 'Motor',
        'price_usd', 60.00,
        'stock', 20,
        'is_active', true,
        'publish_markup_pct', '0',
        'custom_fields', jsonb_build_object('published_price_usd', 1, 'markup_pct', 0),
        'discount_rules', jsonb_build_object('catalog_markup_pct', 0, 'checkout_ref_unit', 1)
      )
    ),
    '{}'::jsonb
  );
  select id into strict v_prod_bulk from public.products where owner_id = v_imp1 and sku = 'AUDIT-BULK-MK-1';
  if (select price_usd from public.products where id = v_prod_bulk) <> 60.00
     or (select public.published_price_usd(p) from public.products p where p.id = v_prod_bulk) <> 84.0000
     or (select custom_fields ? 'published_price_usd' from public.products where id = v_prod_bulk)
     or (select coalesce(discount_rules ? 'catalog_markup_pct', false) from public.products where id = v_prod_bulk) then
    raise exception 'Bulk import bypassed markup guard! res=%', v_bulk_res;
  end if;

  -- Step 9: Existing BCV flow with updated rate (62.50 Bs/USD) + current global 40% markup
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.admin_set_tasa_bcv(62.50, 'manual', null);

  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  v_group_bcv := public.aliado_checkout_confirmar_v2(
    gen_random_uuid(),
    jsonb_build_array(
      jsonb_build_object('product_id', v_prod_bulk, 'cantidad', 1, 'expected_unit_ref_usd', 84.00)
    ),
    true, null, null,
    '{}'::jsonb, '{}'::jsonb, '{}'::jsonb,
    jsonb_build_object(v_imp1::text, 'BOLIVARES'),
    '{}'::jsonb, null
  )::uuid;

  select * into strict v_tr_bcv
  from public.transaction_requests
  where checkout_group_id = v_group_bcv and product_id = v_prod_bulk;

  -- 84.00 REF * 62.50 Bs/USD = 5250.00 Bs
  if v_tr_bcv.tasa_bcv_aplicada <> 62.50
     or v_tr_bcv.total_ref <> 84.00
     or v_tr_bcv.total_bs <> 5250.00
     or v_tr_bcv.precio_unitario_proveedor <> 60.000000
     or v_tr_bcv.catalog_markup_pct_snapshot <> 40.00 then
    raise exception 'BCV + published markup checkout mismatch: tasa=%, ref=%, bs=%, prov=%, mk=%',
      v_tr_bcv.tasa_bcv_aplicada, v_tr_bcv.total_ref, v_tr_bcv.total_bs,
      v_tr_bcv.precio_unitario_proveedor, v_tr_bcv.catalog_markup_pct_snapshot;
  end if;

  raise notice 'ALL ADMIN CATALOG MARKUP PURCHASE FLOW SQL CHECKS PASSED';
end;
$$;

rollback;
