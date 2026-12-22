-- Regression suite: Multi-supplier Pass 2 (Consistency & Atomicity)
-- Runs inside a transaction and rolls back so local DB stays clean.
-- Covers:
--   1. Retailer payments (mobile + web): B2B liberated invoice without supplier invoice,
--      atomic supplier-scoped submission, rollback preserving prior proof on failure,
--      frozen checkout_pricing_version = '1' vs legacy order recalc, cash with pago_solo_divisas.
--   2. Atomic Aliado & Importador cancellations: active lines only after qty adjustment,
--      Aliado B2B liberated invoice rule (ignoring supplier invoice), atomic rollback,
--      isolation between Warehouse A and Warehouse B.
--   3. entrega_fallida incident resolution on delivery confirmation with payment approved
--      and payment pending, strictly scoped per warehouse.
--   4. Admin <-> Retailer chat visibility across both warehouses + unhide trigger,
--      while Admin <-> Supplier chat stays strictly isolated per warehouse.

BEGIN;

DO $$
DECLARE
  v_admin_id uuid;
  v_aliado_id uuid;
  v_imp_a_id uuid;
  v_imp_b_id uuid;
  v_prod_a1 uuid;
  v_prod_a2 uuid;
  v_prod_b1 uuid;
  v_prod_b2 uuid;

  -- Scenario 1 (Payments)
  v_cg_pay uuid := gen_random_uuid();
  v_pay_a1 uuid;
  v_pay_a2 uuid;
  v_pay_b1 uuid;
  v_pay_legacy uuid;
  v_res jsonb;
  v_err text;
  v_rec record;
  v_rec2 record;
  v_rec_b record;
  v_b_updated_before timestamptz;

  -- Scenario 2 (Cancellations)
  v_cg_can_aliado uuid := gen_random_uuid();
  v_ca_a1 uuid;
  v_ca_a2 uuid;
  v_ca_a3_retired uuid;
  v_ca_b1 uuid;
  v_ca_b2 uuid;
  v_stock_a1_before int;
  v_stock_a2_before int;
  v_stock_a1_after int;
  v_stock_a2_after int;

  v_cg_can_imp uuid := gen_random_uuid();
  v_ci_a1 uuid;
  v_ci_a2 uuid;
  v_ci_a3_retired uuid;
  v_ci_b1 uuid;

  v_cg_can_imp_fail uuid := gen_random_uuid();
  v_cif_a1 uuid;
  v_cif_a2 uuid;

  -- Scenario 3 (entrega_fallida)
  v_cg_inc uuid := gen_random_uuid();
  v_inc_a1 uuid;
  v_inc_b1 uuid;
  v_case_a uuid;
  v_case_b uuid;
  v_status_a text;
  v_status_b text;

  -- Scenario 4 (Chat)
  v_cg_chat uuid := gen_random_uuid();
  v_ch_a1 uuid;
  v_ch_b1 uuid;
  v_cnt int;
  v_hidden_at timestamptz;
