-- =============================================================================
-- Pass 3 SQL regression suite — Multi-supplier hardening
-- Runs transactionally (BEGIN ... ROLLBACK) against local Supabase Postgres.
-- Covers Blocks A, B, C, D, E with >= 2 warehouses under the same
-- `checkout_group_id` verifying strict per-warehouse isolation.
-- =============================================================================

begin;

do $test$
declare
  v_admin uuid;
  v_aliado uuid;
  v_other_aliado uuid;
  v_imp_a uuid;
  v_imp_b uuid;
  v_prod_a1 uuid;
  v_prod_a2 uuid;
  v_prod_b1 uuid;
  v_aliado_biz text;
  v_cg uuid := gen_random_uuid();
  v_a1 uuid := gen_random_uuid();
  v_a2 uuid := gen_random_uuid();
  v_a_ret uuid := gen_random_uuid();
  v_b1 uuid := gen_random_uuid();
  v_b2 uuid := gen_random_uuid();
  v_carrier_a uuid := gen_random_uuid();
  v_prop_a uuid;
  v_prop_b uuid;
  v_res jsonb;
  v_caso jsonb;
  v_cnt integer;
  v_err text;
  v_exp_before numeric;
  v_exp_after numeric;
  v_badge_before integer;
  v_badge_after integer;
  v_n1 uuid;
  v_n2 uuid;
  v_n3 uuid;
  v_pending uuid[];
  v_quote jsonb;
  v_adj_prop uuid;
  v_tr_check public.transaction_requests%rowtype;
  v_rem_body text;