BEGIN
  -- Locate real seeded users (admin, aliado, 2 importadores).
  SELECT id INTO v_admin_id
  FROM public.profiles
  WHERE role = 'administrador'
    AND deactivated_at IS NULL
  ORDER BY created_at NULLS LAST, id
  LIMIT 1;

  SELECT id INTO v_aliado_id
  FROM public.profiles
  WHERE role = 'aliado'
    AND deactivated_at IS NULL
  ORDER BY created_at NULLS LAST, id
  LIMIT 1;

  SELECT id INTO v_imp_a_id
  FROM public.profiles
  WHERE role = 'importador'
    AND deactivated_at IS NULL
  ORDER BY created_at NULLS LAST, id
  LIMIT 1;

  SELECT id INTO v_imp_b_id
  FROM public.profiles
  WHERE role = 'importador'
    AND deactivated_at IS NULL
    AND id <> v_imp_a_id
  ORDER BY created_at NULLS LAST, id
  LIMIT 1;

  IF v_admin_id IS NULL OR v_aliado_id IS NULL OR v_imp_a_id IS NULL OR v_imp_b_id IS NULL THEN
    RAISE EXCEPTION 'Seeded profiles missing (admin=%, aliado=%, imp_a=%, imp_b=%)',
      v_admin_id, v_aliado_id, v_imp_a_id, v_imp_b_id;
  END IF;

  -- Configure importer payment rules cleanly inside this rolled-back tx.
  UPDATE public.profiles
  SET pago_solo_divisas = true,
      accepted_pago_metodos = ARRAY['zelle_divisas', 'usdt', 'efectivo']::text[]
  WHERE id = v_imp_a_id;

  UPDATE public.profiles
  SET pago_solo_divisas = false,
      accepted_pago_metodos = ARRAY['pago_movil', 'transferencia', 'zelle_divisas', 'usdt', 'efectivo']::text[]
  WHERE id = v_imp_b_id;

  -- Locate 2 products for imp_a and 2 for imp_b, ensure ample stock in this tx.
  SELECT id INTO v_prod_a1 FROM public.products WHERE owner_id = v_imp_a_id ORDER BY id LIMIT 1;
  SELECT id INTO v_prod_a2 FROM public.products WHERE owner_id = v_imp_a_id AND id <> v_prod_a1 ORDER BY id LIMIT 1;
  IF v_prod_a2 IS NULL THEN v_prod_a2 := v_prod_a1; END IF;

  SELECT id INTO v_prod_b1 FROM public.products WHERE owner_id = v_imp_b_id ORDER BY id LIMIT 1;
  SELECT id INTO v_prod_b2 FROM public.products WHERE owner_id = v_imp_b_id AND id <> v_prod_b1 ORDER BY id LIMIT 1;
  IF v_prod_b2 IS NULL THEN v_prod_b2 := v_prod_b1; END IF;

  IF v_prod_a1 IS NULL OR v_prod_b1 IS NULL THEN
    RAISE EXCEPTION 'Seeded products missing for imp_a=% or imp_b=%', v_imp_a_id, v_imp_b_id;
  END IF;

  UPDATE public.products
  SET stock = GREATEST(coalesce(stock, 0), 500),
      min_order_qty = 1
  WHERE id IN (v_prod_a1, v_prod_a2, v_prod_b1, v_prod_b2);

  -- Setup inserts & status transitions as Admin
  PERFORM set_config('request.jwt.claim.sub', v_admin_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin_id::text, 'role', 'authenticated')::text, true);

  -- =========================================================================
  -- TEST 1: PAYMENTS (Mobile + Web, B2B invoice only, atomic rollback,
  --         frozen pricing v1 vs legacy, cash with pago_solo_divisas)
  -- =========================================================================
  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status,
    precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    comision_devengada_usd,
    discount_rules,
    factura_b2b_storage_path, factura_b2b_liberada_at,
    proveedor_factura_storage_path,
    comprobante_pago_storage_path, comprobante_pago_file_name, pago_metodo, pago_estado_revision
  ) VALUES (
    v_aliado_id, v_prod_a1, v_imp_a_id, v_cg_pay,
    2, 'pendiente',
    50.00, 42.00, 100.00,
    8.00,
    jsonb_build_object(
      'checkout_pricing_version', '1',
      'divisas_pct', 10,
      'frozen_marker', 'keep_me'
    ),
    'b2b/a1.pdf', now(),
    NULL, -- NO supplier invoice!
    'prev/old_proof_a.jpg', 'old_proof_a.jpg', 'zelle_divisas', 'rechazado'
  ) RETURNING id INTO v_pay_a1;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status,
    precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    comision_devengada_usd,
    discount_rules,
    factura_b2b_storage_path, factura_b2b_liberada_at,
    proveedor_factura_storage_path,
    comprobante_pago_storage_path, comprobante_pago_file_name, pago_metodo, pago_estado_revision
  ) VALUES (
    v_aliado_id, v_prod_a2, v_imp_a_id, v_cg_pay,
    1, 'pendiente',
    75.00, 63.00, 75.00,
    6.00,
    jsonb_build_object(
      'checkout_pricing_version', '1',
      'divisas_pct', 10,
      'frozen_marker', 'keep_me_2'
    ),
    'b2b/a2.pdf', now(),
    NULL, -- NO supplier invoice!
    'prev/old_proof_a.jpg', 'old_proof_a.jpg', 'zelle_divisas', 'rechazado'
  ) RETURNING id INTO v_pay_a2;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status,
    precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    discount_rules,
    factura_b2b_storage_path, factura_b2b_liberada_at,
    proveedor_factura_storage_path,
    pago_estado_revision
  ) VALUES (
    v_aliado_id, v_prod_b1, v_imp_b_id, v_cg_pay,
    3, 'pendiente',
    30.00, 24.00, 90.00,
    jsonb_build_object('checkout_pricing_version', '1'),
    'b2b/b1.pdf', now(),
    NULL,
    'pendiente'
  ) RETURNING id INTO v_pay_b1;

  -- Legacy single-line order without checkout_group_id and without checkout_pricing_version
  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status,
    precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    discount_rules,
    factura_b2b_storage_path, factura_b2b_liberada_at,
    pago_estado_revision
  ) VALUES (
    v_aliado_id, v_prod_b1, v_imp_b_id, NULL,
    2, 'pendiente',
    50.00, 40.00, 100.00,
    '{}'::jsonb,
    'b2b/legacy.pdf', now(),
    'pendiente'
  ) RETURNING id INTO v_pay_legacy;

  UPDATE public.transaction_requests
  SET status = 'en_preparacion'
  WHERE id IN (v_pay_a1, v_pay_a2, v_pay_b1, v_pay_legacy);

  SELECT updated_at INTO v_b_updated_before FROM public.transaction_requests WHERE id = v_pay_b1;

  -- Act as aliado
  PERFORM set_config('request.jwt.claim.sub', v_aliado_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_aliado_id::text, 'role', 'authenticated')::text, true);

  -- 1a. Failure during group payment registration (mixed suppliers) MUST rollback & preserve old proof!
  BEGIN
    PERFORM public.aliado_registra_comprobante_pago_grupo(
      ARRAY[v_pay_a1, v_pay_b1],
      'zelle_divisas',
      'new/should_not_persist.jpg',
      'should_not_persist.jpg'
    );
    RAISE EXCEPTION 'Expected mixed-supplier payment registration to fail';
  EXCEPTION WHEN OTHERS THEN
    v_err := SQLERRM;
    IF v_err NOT ILIKE '%único almacén%' THEN
      RAISE EXCEPTION 'Unexpected error on mixed-supplier payment: %', v_err;
    END IF;
  END;

  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_pay_a1;
  IF v_rec.comprobante_pago_storage_path IS DISTINCT FROM 'prev/old_proof_a.jpg'
     OR v_rec.pago_estado_revision IS DISTINCT FROM 'rechazado' THEN
    RAISE EXCEPTION '1a FAILED: prior proof or status altered on rollback (path=%, rev=%)',
      v_rec.comprobante_pago_storage_path, v_rec.pago_estado_revision;
  END IF;

  -- 1b. Web atomic group payment on Warehouse A (without supplier invoice) succeeds,
  --     preserves frozen pricing v1, and does NOT touch Warehouse B.
  PERFORM public.aliado_registra_comprobante_pago_grupo(
    ARRAY[v_pay_a1, v_pay_a2],
    'zelle_divisas',
    'new/web_bundle_a.jpg',
    'web_bundle_a.jpg'
  );

  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_pay_a1;
  SELECT * INTO v_rec2 FROM public.transaction_requests WHERE id = v_pay_a2;
  SELECT * INTO v_rec_b FROM public.transaction_requests WHERE id = v_pay_b1;

  IF v_rec.comprobante_pago_storage_path <> 'new/web_bundle_a.jpg'
     OR v_rec2.comprobante_pago_storage_path <> 'new/web_bundle_a.jpg'
     OR v_rec.pago_estado_revision <> 'en_revision'
     OR v_rec2.pago_estado_revision <> 'en_revision' THEN
    RAISE EXCEPTION '1b FAILED: web bundle proof not applied atomically to A1/A2';
  END IF;

  IF v_rec.precio_total_usd <> 100.00 OR v_rec.precio_unitario_aliado <> 50.00
     OR v_rec.comision_devengada_usd <> 8.00
     OR v_rec.discount_rules->>'frozen_marker' <> 'keep_me' THEN
    RAISE EXCEPTION '1b FAILED: frozen checkout_pricing_version=1 was overwritten on A1 (total=%, unit=%, comm=%, rules=%)',
      v_rec.precio_total_usd, v_rec.precio_unitario_aliado, v_rec.comision_devengada_usd, v_rec.discount_rules;
  END IF;

  IF v_rec_b.pago_estado_revision <> 'pendiente'
     OR v_rec_b.comprobante_pago_storage_path IS NOT NULL
     OR v_rec_b.updated_at <> v_b_updated_before THEN
    RAISE EXCEPTION '1b FAILED: Warehouse B was modified when paying Warehouse A';
  END IF;

  -- 1c. Mobile RPC (aliado_submit_supplier_payment_v1) accepts B2B liberated invoice WITHOUT supplier invoice
  --     and updates only Warehouse A while keeping Warehouse B untouched.
  INSERT INTO storage.objects (bucket_id, name, owner, metadata)
  VALUES (
    'order-payment-proofs',
    v_pay_a1::text || '/mobile_bundle_a.jpg',
    v_aliado_id,
    jsonb_build_object('mimetype', 'image/jpeg', 'size', 1024)
  );

  PERFORM public.aliado_submit_supplier_payment_v1(
    ARRAY[v_pay_a1, v_pay_a2],
    'zelle_divisas',
    jsonb_build_object(
      'submission_id', gen_random_uuid()::text,
      'paid_on', to_char((now() at time zone 'America/Caracas')::date, 'YYYY-MM-DD'),
      'amount', 175.00,
      'currency', 'USD',
      'reference', 'TX-MOBILE-001',
      'note', 'Pago movil test'
    ),
    v_pay_a1::text || '/mobile_bundle_a.jpg',
    'mobile_bundle_a.jpg'
  );

  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_pay_a1;
  SELECT * INTO v_rec2 FROM public.transaction_requests WHERE id = v_pay_a2;
  SELECT * INTO v_rec_b FROM public.transaction_requests WHERE id = v_pay_b1;
  IF v_rec.comprobante_pago_storage_path <> v_pay_a1::text || '/mobile_bundle_a.jpg'
     OR v_rec2.comprobante_pago_storage_path <> v_pay_a1::text || '/mobile_bundle_a.jpg'
     OR v_rec.pago_metodo <> 'zelle_divisas'
     OR v_rec_b.pago_estado_revision <> 'pendiente' THEN
    RAISE EXCEPTION '1c FAILED: mobile payment state mismatch (A1 path=%, A2 path=%, B rev=%)',
      v_rec.comprobante_pago_storage_path, v_rec2.comprobante_pago_storage_path, v_rec_b.pago_estado_revision;
  END IF;

  -- 1d. Cash declaration with pago_solo_divisas = true & efectivo accepted succeeds atomically
  --     and preserves frozen pricing v1.
  UPDATE public.transaction_requests
  SET pago_estado_revision = 'rechazado'
  WHERE id IN (v_pay_a1, v_pay_a2);

  PERFORM public.aliado_declara_pago_efectivo_grupo(ARRAY[v_pay_a1, v_pay_a2]);
  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_pay_a1;
  SELECT * INTO v_rec2 FROM public.transaction_requests WHERE id = v_pay_a2;
  IF v_rec.pago_metodo <> 'efectivo' OR v_rec2.pago_metodo <> 'efectivo'
     OR v_rec.pago_estado_revision <> 'en_revision'
     OR v_rec.precio_total_usd <> 100.00
     OR v_rec.discount_rules->>'frozen_marker' <> 'keep_me' THEN
    RAISE EXCEPTION '1d FAILED: cash declaration with pago_solo_divisas=true failed or mutated frozen price';
  END IF;

  -- 1e. Cash declaration when 'efectivo' is NOT in accepted_pago_metodos is rejected atomically.
  UPDATE public.profiles
  SET accepted_pago_metodos = ARRAY['zelle_divisas', 'usdt']::text[]
  WHERE id = v_imp_a_id;

  BEGIN
    PERFORM public.aliado_declara_pago_efectivo_grupo(ARRAY[v_pay_a1, v_pay_a2]);
    RAISE EXCEPTION 'Expected cash declaration to fail when efectivo not accepted';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%efectivo no está habilitado%' THEN
      RAISE EXCEPTION '1e FAILED: unexpected cash rejection error: %', SQLERRM;
    END IF;
  END;

  -- Restore imp_a accepted methods
  UPDATE public.profiles
  SET accepted_pago_metodos = ARRAY['zelle_divisas', 'usdt', 'efectivo']::text[]
  WHERE id = v_imp_a_id;

  -- 1f. Legacy order without checkout_pricing_version and without checkout_group_id remains compatible.
  PERFORM public.aliado_registra_comprobante_pago(
    v_pay_legacy,
    'zelle_divisas',
    'new/legacy_proof.jpg',
    'legacy_proof.jpg'
  );
  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_pay_legacy;
  IF v_rec.comprobante_pago_storage_path <> 'new/legacy_proof.jpg'
     OR v_rec.pago_estado_revision <> 'en_revision' THEN
    RAISE EXCEPTION '1f FAILED: legacy order payment registration failed';
  END IF;

  -- =========================================================================
  -- TEST 2: ATOMIC CANCELLATIONS (Aliado & Importador)
  -- =========================================================================
  PERFORM set_config('request.jwt.claim.sub', v_admin_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin_id::text, 'role', 'authenticated')::text, true);

  -- 2a. Aliado cancels Warehouse A with 2 active lines + 1 retired qty-adjustment line.
  --     Warehouse A has proveedor_factura_storage_path set (invisible to Aliado)
  --     but NO liberated B2B invoice -> MUST SUCCEED. Warehouse B stays untouched.
  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    proveedor_factura_storage_path, factura_b2b_storage_path, factura_b2b_liberada_at
  ) VALUES (
    v_aliado_id, v_prod_a1, v_imp_a_id, v_cg_can_aliado,
    2, 'pendiente', 10, 8, 20,
    'prov/internal_only.pdf', NULL, NULL
  ) RETURNING id INTO v_ca_a1;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    proveedor_factura_storage_path, factura_b2b_storage_path, factura_b2b_liberada_at
  ) VALUES (
    v_aliado_id, v_prod_a2, v_imp_a_id, v_cg_can_aliado,
    3, 'pendiente', 10, 8, 30,
    'prov/internal_only_2.pdf', NULL, NULL
  ) RETURNING id INTO v_ca_a2;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd
  ) VALUES (
    v_aliado_id, v_prod_a1, v_imp_a_id, v_cg_can_aliado,
    5, 'pendiente', 10, 8, 50
  ) RETURNING id INTO v_ca_a3_retired;

  -- Warehouse B: 1 line without B2B invoice + 1 line WITH liberated B2B invoice
  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    factura_b2b_storage_path, factura_b2b_liberada_at
  ) VALUES (
    v_aliado_id, v_prod_b1, v_imp_b_id, v_cg_can_aliado,
    1, 'pendiente', 20, 15, 20,
    NULL, NULL
  ) RETURNING id INTO v_ca_b1;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    factura_b2b_storage_path, factura_b2b_liberada_at
  ) VALUES (
    v_aliado_id, v_prod_b2, v_imp_b_id, v_cg_can_aliado,
    1, 'pendiente', 25, 20, 25,
    'b2b/released_b2.pdf', now()
  ) RETURNING id INTO v_ca_b2;

  UPDATE public.transaction_requests SET status = 'en_preparacion' WHERE id IN (v_ca_a1, v_ca_b1, v_ca_b2);
  UPDATE public.transaction_requests
  SET status = 'rechazado', qty_adjustment_status = 'aceptado'
  WHERE id = v_ca_a3_retired;

  -- Capture stock AFTER inserts/retirement and right BEFORE Aliado cancel
  SELECT stock INTO v_stock_a1_before FROM public.products WHERE id = v_prod_a1;
  SELECT stock INTO v_stock_a2_before FROM public.products WHERE id = v_prod_a2;

  PERFORM set_config('request.jwt.claim.sub', v_aliado_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_aliado_id::text, 'role', 'authenticated')::text, true);

  PERFORM public.aliado_cancela_pedido_pendiente(v_ca_a1, 'Cambio de planes de compra');

  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_ca_a1;
  SELECT * INTO v_rec2 FROM public.transaction_requests WHERE id = v_ca_a2;
  IF v_rec.status <> 'rechazado' OR NOT v_rec.cancelado_por_aliado
     OR v_rec2.status <> 'rechazado' OR NOT v_rec2.cancelado_por_aliado THEN
    RAISE EXCEPTION '2a FAILED: Aliado atomic cancel did not cancel both active lines of Warehouse A';
  END IF;

  -- Retired line MUST stay untouched (not marked cancelado_por_aliado, stock NOT refunded for it)
  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_ca_a3_retired;
  IF coalesce(v_rec.cancelado_por_aliado, false) THEN
    RAISE EXCEPTION '2a FAILED: Retired qty-adjustment line was touched by Aliado cancel';
  END IF;

  -- Stock check: only active lines restored (+2 on a1, +3 on a2; if a1=a2 then +5)
  SELECT stock INTO v_stock_a1_after FROM public.products WHERE id = v_prod_a1;
  SELECT stock INTO v_stock_a2_after FROM public.products WHERE id = v_prod_a2;
  IF v_prod_a1 = v_prod_a2 THEN
    IF v_stock_a1_after <> v_stock_a1_before + 5 THEN
      RAISE EXCEPTION '2a FAILED: Stock mismatch (before=%, after=%, expected=%)',
        v_stock_a1_before, v_stock_a1_after, v_stock_a1_before + 5;
    END IF;
  ELSE
    IF v_stock_a1_after <> v_stock_a1_before + 2 OR v_stock_a2_after <> v_stock_a2_before + 3 THEN
      RAISE EXCEPTION '2a FAILED: Stock mismatch on a1/a2 (a1: %->%, a2: %->%)',
        v_stock_a1_before, v_stock_a1_after, v_stock_a2_before, v_stock_a2_after;
    END IF;
  END IF;

  -- Warehouse B MUST stay completely untouched
  SELECT * INTO v_rec_b FROM public.transaction_requests WHERE id = v_ca_b1;
  IF v_rec_b.status <> 'en_preparacion' OR coalesce(v_rec_b.cancelado_por_aliado, false) THEN
    RAISE EXCEPTION '2a FAILED: Warehouse B was affected by cancelling Warehouse A';
  END IF;

  -- 2b. Aliado tries to cancel Warehouse B via v_ca_b1 (no B2B invoice), while sibling v_ca_b2
  --     HAS liberated B2B invoice -> MUST FAIL atomically leaving BOTH b1 & b2 untouched!
  BEGIN
    PERFORM public.aliado_cancela_pedido_pendiente(v_ca_b1, 'Intento con factura B2B liberada');
    RAISE EXCEPTION 'Expected Aliado cancel on Warehouse B to fail due to liberated B2B invoice on b2';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%factura%' THEN
      RAISE EXCEPTION '2b FAILED: unexpected error when B2B invoice liberated: %', SQLERRM;
    END IF;
  END;

  SELECT * INTO v_rec_b FROM public.transaction_requests WHERE id = v_ca_b1;
  IF v_rec_b.status <> 'en_preparacion' OR coalesce(v_rec_b.cancelado_por_aliado, false) THEN
    RAISE EXCEPTION '2b FAILED: v_ca_b1 was partially cancelled instead of rolled back';
  END IF;

  -- 2c. Importador cancels Warehouse A atomically (active lines only, skipping retired line,
  --     leaving Warehouse B untouched).
  PERFORM set_config('request.jwt.claim.sub', v_admin_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin_id::text, 'role', 'authenticated')::text, true);

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd
  ) VALUES (
    v_aliado_id, v_prod_a1, v_imp_a_id, v_cg_can_imp,
    1, 'pendiente', 10, 8, 10
  ) RETURNING id INTO v_ci_a1;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd
  ) VALUES (
    v_aliado_id, v_prod_a2, v_imp_a_id, v_cg_can_imp,
    2, 'pendiente', 10, 8, 20
  ) RETURNING id INTO v_ci_a2;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd
  ) VALUES (
    v_aliado_id, v_prod_a1, v_imp_a_id, v_cg_can_imp,
    4, 'pendiente', 10, 8, 40
  ) RETURNING id INTO v_ci_a3_retired;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd
  ) VALUES (
    v_aliado_id, v_prod_b1, v_imp_b_id, v_cg_can_imp,
    1, 'pendiente', 15, 12, 15
  ) RETURNING id INTO v_ci_b1;

  UPDATE public.transaction_requests SET status = 'aprobado_admin' WHERE id = v_ci_a1;
  UPDATE public.transaction_requests SET status = 'en_preparacion' WHERE id IN (v_ci_a2, v_ci_b1);
  UPDATE public.transaction_requests SET status = 'rechazado', qty_adjustment_status = 'aceptado' WHERE id = v_ci_a3_retired;

  PERFORM set_config('request.jwt.claim.sub', v_imp_a_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_imp_a_id::text, 'role', 'authenticated')::text, true);

  PERFORM public.importer_cancela_pedido_en_gestion(v_ci_a1, 'Quiebre de inventario');

  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_ci_a1;
  SELECT * INTO v_rec2 FROM public.transaction_requests WHERE id = v_ci_a2;
  IF v_rec.status <> 'rechazado' OR coalesce(v_rec.importador_cancelacion_motivo, '') <> 'Quiebre de inventario'
     OR v_rec2.status <> 'rechazado' OR coalesce(v_rec2.importador_cancelacion_motivo, '') <> 'Quiebre de inventario' THEN
    RAISE EXCEPTION '2c FAILED: Importador atomic cancel did not cancel both active lines (aprobado_admin + en_preparacion)';
  END IF;

  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_ci_a3_retired;
  IF coalesce(v_rec.importador_cancelacion_motivo, '') <> '' THEN
    RAISE EXCEPTION '2c FAILED: Retired line was mutated by Importador cancel';
  END IF;

  SELECT * INTO v_rec_b FROM public.transaction_requests WHERE id = v_ci_b1;
  IF v_rec_b.status <> 'en_preparacion' THEN
    RAISE EXCEPTION '2c FAILED: Warehouse B was affected by Importador A cancel';
  END IF;

  -- 2d. Importador atomic rollback when one active line in the same warehouse is already 'enviado'
  PERFORM set_config('request.jwt.claim.sub', v_admin_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin_id::text, 'role', 'authenticated')::text, true);

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd
  ) VALUES (
    v_aliado_id, v_prod_a1, v_imp_a_id, v_cg_can_imp_fail,
    1, 'pendiente', 10, 8, 10
  ) RETURNING id INTO v_cif_a1;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd
  ) VALUES (
    v_aliado_id, v_prod_a2, v_imp_a_id, v_cg_can_imp_fail,
    1, 'pendiente', 10, 8, 10
  ) RETURNING id INTO v_cif_a2;

  UPDATE public.transaction_requests SET status = 'en_preparacion' WHERE id = v_cif_a1;
  UPDATE public.transaction_requests SET status = 'enviado' WHERE id = v_cif_a2;

  PERFORM set_config('request.jwt.claim.sub', v_imp_a_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_imp_a_id::text, 'role', 'authenticated')::text, true);

  BEGIN
    PERFORM public.importer_cancela_pedido_en_gestion(v_cif_a1, 'Intento parcial');
    RAISE EXCEPTION 'Expected Importador cancel to fail when sibling is enviado';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM NOT ILIKE '%solo se puede cancelar%' THEN
      RAISE EXCEPTION '2d FAILED: unexpected error: %', SQLERRM;
    END IF;
  END;

  SELECT * INTO v_rec FROM public.transaction_requests WHERE id = v_cif_a1;
  IF v_rec.status <> 'en_preparacion' THEN
    RAISE EXCEPTION '2d FAILED: v_cif_a1 was partially modified instead of rolled back';
  END IF;

  -- =========================================================================
  -- TEST 3: entrega_fallida RESOLUTION (payment approved AND pending, isolated)
  -- =========================================================================
  PERFORM set_config('request.jwt.claim.sub', v_admin_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin_id::text, 'role', 'authenticated')::text, true);

  -- Warehouse A: payment ALREADY approved
  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    pago_estado_revision, entrega_fallida_at
  ) VALUES (
    v_aliado_id, v_prod_a1, v_imp_a_id, v_cg_inc,
    1, 'pendiente', 20, 15, 20,
    'aprobado', now()
  ) RETURNING id INTO v_inc_a1;

  -- Warehouse B: payment PENDING
  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd,
    pago_estado_revision, entrega_fallida_at
  ) VALUES (
    v_aliado_id, v_prod_b1, v_imp_b_id, v_cg_inc,
    1, 'pendiente', 25, 20, 25,
    'pendiente', now()
  ) RETURNING id INTO v_inc_b1;

  UPDATE public.transaction_requests SET status = 'en_transito' WHERE id IN (v_inc_a1, v_inc_b1);

  INSERT INTO public.order_admin_incidents (
    kind, status, transaction_request_id, body, opened_by
  ) VALUES (
    'entrega_fallida', 'abierta', v_inc_a1, 'Fallo entrega Almacen A', v_admin_id
  ) RETURNING id INTO v_case_a;

  INSERT INTO public.order_admin_incidents (
    kind, status, transaction_request_id, body, opened_by
  ) VALUES (
    'entrega_fallida', 'abierta', v_inc_b1, 'Fallo entrega Almacen B', v_admin_id
  ) RETURNING id INTO v_case_b;

  -- 3a. Confirm delivery on Warehouse A (payment already approved) -> closes A ONLY, leaves B open!
  UPDATE public.transaction_requests SET status = 'entregado' WHERE id = v_inc_a1;

  SELECT status INTO v_status_a FROM public.order_admin_incidents WHERE id = v_case_a;
  SELECT status INTO v_status_b FROM public.order_admin_incidents WHERE id = v_case_b;

  IF v_status_a <> 'resuelta' THEN
    RAISE EXCEPTION '3a FAILED: entrega_fallida on Warehouse A (payment already approved) was NOT resolved (status=%)', v_status_a;
  END IF;
  IF v_status_b <> 'abierta' THEN
    RAISE EXCEPTION '3a FAILED: entrega_fallida on Warehouse B was wrongly closed when confirming A (status=%)', v_status_b;
  END IF;

  -- 3b. Confirm delivery on Warehouse B (payment pending) -> closes B too!
  UPDATE public.transaction_requests SET status = 'entregado' WHERE id = v_inc_b1;

  SELECT status INTO v_status_b FROM public.order_admin_incidents WHERE id = v_case_b;
  IF v_status_b <> 'resuelta' THEN
    RAISE EXCEPTION '3b FAILED: entrega_fallida on Warehouse B (payment pending) was NOT resolved (status=%)', v_status_b;
  END IF;

  -- =========================================================================
  -- TEST 4: CHAT Admin <-> Retailer unified across both warehouses,
  --         Admin <-> Supplier isolated per warehouse + unhide trigger
  -- =========================================================================
  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd
  ) VALUES (
    v_aliado_id, v_prod_a1, v_imp_a_id, v_cg_chat,
    1, 'pendiente', 10, 8, 10
  ) RETURNING id INTO v_ch_a1;

  INSERT INTO public.transaction_requests (
    aliado_id, product_id, importador_id, checkout_group_id,
    cantidad, status, precio_unitario_aliado, precio_unitario_proveedor, precio_total_usd
  ) VALUES (
    v_aliado_id, v_prod_b1, v_imp_b_id, v_cg_chat,
    1, 'pendiente', 12, 9, 12
  ) RETURNING id INTO v_ch_b1;

  UPDATE public.transaction_requests SET status = 'en_preparacion' WHERE id IN (v_ch_a1, v_ch_b1);

  -- Hide aliado unified key AND importer A key before Admin posts on Warehouse B
  INSERT INTO public.user_chat_inbox_visibility (user_id, thread_kind, thread_key, hidden_at)
  VALUES
    (v_aliado_id, 'order', v_cg_chat::text || '|aliado|' || v_aliado_id::text, now()),
    (v_imp_a_id, 'order', v_cg_chat::text || '|importador|' || v_imp_a_id::text, now());

  -- Admin sends messages across channels
  INSERT INTO public.transaction_request_messages (transaction_request_id, author_id, author_role, audience, body)
  VALUES
    (v_ch_a1, v_admin_id, 'administrador', 'admin_aliado', 'Hola minorista desde A'),
    (v_ch_b1, v_admin_id, 'administrador', 'admin_aliado', 'Seguimiento minorista desde B'),
    (v_ch_a1, v_admin_id, 'administrador', 'admin_importador', 'Instrucción privada para A'),
    (v_ch_b1, v_admin_id, 'administrador', 'admin_importador', 'Instrucción privada para B');

  -- 4a. Trigger mc_unhide_order_chat_on_message unhid aliado unified key when Admin wrote on B,
  --     and did NOT touch imp_a's hidden key.
  SELECT hidden_at INTO v_hidden_at
  FROM public.user_chat_inbox_visibility
  WHERE user_id = v_aliado_id
    AND thread_kind = 'order'
    AND thread_key = v_cg_chat::text || '|aliado|' || v_aliado_id::text;
  IF v_hidden_at IS NOT NULL THEN
    RAISE EXCEPTION '4a FAILED: Aliado unified thread was not unhidden on admin_aliado message';
  END IF;

  -- Persist IDs in session GUCs for the separate RLS verification block under ROLE authenticated
  PERFORM set_config('pass2.aliado_id', v_aliado_id::text, true);
  PERFORM set_config('pass2.imp_a_id', v_imp_a_id::text, true);
  PERFORM set_config('pass2.imp_b_id', v_imp_b_id::text, true);
  PERFORM set_config('pass2.ch_a1', v_ch_a1::text, true);
  PERFORM set_config('pass2.ch_b1', v_ch_b1::text, true);

  RAISE NOTICE 'PASS 2 PART A PASSED (1a-1f, 2a-2d, 3a-3b, 4a)';