begin
  -- Seed actors from local DB
  select id into v_admin
  from public.profiles
  where role = 'administrador' and deactivated_at is null
  order by id limit 1;

  select id, coalesce(nullif(btrim(business_name), ''), 'TiendaSecretaTest')
    into v_aliado, v_aliado_biz
  from public.profiles
  where role = 'aliado' and deactivated_at is null
  order by id limit 1;

  select id into v_other_aliado
  from public.profiles
  where role = 'aliado' and id <> v_aliado and deactivated_at is null
  order by id limit 1;

  select id into v_imp_a
  from public.profiles
  where role = 'importador' and deactivated_at is null
  order by id limit 1;

  select id into v_imp_b
  from public.profiles
  where role = 'importador' and id <> v_imp_a and deactivated_at is null
  order by id limit 1;

  if v_admin is null or v_aliado is null or v_imp_a is null or v_imp_b is null then
    raise exception 'Seed insuficiente en BD local (requiere 1 admin, 1 aliado, 2 importadores).';
  end if;

  -- Ensure aliado has a distinctive business_name for PII leak checks
  update public.profiles
  set business_name = 'COMERCIALIZADORA_SECRETA_PASS3_XYZ'
  where id = v_aliado;
  v_aliado_biz := 'COMERCIALIZADORA_SECRETA_PASS3_XYZ';

  -- Ensure imp_a has a warehouse address for pickup test
  update public.profiles
  set direccion = coalesce(nullif(btrim(direccion), ''), 'Av. Principal Almacén A')
  where id = v_imp_a;

  select id into v_prod_a1 from public.products where owner_id = v_imp_a order by id limit 1;
  select id into v_prod_a2 from public.products where owner_id = v_imp_a and id <> v_prod_a1 order by id limit 1;
  if v_prod_a2 is null then v_prod_a2 := v_prod_a1; end if;
  select id into v_prod_b1 from public.products where owner_id = v_imp_b order by id limit 1;

  if v_prod_a1 is null or v_prod_b1 is null then
    raise exception 'Seed insuficiente: faltan productos para imp_a o imp_b.';
  end if;

  update public.products
  set stock = greatest(stock, 100), min_order_qty = 1
  where id in (v_prod_a1, v_prod_a2, v_prod_b1);

  -- Clean up any pre-existing notifications for our test folio checks
  delete from public.notifications where user_id in (v_aliado, v_imp_a, v_imp_b, v_admin)
    and created_at >= now() - interval '1 minute';

  -- =========================================================================
  -- E4: Deferred checkout insert notifications (full warehouse & multi-warehouse)
  -- =========================================================================
  perform set_config(
    'b2b.checkout_delivery_v2',
    jsonb_build_object(
      'user_id', v_aliado,
      'suppliers', jsonb_build_object(
        v_imp_a::text, jsonb_build_object('mode', 'DELIVERY', 'snapshot', '{}'::jsonb),
        v_imp_b::text, jsonb_build_object('mode', 'PICKUP', 'snapshot', jsonb_build_object('label', 'Almacén B'))
      )
    )::text,
    true
  );

  insert into public.transaction_requests (
    id, aliado_id, importador_id, product_id, status, cantidad,
    precio_total_usd, precio_base_aliado_total,
    precio_unitario_proveedor, precio_unitario_aliado,
    checkout_group_id, metodo_pago_moneda, tasa_bcv_aplicada, total_ref, total_bs,
    customer_delivery_mode
  ) values
    (v_a1, v_aliado, v_imp_a, v_prod_a1, 'pendiente', 4, 168.00, 168.00, 30.00, 42.00, v_cg, 'BOLIVARES', 50.00, 168.00, 8400.00, 'DELIVERY'),
    (v_a2, v_aliado, v_imp_a, v_prod_a2, 'pendiente', 3, 30.00, 30.00, 20.00, 10.00, v_cg, 'BOLIVARES', 50.00, 30.00, 1500.00, 'DELIVERY'),
    (v_b1, v_aliado, v_imp_b, v_prod_b1, 'pendiente', 4, 60.00, 60.00, 12.00, 15.00, v_cg, 'BOLIVARES', 50.00, 60.00, 3000.00, 'PICKUP'),
    (v_b2, v_aliado, v_imp_b, v_prod_b1, 'pendiente', 1, 15.00, 15.00, 12.00, 15.00, v_cg, 'BOLIVARES', 50.00, 15.00, 750.00, 'PICKUP');

  perform set_config('b2b.checkout_delivery_v2', '', true);

  set constraints trg_mc_notify_tr_insert immediate;

  -- Importer A received exactly 1 notification with aggregated 7 uds / 198.00 REF
  select count(*) into v_cnt
  from public.notifications n
  where n.user_id = v_imp_a
    and n.dedup_key like 'tr_insert:imp:%'
    and n.body like '%7 uds%'
    and n.body like '%198.00 REF%'
    and n.body not like '%' || v_aliado_biz || '%';
  if v_cnt <> 1 then
    raise exception 'FAIL E4: imp_a debe recibir 1 aviso con 7 uds y 198.00 REF (obtenido %).', v_cnt;
  end if;

  -- Importer B received exactly 1 notification with aggregated 5 uds / 75.00 REF
  select count(*) into v_cnt
  from public.notifications n
  where n.user_id = v_imp_b
    and n.dedup_key like 'tr_insert:imp:%'
    and n.body like '%5 uds%'
    and n.body like '%75.00 REF%';
  if v_cnt <> 1 then
    raise exception 'FAIL E4: imp_b debe recibir 1 aviso con 5 uds y 75.00 REF (obtenido %).', v_cnt;
  end if;

  -- Retailer received exactly 1 notification mentioning 2 almacenes & 12 uds / 273.00 REF
  select count(*) into v_cnt
  from public.notifications n
  where n.user_id = v_aliado
    and n.dedup_key = 'tr_insert:aliado:' || v_cg::text
    and n.body like '%2 almacenes%'
    and n.body like '%12 uds%'
    and n.body like '%273.00 REF%';
  if v_cnt <> 1 then
    raise exception 'FAIL E4: aliado debe recibir 1 aviso multi-almacén con 2 almacenes, 12 uds y 273.00 REF (obtenido %).', v_cnt;
  end if;

  -- Add a retired qty-adjustment row in Warehouse A to test retired-row resilience
  insert into public.transaction_requests (
    id, aliado_id, importador_id, product_id, status, cantidad,
    precio_total_usd, precio_base_aliado_total,
    precio_unitario_proveedor, precio_unitario_aliado,
    original_checkout_group_id, checkout_group_id,
    qty_adjustment_status, at_rechazado
  ) values (
    v_a_ret, v_aliado, v_imp_a, v_prod_a1, 'rechazado', 2,
    40.00, 40.00, 15.00, 20.00,
    v_cg, null,
    'aceptado', now()
  );

  -- =========================================================================
  -- E1: Admin badge counts 1 per checkout_group_id even with 2 warehouses
  -- =========================================================================
  declare
    v_cg_e1 uuid := gen_random_uuid();
    v_e1_a uuid := gen_random_uuid();
    v_e1_b uuid := gen_random_uuid();
  begin
    perform set_config('request.jwt.claim.sub', v_admin::text, true);
    v_badge_before := public.count_order_badge('admin_active');

    insert into public.transaction_requests (
      id, aliado_id, importador_id, product_id, status, cantidad,
      precio_total_usd, precio_base_aliado_total,
      precio_unitario_proveedor, precio_unitario_aliado, checkout_group_id
    ) values
      (v_e1_a, v_aliado, v_imp_a, v_prod_a1, 'pendiente', 1, 10.00, 10.00, 8.00, 10.00, v_cg_e1),
      (v_e1_b, v_aliado, v_imp_b, v_prod_b1, 'pendiente', 1, 10.00, 10.00, 8.00, 10.00, v_cg_e1);

    -- Adding 1 checkout with 2 warehouses must increase admin_active by EXACTLY 1
    if public.count_order_badge('admin_active') <> v_badge_before + 1 then
      raise exception 'FAIL E1: un carrito con 2 almacenes debe sumar exactamente 1 al badge Admin.';
    end if;

    -- Cancelling 1 of 2 warehouses keeps the checkout active (still +1)
    update public.transaction_requests set status = 'rechazado' where id = v_e1_b;
    if public.count_order_badge('admin_active') <> v_badge_before + 1 then
      raise exception 'FAIL E1: al cancelar 1 de 2 almacenes el carrito sigue activo y admin_active no debe bajar.';
    end if;

    -- Cancelling ALL warehouses drops admin_active back to baseline
    update public.transaction_requests set status = 'rechazado' where id = v_e1_a;
    v_badge_after := public.count_order_badge('admin_active');
    if v_badge_after <> v_badge_before then
      raise exception 'FAIL E1: al cancelar TODOS los almacenes del carrito admin_active debe volver al baseline (esperado %, obtenido %).',
        v_badge_before, v_badge_after;
    end if;
  end;

  -- =========================================================================
  -- C2: aliado_effective_open_exposure includes aprobado_admin
  -- =========================================================================
  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  v_exp_before := public.aliado_effective_open_exposure(v_aliado);
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  update public.transaction_requests set status = 'aprobado_admin' where id in (v_a1, v_a2);
  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  v_exp_after := public.aliado_effective_open_exposure(v_aliado);
  if v_exp_after <> v_exp_before then
    raise exception 'FAIL C2: aprobado_admin debe mantenerse en aliado_effective_open_exposure (antes %, después %).',
      v_exp_before, v_exp_after;
  end if;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  update public.transaction_requests set status = 'pendiente' where id in (v_a1, v_a2);

  -- =========================================================================
  -- C1: Catalog adjustment preserves original precio_unitario_proveedor & carrier
  -- =========================================================================
  insert into public.importer_carriers (id, importador_id, company_name, contact_phone, flete_pago_modo, is_active)
  values (v_carrier_a, v_imp_a, 'CarrierPass3', '04141234567', 'incluido_factura', true);

  update public.transaction_requests
  set
    importer_carrier_id = v_carrier_a,
    carrier_decision = 'selected',
    carrier_company_name_snapshot = 'CarrierPass3'
  where id in (v_a1, v_a2);

  perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
  v_quote := public.order_proposal_quote(v_a1, jsonb_build_object(v_a1::text, 2), '{}'::jsonb);
  perform public.importer_propose_catalog_adjustment(
    v_a1, jsonb_build_object(v_a1::text, 2), 'Ajuste parcial test', '{}'::jsonb, v_quote
  );
  select qty_adjustment_proposal_id into v_adj_prop
  from public.transaction_requests where id = v_a1;

  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.admin_send_qty_adjustment_to_aliado(v_adj_prop);

  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  perform public.aliado_respond_catalog_adjustment(v_adj_prop, true, v_quote);

  select * into v_tr_check from public.transaction_requests where id = v_a1;
  if v_tr_check.cantidad <> 2 or v_tr_check.precio_unitario_proveedor <> 30.000000 then
    raise exception 'FAIL C1: ajuste parcial corrompió precio_unitario_proveedor (esperado 30, obtenido %, cant %).',
      v_tr_check.precio_unitario_proveedor, v_tr_check.cantidad;
  end if;
  if v_tr_check.precio_total_usd <> 84.00 or v_tr_check.total_ref <> 84.00 or v_tr_check.total_bs <> 4200.00 then
    raise exception 'FAIL C1: totales escalados inválidos (usd %, ref %, bs %).',
      v_tr_check.precio_total_usd, v_tr_check.total_ref, v_tr_check.total_bs;
  end if;

  -- Legacy direct qty adjustment RPCs must be blocked
  perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
  begin
    perform public.importer_propone_ajuste_cantidad(v_a1, 1, 'bypass');
    raise exception 'FAIL D4: importer_propone_ajuste_cantidad debía rechazar';
  exception when others then
    v_err := sqlerrm;
    if v_err not like '%B2B Conecta%' then raise exception 'FAIL D4 msg inesperado: %', v_err; end if;
  end;

  begin
    perform public.importer_propose_order_quantities(v_a1, jsonb_build_object(v_a1::text, 1), 'bypass');
    raise exception 'FAIL D4: importer_propose_order_quantities debía rechazar';
  exception when others then
    v_err := sqlerrm;
    if v_err not like '%B2B Conecta%' then raise exception 'FAIL D4 msg inesperado: %', v_err; end if;
  end;

  -- Legacy 3-arg carrier selection must be blocked
  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  begin
    perform public.aliado_select_carrier_for_pedido(v_a1, v_carrier_a, null);
    raise exception 'FAIL D4: aliado_select_carrier_for_pedido(3 args) debía rechazar';
  exception when others then
    v_err := sqlerrm;
    if v_err not like '%B2B Conecta asigna el transporte%' then raise exception 'FAIL D4 carrier msg: %', v_err; end if;
  end;

  -- =========================================================================
  -- C3: mc_apply_checkout_importer_credits updates USD/REF/BS and leaks no PII
  -- =========================================================================
  declare
    v_seed_caso_id uuid := gen_random_uuid();
  begin
    insert into public.order_postventa_casos (
      id, transaction_request_id, kind, body, opened_by, opened_role,
      product_id, product_name, affected_qty, status, resolution, credit_amount,
      resolved_at, resolved_by
    ) values (
      v_seed_caso_id, v_a_ret, 'devolucion', 'Caso semilla nota crédito', v_aliado, 'aliado',
      v_prod_a1, 'Producto Test', 1, 'aprobada_credito', 'credito', 20.00,
      now(), v_imp_a
    );

    insert into public.aliado_importer_credit_notes (
      aliado_id, importador_id, caso_id, amount, remaining, status, erp_reference
    ) values (
      v_aliado, v_imp_a, v_seed_caso_id, 20.00, 20.00, 'vigente', 'NC-PASS3-TEST'
    );
  end;

  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  perform public.mc_apply_checkout_importer_credits(v_cg, jsonb_build_object(v_imp_a::text, true));

  -- Verify Warehouse A total_ref & total_bs dropped by 20 REF (from 84+30=114 to 94 REF -> 4700 BS)
  select count(*) into v_cnt
  from (
    select sum(precio_total_usd) as s_usd, sum(total_ref) as s_ref, sum(total_bs) as s_bs
    from public.transaction_requests
    where id in (v_a1, v_a2)
  ) t
  where round(t.s_usd, 2) = 94.00 and round(t.s_ref, 2) = 94.00 and round(t.s_bs, 2) = 4700.00;
  if v_cnt <> 1 then
    raise exception 'FAIL C3: crédito no mantuvo coherentes USD/REF/BS en Almacén A.';
  end if;

  -- Verify Warehouse B untouched
  select count(*) into v_cnt
  from public.transaction_requests
  where id = v_b1 and precio_total_usd = 60.00 and total_ref = 60.00 and total_bs = 3000.00;
  if v_cnt <> 1 then
    raise exception 'FAIL C3: crédito de Almacén A alteró Almacén B.';
  end if;

  -- Verify importer notification has NO retailer business_name
  select count(*) into v_cnt
  from public.notifications n
  where n.user_id = v_imp_a
    and n.dedup_key = 'credit_applied:' || v_cg::text || ':' || v_imp_a::text
    and (n.title like '%' || v_aliado_biz || '%' or n.body like '%' || v_aliado_biz || '%');
  if v_cnt <> 0 then
    raise exception 'FAIL C3: mc_apply_checkout_importer_credits filtró razón social del minorista.';
  end if;

  -- =========================================================================
  -- B2 & B3: Reservations & Atomic Supplier Invoice RPC
  -- =========================================================================
  -- Without reservation, supplier invoice RPC must reject
  perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
  begin
    perform public.importer_submit_proveedor_factura_grupo(v_a1, v_a1::text || '/sin_reserva.pdf', 'sin_reserva.pdf');
    raise exception 'FAIL B3: debía exigir reserva aceptada antes de adjuntar factura.';
  exception when others then
    v_err := sqlerrm;
    if v_err not like '%reserva%' then raise exception 'FAIL B3 msg inesperado: %', v_err; end if;
  end;

  -- Admin proposes reservation for A & B
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_res := public.admin_propone_reserva_pedido(v_a1, (now() at time zone 'America/Caracas')::date + 2);
  v_prop_a := (v_res ->> 'proposal_id')::uuid;
  v_res := public.admin_propone_reserva_pedido(v_b1, (now() at time zone 'America/Caracas')::date + 2);
  v_prop_b := (v_res ->> 'proposal_id')::uuid;

  -- Importer A accepts proposal
  perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
  perform public.importador_responde_reserva_propuesta(v_prop_a, 'aceptada', null);

  -- Admin CANNOT bypass accepted-reservation lock by passing retired row v_a_ret!
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  begin
    perform public.admin_clear_pedido_reserva(v_a_ret);
    raise exception 'FAIL B2: admin_clear_pedido_reserva permitió bypass con línea retirada.';
  exception when others then
    v_err := sqlerrm;
    if v_err not like '%bloqueada hasta su vencimiento%' then
      raise exception 'FAIL B2 msg inesperado: %', v_err;
    end if;
  end;

  -- Cancel a dedicated 2-warehouse checkout's Warehouse B -> its pending proposal becomes superseded & imp_b cannot accept it
  declare
    v_cg_res uuid := gen_random_uuid();
    v_ra uuid := gen_random_uuid();
    v_rb uuid := gen_random_uuid();
    v_prop_rb uuid;
    v_imp_b_badge_before integer;
  begin
    insert into public.transaction_requests (
      id, aliado_id, importador_id, product_id, status, cantidad,
      precio_total_usd, precio_base_aliado_total,
      precio_unitario_proveedor, precio_unitario_aliado, checkout_group_id
    ) values
      (v_ra, v_aliado, v_imp_a, v_prod_a1, 'pendiente', 1, 10.00, 10.00, 8.00, 10.00, v_cg_res),
      (v_rb, v_aliado, v_imp_b, v_prod_b1, 'pendiente', 1, 10.00, 10.00, 8.00, 10.00, v_cg_res);

    perform set_config('request.jwt.claim.sub', v_admin::text, true);
    v_res := public.admin_propone_reserva_pedido(v_rb, (now() at time zone 'America/Caracas')::date + 2);
    v_prop_rb := (v_res ->> 'proposal_id')::uuid;

    perform set_config('request.jwt.claim.sub', v_imp_b::text, true);
    v_imp_b_badge_before := public.count_order_badge('importador');

    perform set_config('request.jwt.claim.sub', v_admin::text, true);
    update public.transaction_requests set status = 'rechazado' where id = v_rb;

    select count(*) into v_cnt
    from public.order_reservation_proposals
    where id = v_prop_rb and status = 'superseded';
    if v_cnt <> 1 then
      raise exception 'FAIL B2: cancelar Almacén B debe marcar superseded su propuesta pendiente.';
    end if;

    perform set_config('request.jwt.claim.sub', v_imp_b::text, true);
    begin
      perform public.importador_responde_reserva_propuesta(v_prop_rb, 'aceptada', null);
      raise exception 'FAIL B2: imp_b no debe poder aceptar reserva en almacén cancelado.';
    exception when others then null;
    end;

    -- E1: imp_b badge drops by 1 even though cancelled row retained reserva_propuesta_estado = 'pendiente'
    if public.count_order_badge('importador') <> v_imp_b_badge_before - 1 then
      raise exception 'FAIL E1: count_order_badge(importador) siguió contando fila cancelada con reserva_propuesta_estado=pendiente.';
    end if;
  end;

  -- B3: Importer A uploads supplier invoice atomically across v_a1 and v_a2 (not v_a_ret, not B)
  perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
  v_res := public.importer_submit_proveedor_factura_grupo(v_a1, v_a1::text || '/fact1.pdf', 'fact1.pdf');
  if (v_res ->> 'updated')::int <> 2 then
    raise exception 'FAIL B3: debía actualizar exactamente 2 líneas activas de A (obtenido %).', v_res;
  end if;
  select count(*) into v_cnt
  from public.transaction_requests
  where id = v_a_ret and proveedor_factura_storage_path is not null;
  if v_cnt <> 0 then
    raise exception 'FAIL B3: no debía tocar la línea retirada v_a_ret.';
  end if;

  -- Simulate Admin sends B2B payment proof (sets proveedor_pago_confirmado_at) and Importer REJECTS it
  update public.transaction_requests
  set
    proveedor_pago_confirmado_at = now(),
    proveedor_pago_revision_estado = 'rechazado',
    proveedor_pago_comprobante_storage_path = 'admin_proveedor_pago/' || v_a1::text || '/comp.pdf'
  where id in (v_a1, v_a2);

  -- Importer MUST be allowed to replace invoice after rejecting B2B payment proof!
  v_res := public.importer_submit_proveedor_factura_grupo(v_a1, v_a1::text || '/fact2.pdf', 'fact2.pdf');
  if (v_res ->> 'updated')::int <> 2 or not ((v_res -> 'old_paths') @> to_jsonb(v_a1::text || '/fact1.pdf')) then
    raise exception 'FAIL B3: debía permitir reemplazo tras rechazo y devolver old_paths (obtenido %).', v_res;
  end if;

  -- Once supplier marks payment as 'recibido', invoice upload MUST be locked
  -- Test this in an isolated nested block (rollback savepoint via exception or dedicated warehouse)
  declare
    v_cg_lock uuid := gen_random_uuid();
    v_la1 uuid := gen_random_uuid();
    v_la2 uuid := gen_random_uuid();
    v_res_lock jsonb;
    v_prop_lock uuid;
  begin
    insert into public.transaction_requests (
      id, aliado_id, importador_id, product_id, status, cantidad,
      precio_total_usd, precio_base_aliado_total,
      precio_unitario_proveedor, precio_unitario_aliado, checkout_group_id
    ) values
      (v_la1, v_aliado, v_imp_a, v_prod_a1, 'pendiente', 1, 20.00, 20.00, 15.00, 20.00, v_cg_lock),
      (v_la2, v_aliado, v_imp_a, v_prod_a2, 'pendiente', 1, 20.00, 20.00, 15.00, 20.00, v_cg_lock);

    perform set_config('request.jwt.claim.sub', v_admin::text, true);
    v_res_lock := public.admin_propone_reserva_pedido(v_la1, (now() at time zone 'America/Caracas')::date + 2);
    v_prop_lock := (v_res_lock ->> 'proposal_id')::uuid;

    perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
    perform public.importador_responde_reserva_propuesta(v_prop_lock, 'aceptada', null);
    perform public.importer_submit_proveedor_factura_grupo(v_la1, v_la1::text || '/locked.pdf', 'locked.pdf');

    update public.transaction_requests
    set proveedor_pago_confirmado_at = now(), proveedor_pago_revision_estado = 'recibido'
    where id in (v_la1, v_la2);

    begin
      perform public.importer_submit_proveedor_factura_grupo(v_la1, v_la1::text || '/fact3.pdf', 'fact3.pdf');
      raise exception 'FAIL B3: debía bloquear factura cuando proveedor_pago_revision_estado = recibido.';
    exception when others then
      v_err := sqlerrm;
      if v_err not like '%bloqueada%' then raise exception 'FAIL B3 lock msg inesperado: %', v_err; end if;
    end;
  end;

  -- =========================================================================
  -- D1, D2, D3: Status transitions preserve carrier, full pickup gate, maps URL, pickup
  -- =========================================================================
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.admin_avanza_pedido_estado(v_a1, 'en_preparacion', 0, 0);
  perform public.admin_avanza_pedido_estado(v_a1, 'pedido_listo', 0, 0);

  -- D1: carrier_decision MUST remain 'selected' after moving to pedido_listo!
  select count(*) into v_cnt
  from public.transaction_requests
  where id in (v_a1, v_a2) and status = 'pedido_listo' and carrier_decision = 'selected' and importer_carrier_id = v_carrier_a;
  if v_cnt <> 2 then
    raise exception 'FAIL D1: carrier_decision fue sobrescrito al pasar a pedido_listo (cnt=%).', v_cnt;
  end if;

  -- D3: importer_confirm_pickup_location propagates to ALL active lines of Warehouse A (not B, not v_a_ret)
  perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
  perform public.importer_confirm_pickup_location(v_a1, 'warehouse', null);
  select count(*) into v_cnt
  from public.transaction_requests
  where id in (v_a1, v_a2) and pickup_confirmed_at is not null and pickup_location_mode = 'warehouse';
  if v_cnt <> 2 then
    raise exception 'FAIL D3: importer_confirm_pickup_location no propagó a todo Almacén A (cnt=%).', v_cnt;
  end if;

  -- D3: admin_set_pedido_ruta_maps_url propagates to ALL active lines of Warehouse A
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.admin_set_pedido_ruta_maps_url(v_a1, 'https://maps.google.com/?q=10.5,-66.9');
  select count(*) into v_cnt
  from public.transaction_requests
  where id in (v_a1, v_a2) and admin_ruta_maps_url = 'https://maps.google.com/?q=10.5,-66.9';
  if v_cnt <> 2 then
    raise exception 'FAIL D3: admin_set_pedido_ruta_maps_url no propagó a todo Almacén A (cnt=%).', v_cnt;
  end if;
  select count(*) into v_cnt
  from public.transaction_requests
  where id in (v_b1, v_b2, v_a_ret) and admin_ruta_maps_url is not null;
  if v_cnt <> 0 then
    raise exception 'FAIL D3: admin_set_pedido_ruta_maps_url contaminó B o v_a_ret.';
  end if;

  -- D3b: Separate freight (pago_separado) propagates across ALL active lines of warehouse
  declare
    v_cg_flete uuid := gen_random_uuid();
    v_fa1 uuid := gen_random_uuid();
    v_fa2 uuid := gen_random_uuid();
    v_fb1 uuid := gen_random_uuid();
    v_carrier_sep uuid := gen_random_uuid();
  begin
    insert into public.importer_carriers (id, importador_id, company_name, contact_phone, flete_pago_modo, accepted_pago_metodos, is_active)
    values (v_carrier_sep, v_imp_a, 'FleteSepPass3', '04147654321', 'pago_separado', array['pago_movil'], true);

    insert into public.transaction_requests (
      id, aliado_id, importador_id, product_id, status, cantidad,
      precio_total_usd, precio_base_aliado_total,
      precio_unitario_proveedor, precio_unitario_aliado, checkout_group_id,
      importer_carrier_id, carrier_decision, carrier_flete_pago_modo_snapshot
    ) values
      (v_fa1, v_aliado, v_imp_a, v_prod_a1, 'pendiente', 1, 20.00, 20.00, 15.00, 20.00, v_cg_flete, v_carrier_sep, 'selected', 'pago_separado'),
      (v_fa2, v_aliado, v_imp_a, v_prod_a2, 'pendiente', 1, 20.00, 20.00, 15.00, 20.00, v_cg_flete, v_carrier_sep, 'selected', 'pago_separado'),
      (v_fb1, v_aliado, v_imp_b, v_prod_b1, 'pendiente', 1, 20.00, 20.00, 15.00, 20.00, v_cg_flete, null, 'not_applicable', null);

    perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
    perform public.importer_submit_flete_factura_grupo(v_fa1, v_fa1::text || '/flete.pdf', 'flete.pdf');
    select count(*) into v_cnt
    from public.transaction_requests
    where id in (v_fa1, v_fa2) and flete_factura_storage_path = v_fa1::text || '/flete.pdf';
    if v_cnt <> 2 then
      raise exception 'FAIL D3b: importer_submit_flete_factura_grupo no propagó a todo Almacén A.';
    end if;

    perform set_config('request.jwt.claim.sub', v_aliado::text, true);
    perform public.aliado_registra_comprobante_flete_pago(v_fa1, 'pago_movil', v_fa1::text || '/flete_comp.pdf', 'flete_comp.pdf');
    select count(*) into v_cnt
    from public.transaction_requests
    where id in (v_fa1, v_fa2) and flete_pago_estado_revision = 'en_revision';
    if v_cnt <> 2 then
      raise exception 'FAIL D3b: aliado_registra_comprobante_flete_pago no propagó a todo Almacén A.';
    end if;

    perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
    perform public.importador_set_flete_pago_revision_estado(v_fa1, 'aprobado', null);
    select count(*) into v_cnt
    from public.transaction_requests
    where id in (v_fa1, v_fa2) and flete_pago_estado_revision = 'aprobado';
    if v_cnt <> 2 then
      raise exception 'FAIL D3b: importador_set_flete_pago_revision_estado no propagó a todo Almacén A.';
    end if;

    select count(*) into v_cnt
    from public.transaction_requests
    where id = v_fb1 and flete_factura_storage_path is not null;
    if v_cnt <> 0 then
      raise exception 'FAIL D3b: flete de Almacén A contaminó Almacén B.';
    end if;
  end;

  -- E1: PICKUP + pedido_listo counts in aliado badge
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.admin_avanza_pedido_estado(v_b1, 'en_preparacion', 0, 0);
  perform public.admin_avanza_pedido_estado(v_b1, 'pedido_listo', 0, 0);
  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  if public.count_order_badge('aliado') < 1 then
    raise exception 'FAIL E1: aliado badge debe incluir almacén PICKUP en pedido_listo.';
  end if;

  -- D2: Expired reservation on sibling v_a2 blocks en_transito for the whole warehouse atomically
  update public.transaction_requests set reserva_vence_at = now() - interval '1 hour' where id = v_a2;
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  begin
    perform public.admin_avanza_pedido_estado(v_a1, 'en_transito', 0, 0);
    raise exception 'FAIL D2: debía bloquear tránsito si línea hermana v_a2 tiene reserva vencida.';
  exception when others then
    v_err := sqlerrm;
    if v_err not like '%reserva%' then raise exception 'FAIL D2 msg inesperado: %', v_err; end if;
  end;
  select count(*) into v_cnt from public.transaction_requests where id in (v_a1, v_a2) and status = 'pedido_listo';
  if v_cnt <> 2 then
    raise exception 'FAIL D2: el rechazo dejó estado parcial en Almacén A.';
  end if;

  -- Fix reservation on v_a2 -> en_transito succeeds atomically on v_a1 and v_a2
  update public.transaction_requests set reserva_vence_at = now() + interval '2 days' where id = v_a2;
  perform public.admin_avanza_pedido_estado(v_a1, 'en_transito', 1, 2);
  select count(*) into v_cnt from public.transaction_requests where id in (v_a1, v_a2) and status = 'en_transito';
  if v_cnt <> 2 then
    raise exception 'FAIL D2: en_transito no avanzó ambas líneas de A.';
  end if;

  -- =========================================================================
  -- B1 & A3 & E3: Delinquency based on liberated B2B invoice + mediated notifications + reminders
  -- =========================================================================
  -- Warehouse A: B2B invoice attached & liberated (2 steps, respecting tr_clear_factura_b2b_liberada_on_b2b_path_change), NO supplier invoice -> MUST be moroso on entregado
  update public.transaction_requests
  set
    proveedor_factura_storage_path = null,
    factura_b2b_storage_path = 'factura_b2b/' || v_a1::text || '/b2b.pdf',
    pago_estado_revision = 'pendiente'
  where id in (v_a1, v_a2);

  update public.transaction_requests
  set factura_b2b_liberada_at = now()
  where id in (v_a1, v_a2);

  -- Warehouse B: supplier invoice present, NO B2B invoice liberated -> MUST NOT be moroso
  update public.transaction_requests
  set
    proveedor_factura_storage_path = v_b1::text || '/prov_b.pdf',
    factura_b2b_storage_path = null,
    factura_b2b_liberada_at = null,
    pago_estado_revision = 'pendiente'
  where id in (v_b1, v_b2);

  delete from public.notifications where type = 'morosidad' and user_id in (v_aliado, v_imp_a, v_imp_b, v_admin);

  -- Deliver both warehouses
  update public.transaction_requests set status = 'entregado', at_entregado = now() - interval '24 hours' where id in (v_a1, v_a2, v_b1, v_b2);

  select * into v_tr_check from public.transaction_requests where id = v_a1;
  if not public.tr_is_moroso_pago_pendiente(v_tr_check) then
    raise exception 'FAIL B1: Almacén A con factura B2B liberada debe ser moroso aunque no tenga factura proveedor.';
  end if;

  select * into v_tr_check from public.transaction_requests where id = v_b1;
  if public.tr_is_moroso_pago_pendiente(v_tr_check) then
    raise exception 'FAIL B1: Almacén B sin factura B2B liberada NO debe ser moroso.';
  end if;

  -- A3: Exactly 1 morosidad notification to aliado, 0 to imp_a (no PII leak!)
  select count(*) into v_cnt
  from public.notifications where user_id = v_aliado and type = 'morosidad';
  if v_cnt <> 1 then
    raise exception 'FAIL A3: aliado debe recibir exactamente 1 aviso de morosidad (recibió %).', v_cnt;
  end if;
  select count(*) into v_cnt
  from public.notifications where user_id = v_imp_a and type = 'morosidad';
  if v_cnt <> 0 then
    raise exception 'FAIL A3: imp_a NO debe recibir notificaciones de morosidad del minorista (recibió %).', v_cnt;
  end if;

  -- E3: Reminder counts distinct warehouses (1 pedido(s)), not 2 lines
  delete from public.aliado_pago_pendiente_reminder_sent where aliado_id = v_aliado;
  delete from public.notifications where user_id = v_aliado and title like 'Recordatorio%';
  perform public.run_aliado_pago_pendiente_reminders();
  select body into v_rem_body
  from public.notifications
  where user_id = v_aliado and title = 'Recordatorio · pago pendiente'
  order by created_at desc limit 1;
  if v_rem_body is null or v_rem_body not like '%Tiene 1 pedido(s)%' then
    -- Note: if local DB has other pre-existing delinquent warehouses for v_aliado, check exact distinct warehouse count
    select count(distinct (tr2.importador_id::text || ':' || public.mc_tr_notif_anchor_id(tr2)::text))::int
      into v_cnt
    from public.transaction_requests tr2
    where tr2.aliado_id = v_aliado and public.tr_is_moroso_pago_pendiente(tr2);
    if v_rem_body is null or v_rem_body not like format('%%Tiene %s pedido(s)%%', v_cnt) then
      raise exception 'FAIL E3: recordatorio no contó almacenes distintos (esperado %, body=%).', v_cnt, v_rem_body;
    end if;
  end if;

  -- =========================================================================
  -- B4 & E2: Payment approval active-only + admin_pending_action_notification_ids
  -- =========================================================================
  update public.transaction_requests
  set
    pago_estado_revision = 'en_revision',
    pago_metodo = 'pago_movil',
    comprobante_pago_storage_path = v_a1::text || '/pago_a.pdf'
  where id in (v_a1, v_a2, v_a_ret);

  -- E2: Test admin_pending_action_notification_ids with retired anchor + en_revision + rechazado with confirmed_at
  update public.transaction_requests
  set proveedor_pago_revision_estado = 'rechazado', proveedor_pago_confirmado_at = now()
  where id in (v_a1, v_a2);

  insert into public.notifications (user_id, title, body, type, related_id)
  values (v_admin, 'Pago en revisión', 'Test', 'pago', v_a_ret::text)
  returning id into v_n1;

  insert into public.notifications (user_id, title, body, type, related_id)
  values (v_admin, 'Diferencia proveedor', 'Test', 'pago_proveedor_diferencia', v_a_ret::text)
  returning id into v_n2;

  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  v_pending := public.admin_pending_action_notification_ids(array[v_n1, v_n2]);
  if not (v_n1 = any(v_pending)) or not (v_n2 = any(v_pending)) then
    raise exception 'FAIL E2: admin_pending_action_notification_ids no detectó pago en_revision y diferencia proveedor (obtenido %).', v_pending;
  end if;

  -- Legacy importador_set_pago_revision_estado MUST reject mediated orders
  perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
  begin
    perform public.importador_set_pago_revision_estado(v_a1, 'aprobado', null);
    raise exception 'FAIL D4: importador_set_pago_revision_estado debía rechazar pedido mediado.';
  exception when others then
    v_err := sqlerrm;
    if v_err not like '%B2B Conecta%' then raise exception 'FAIL D4 msg inesperado: %', v_err; end if;
  end;

  -- B4: Admin approves payment -> updates ONLY active v_a1/v_a2, leaves retired v_a_ret untouched
  delete from public.notifications where user_id in (v_aliado, v_imp_a) and title in ('Pago confirmado', 'Pago aliado confirmado');
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform public.admin_aprobar_pago_aliado(v_a1);

  select count(*) into v_cnt from public.transaction_requests where id in (v_a1, v_a2) and pago_estado_revision = 'aprobado';
  if v_cnt <> 2 then raise exception 'FAIL B4: no aprobó las 2 líneas activas de A.'; end if;
  select count(*) into v_cnt from public.transaction_requests where id = v_a_ret and pago_estado_revision = 'en_revision';
  if v_cnt <> 1 then raise exception 'FAIL B4: mutó indebidamente la línea retirada v_a_ret.'; end if;

  -- A3: Regularization notified aliado ONCE and NEVER notified imp_a
  select count(*) into v_cnt from public.notifications where user_id = v_aliado and title = 'Pago confirmado';
  if v_cnt <> 1 then raise exception 'FAIL A3: regularización debía notificar 1 vez al aliado (recibió %).', v_cnt; end if;
  select count(*) into v_cnt from public.notifications where user_id = v_imp_a and title in ('Pago confirmado', 'Pago aliado confirmado');
  if v_cnt <> 0 then raise exception 'FAIL A3: regularización NO debe notificar al importador (recibió %).', v_cnt; end if;

  -- =========================================================================
  -- A2: Mediated postventa messages & replacement order without PII leak
  -- =========================================================================
  delete from public.transaction_request_messages where transaction_request_id = v_a1;
  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  v_caso := public.register_order_postventa_caso(
    v_a1, 'devolucion', 'Producto con defecto de fábrica', 1, 'cambio',
    jsonb_build_array(jsonb_build_object('path', v_a1::text || '/foto1.jpg', 'kind', 'image', 'mime', 'image/jpeg', 'size', 1024))
  );

  select count(*) into v_cnt
  from public.transaction_request_messages
  where transaction_request_id = v_a1 and audience = 'admin_aliado';
  if v_cnt <> 1 then
    raise exception 'FAIL A2: devolución del aliado debe publicarse en audience = admin_aliado.';
  end if;

  perform set_config('request.jwt.claim.sub', v_imp_a::text, true);
  perform public.resolve_order_postventa_caso(v_a1, 'cambio', null);

  select count(*) into v_cnt
  from public.transaction_request_messages
  where transaction_request_id = v_a1 and audience = 'admin_importador';
  if v_cnt <> 1 then
    raise exception 'FAIL A2: resolución del importador debe publicarse en audience = admin_importador.';
  end if;

  select count(*) into v_cnt
  from public.transaction_request_messages
  where transaction_request_id = v_a1 and audience = 'shared';
  if v_cnt <> 0 then
    raise exception 'FAIL A2: postventa nunca debe publicar en audience = shared.';
  end if;

  -- Advance replacement order -> delivered notification to imp_a MUST NOT contain retailer business_name
  perform public.advance_replacement_order((v_caso ->> 'id')::uuid, 'en_transito');
  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  perform public.advance_replacement_order((v_caso ->> 'id')::uuid, 'entregado');

  select count(*) into v_cnt
  from public.notifications n
  where n.user_id = v_imp_a
    and n.title like '%Cambio recibido%'
    and (n.title like '%' || v_aliado_biz || '%' or n.body like '%' || v_aliado_biz || '%');
  if v_cnt <> 0 then
    raise exception 'FAIL A2: advance_replacement_order filtró business_name del minorista al importador.';
  end if;

  -- =========================================================================
  -- A1: Prepare Storage objects for RLS verification under ROLE authenticated
  -- =========================================================================
  -- Set historical bundle path on Warehouse A, modern path on A, B2B invoice on A
  -- whose folder uses retired anchor v_a_ret while active sibling v_a2 has it liberated.
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  update public.transaction_requests
  set
    proveedor_factura_storage_path = 'bundle_' || v_cg::text || '/hist_a.pdf',
    factura_b2b_storage_path = 'factura_b2b/' || v_a_ret::text || '/b2b.pdf'
  where id = v_a2;

  update public.transaction_requests
  set factura_b2b_liberada_at = now()
  where id = v_a2;

  insert into storage.objects (bucket_id, name, owner)
  values
    ('order-invoices', 'bundle_' || v_cg::text || '/hist_a.pdf', v_imp_a),
    ('order-invoices', v_a2::text || '/modern_a.pdf', v_imp_a),
    ('order-invoices', 'factura_b2b/' || v_a_ret::text || '/b2b.pdf', v_admin);

  -- Save IDs in session config for authenticated RLS block below
  perform set_config('pass3.cg', v_cg::text, true);
  perform set_config('pass3.a1', v_a_ret::text, true);
  perform set_config('pass3.a2', v_a2::text, true);
  perform set_config('pass3.imp_a', v_imp_a::text, true);
  perform set_config('pass3.imp_b', v_imp_b::text, true);
  perform set_config('pass3.aliado', v_aliado::text, true);
  perform set_config('pass3.other_aliado', coalesce(v_other_aliado::text, gen_random_uuid()::text), true);

  raise notice 'PASS 3 PART A PASSED (A2, A3, B1-B4, C1-C3, D1-D4, E1-E4)';
end
$test$;

-- =============================================================================
-- A1: Real PostgreSQL RLS check under ROLE authenticated on storage.objects
-- =============================================================================
set local role authenticated;
set local row_security = on;

do $rls$
declare
  v_cg text := current_setting('pass3.cg');
  v_a1 text := current_setting('pass3.a1');
  v_a2 text := current_setting('pass3.a2');
  v_imp_a text := current_setting('pass3.imp_a');
  v_imp_b text := current_setting('pass3.imp_b');
  v_aliado text := current_setting('pass3.aliado');
  v_other_aliado text := current_setting('pass3.other_aliado');
  v_cnt integer;
begin
  -- 1) Importer B (same checkout_group_id!) MUST NOT see, update, delete, or insert under Importer A's bundle or folder
  perform set_config('request.jwt.claim.sub', v_imp_b, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);

  select count(*) into v_cnt
  from storage.objects
  where bucket_id = 'order-invoices'
    and name in ('bundle_' || v_cg || '/hist_a.pdf', v_a2 || '/modern_a.pdf', 'factura_b2b/' || v_a1 || '/b2b.pdf');
  if v_cnt <> 0 then
    raise exception 'FAIL A1: imp_b pudo leer % objeto(s) del Almacén A o factura B2B!', v_cnt;
  end if;

  -- imp_b cannot UPDATE or DELETE imp_a's historical bundle object
  update storage.objects set metadata = '{}'::jsonb
  where bucket_id = 'order-invoices' and name = 'bundle_' || v_cg || '/hist_a.pdf';
  get diagnostics v_cnt = row_count;
  if v_cnt <> 0 then
    raise exception 'FAIL A1: imp_b pudo actualizar bundle histórico de imp_a.';
  end if;

  -- Verify DELETE/UPDATE/SELECT policy predicate `order_inv_storage_importador_puede_acceder`
  -- returns false for imp_b on imp_a's historical bundle & modern files
  if public.order_inv_storage_importador_puede_acceder('bundle_' || v_cg || '/hist_a.pdf') then
    raise exception 'FAIL A1: order_inv_storage_importador_puede_acceder devolvió true para imp_b en bundle histórico de imp_a.';
  end if;
  if public.order_inv_storage_importador_puede_acceder('bundle_' || v_cg || '/spoof_b.pdf') then
    raise exception 'FAIL A1: order_inv_storage_importador_puede_acceder devolvió true para imp_b en bundle arbitrario.';
  end if;
  if public.order_inv_storage_importador_puede_acceder(v_a2 || '/modern_a.pdf') then
    raise exception 'FAIL A1: order_inv_storage_importador_puede_acceder devolvió true para imp_b en carpeta moderna de imp_a.';
  end if;

  -- imp_b cannot INSERT arbitrary file into bundle_<cg>/
  begin
    insert into storage.objects (bucket_id, name, owner)
    values ('order-invoices', 'bundle_' || v_cg || '/spoof_b.pdf', v_imp_b::uuid);
    raise exception 'FAIL A1: imp_b pudo insertar en bundle_<cg>/ compartido.';
  exception when insufficient_privilege then null;
  end;

  -- 2) Importer A preserves read access to BOTH its historical bundle invoice and its modern folder
  perform set_config('request.jwt.claim.sub', v_imp_a, true);
  select count(*) into v_cnt
  from storage.objects
  where bucket_id = 'order-invoices'
    and name in ('bundle_' || v_cg || '/hist_a.pdf', v_a2 || '/modern_a.pdf');
  if v_cnt <> 2 then
    raise exception 'FAIL A1: imp_a perdió acceso a sus propios archivos (esperado 2, obtenido %).', v_cnt;
  end if;

  -- 3) Retailer can still read liberated factura_b2b even though anchor row v_a1 was retired!
  perform set_config('request.jwt.claim.sub', v_aliado, true);
  select count(*) into v_cnt
  from storage.objects
  where bucket_id = 'order-invoices'
    and name = 'factura_b2b/' || v_a1 || '/b2b.pdf';
  if v_cnt <> 1 then
    raise exception 'FAIL A1: aliado no pudo leer factura_b2b liberada tras retiro de línea ancla (cnt=%).', v_cnt;
  end if;

  -- Retailer CANNOT read supplier internal invoices
  select count(*) into v_cnt
  from storage.objects
  where bucket_id = 'order-invoices'
    and name in ('bundle_' || v_cg || '/hist_a.pdf', v_a2 || '/modern_a.pdf');
  if v_cnt <> 0 then
    raise exception 'FAIL A1: aliado pudo leer facturas internas del proveedor (cnt=%).', v_cnt;
  end if;

  -- 4) Another retailer CANNOT read factura_b2b
  perform set_config('request.jwt.claim.sub', v_other_aliado, true);
  select count(*) into v_cnt
  from storage.objects
  where bucket_id = 'order-invoices'
    and name = 'factura_b2b/' || v_a1 || '/b2b.pdf';
  if v_cnt <> 0 then
    raise exception 'FAIL A1: otro aliado pudo leer factura_b2b ajena.';
  end if;

  raise notice 'ALL PASS 3 SQL REGRESSION CHECKS PASSED (A1-A3, B1-B4, C1-C3, D1-D4, E1-E4)';
end
$rls$;

reset role;
rollback;