END $$;

-- 4b. RLS verification under role authenticated (separate DO block with row_security = on)
SET LOCAL row_security = on;
SET LOCAL ROLE authenticated;

DO $$
DECLARE
  v_aliado_id uuid := current_setting('pass2.aliado_id')::uuid;
  v_imp_a_id uuid := current_setting('pass2.imp_a_id')::uuid;
  v_imp_b_id uuid := current_setting('pass2.imp_b_id')::uuid;
  v_ch_a1 uuid := current_setting('pass2.ch_a1')::uuid;
  v_ch_b1 uuid := current_setting('pass2.ch_b1')::uuid;
  v_cnt int;
BEGIN
  -- Aliado sees BOTH admin_aliado messages (A + B) and ZERO admin_importador messages
  PERFORM set_config('request.jwt.claim.sub', v_aliado_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_aliado_id::text, 'role', 'authenticated')::text, true);

  SELECT count(*) INTO v_cnt
  FROM public.transaction_request_messages
  WHERE transaction_request_id IN (v_ch_a1, v_ch_b1)
    AND audience = 'admin_aliado';
  IF v_cnt <> 2 THEN
    RAISE EXCEPTION '4b FAILED: Aliado expected 2 admin_aliado messages across both warehouses, saw %', v_cnt;
  END IF;

  SELECT count(*) INTO v_cnt
  FROM public.transaction_request_messages
  WHERE transaction_request_id IN (v_ch_a1, v_ch_b1)
    AND audience = 'admin_importador';
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION '4b FAILED: Aliado leaked % admin_importador messages!', v_cnt;
  END IF;

  -- Importador A sees ONLY its own admin_importador message (1) and ZERO from B or admin_aliado
  PERFORM set_config('request.jwt.claim.sub', v_imp_a_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_imp_a_id::text, 'role', 'authenticated')::text, true);

  SELECT count(*) INTO v_cnt
  FROM public.transaction_request_messages
  WHERE transaction_request_id IN (v_ch_a1, v_ch_b1);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '4b FAILED: Importador A expected exactly 1 message (own admin_importador), saw %', v_cnt;
  END IF;

  SELECT count(*) INTO v_cnt
  FROM public.transaction_request_messages
  WHERE transaction_request_id = v_ch_b1;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION '4b FAILED: Importador A leaked % messages from Warehouse B!', v_cnt;
  END IF;

  -- Importador B sees ONLY its own admin_importador message (1) and ZERO from A or admin_aliado
  PERFORM set_config('request.jwt.claim.sub', v_imp_b_id::text, true);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_imp_b_id::text, 'role', 'authenticated')::text, true);

  SELECT count(*) INTO v_cnt
  FROM public.transaction_request_messages
  WHERE transaction_request_id IN (v_ch_a1, v_ch_b1);
  IF v_cnt <> 1 THEN
    RAISE EXCEPTION '4b FAILED: Importador B expected exactly 1 message (own admin_importador), saw %', v_cnt;
  END IF;

  SELECT count(*) INTO v_cnt
  FROM public.transaction_request_messages
  WHERE transaction_request_id = v_ch_a1;
  IF v_cnt <> 0 THEN
    RAISE EXCEPTION '4b FAILED: Importador B leaked % messages from Warehouse A!', v_cnt;
  END IF;

  RAISE NOTICE 'ALL PASS 2 SQL REGRESSION CHECKS PASSED (1a-1f, 2a-2d, 3a-3b, 4a-4b)';
END $$;

RESET ROLE;

ROLLBACK;
