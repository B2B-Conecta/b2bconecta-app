-- Regresión SQL (transaccional, ROLLBACK al final):
-- Control exclusivo de Admin sobre el porcentaje de publicación de productos,
-- protección contra escritura de proveedores, carga masiva y preservación de snapshots.

begin;

do $$
declare
  v_admin uuid;
  v_aliado uuid;
  v_imp uuid;
  v_prod uuid;
  v_cg uuid := gen_random_uuid();
  v_tr_hist uuid := gen_random_uuid();

  v_settings jsonb;
  v_res jsonb;
  v_bulk jsonb;
  v_eff numeric;
  v_ov numeric;
  v_bulk_en boolean;
  v_base_price numeric;
  v_custom jsonb;
  v_snap_ref numeric;
  v_snap_bs numeric;
  v_audit_cnt integer;
begin
  select id into v_admin
  from public.profiles
  where role = 'administrador' and deactivated_at is null
  order by id limit 1;

  select id into v_aliado
  from public.profiles
  where role = 'aliado' and deactivated_at is null
  order by id limit 1;

  select id into v_imp
  from public.profiles
  where role = 'importador' and deactivated_at is null
  order by id limit 1;

  select id into v_prod
  from public.products
  where owner_id = v_imp
  order by id limit 1;

  if v_admin is null or v_aliado is null or v_imp is null or v_prod is null then
    raise exception 'Faltan actores/producto base en la BD local.';
  end if;

  update public.products set stock = greatest(coalesce(stock, 0), 30) where id = v_prod;

  -- Asegurar tasa BCV para el snapshot histórico
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  perform public.admin_set_tasa_bcv(50.0000, 'manual', null);

  -- Snapshot histórico antes de cambiar porcentajes
  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id,
    cantidad, precio_total_usd, total_ref, metodo_pago_moneda,
    tasa_bcv_aplicada, total_bs, status, pago_estado_revision
  )
  values (
    v_tr_hist, v_cg, v_aliado, v_imp, v_prod,
    10, 100.00, 100.00, 'BOLIVARES',
    50.0000, 5000.00, 'pendiente', 'pendiente'
  );

  -- 1) Admin define porcentaje global (12.50%) y proveedor sin override hereda 12.50%.
  perform public.admin_set_supplier_catalog_markup_pct(v_imp, null, false);
  v_res := public.admin_set_global_catalog_markup_pct(12.5);

  select platform_catalog_markup_pct, platform_catalog_markup_override_pct
    into v_eff, v_ov
  from public.profiles where id = v_imp;

  if v_eff <> 12.50 or v_ov is not null then
    raise exception 'Fallo #1a: proveedor no heredó global 12.50 (eff=%, ov=%)', v_eff, v_ov;
  end if;

  -- Admin define override por proveedor (25.00%) + habilita columna masiva.
  v_res := public.admin_set_supplier_catalog_markup_pct(v_imp, 25.00, true);
  select platform_catalog_markup_pct, platform_catalog_markup_override_pct, platform_catalog_markup_bulk_column_enabled
    into v_eff, v_ov, v_bulk_en
  from public.profiles where id = v_imp;

  if v_eff <> 25.00 or v_ov <> 25.00 or v_bulk_en is distinct from true then
    raise exception 'Fallo #1b: override proveedor no persistió (eff=%, ov=%, bulk=%)', v_eff, v_ov, v_bulk_en;
  end if;

  -- Validar fórmula oficial (base 40.00 + 25% = 50.0000)
  if public.catalog_published_price_usd(40.00, v_eff) <> 50.0000 then
    raise exception 'Fallo #6: fórmula publicada incorrecta';
  end if;

  -- 2) Admin restablece proveedor al valor global (12.50%) y vuelve a poner override 25% para pruebas de carga masiva.
  perform public.admin_set_supplier_catalog_markup_pct(v_imp, null, null);
  select platform_catalog_markup_pct, platform_catalog_markup_override_pct
    into v_eff, v_ov
  from public.profiles where id = v_imp;

  if v_eff <> 12.50 or v_ov is not null then
    raise exception 'Fallo #2: reset al global falló (eff=%, ov=%)', v_eff, v_ov;
  end if;

  perform public.admin_set_supplier_catalog_markup_pct(v_imp, 25.00, true);

  -- Auditoría registrada
  select count(*) into v_audit_cnt from public.catalog_markup_audit_log;
  if v_audit_cnt < 3 then
    raise exception 'Fallo auditoría: esperados >=3 registros, hallados %', v_audit_cnt;
  end if;

  v_settings := public.admin_get_catalog_markup_settings();
  if (v_settings ->> 'global_default_pct')::numeric <> 12.50 then
    raise exception 'Fallo #1c: admin_get_catalog_markup_settings devolvió global incorrecto';
  end if;

  -- 3) Proveedor NO puede modificar el porcentaje por RPC ni por UPDATE directo en profiles.
  -- Reiniciar flag de privilegio del bloque admin previo en la misma transacción.
  perform set_config('b2b.profile_privilege_ok', '0', true);
  perform set_config('request.jwt.claim.sub', v_imp::text, true);

  begin
    perform public.admin_set_global_catalog_markup_pct(0);
    raise exception 'Fallo #3a: proveedor pudo llamar admin_set_global_catalog_markup_pct';
  exception when others then
    if sqlerrm like 'Fallo #3a%' then raise; end if;
  end;

  begin
    perform public.admin_set_supplier_catalog_markup_pct(v_imp, 0, true);
    raise exception 'Fallo #3b: proveedor pudo llamar admin_set_supplier_catalog_markup_pct';
  exception when others then
    if sqlerrm like 'Fallo #3b%' then raise; end if;
  end;

  begin
    perform public.importador_set_platform_catalog_commercial(0, null);
    raise exception 'Fallo #3c: proveedor pudo escribir markup vía importador_set_platform_catalog_commercial';
  exception when others then
    if sqlerrm like 'Fallo #3c%' then raise; end if;
  end;

  begin
    update public.profiles
    set platform_catalog_markup_pct = 0
    where id = v_imp;
    raise exception 'Fallo #3d: proveedor pudo hacer UPDATE directo a platform_catalog_markup_pct';
  exception when others then
    if sqlerrm like 'Fallo #3d%' then raise; end if;
  end;

  -- 4 & 5) Carga masiva: columna habilitada/deshabilitada, valores manipulados e inválidos.
  v_bulk := public.importador_bulk_upsert_products(
    jsonb_build_array(
      jsonb_build_object(
        'row_index', 2,
        'sku', 'SKU-MARKUP-TEST-OK',
        'name', 'Producto Base 40',
        'price_usd', 40.00,
        'stock', 10,
        'publish_markup_pct', '0',
        'custom_fields', jsonb_build_object('publish_markup_pct', '0', 'nota', 'ok')
      ),
      jsonb_build_object(
        'row_index', 3,
        'sku', 'SKU-MARKUP-TEST-BAD',
        'name', 'Producto Markup Invalido',
        'price_usd', 25.00,
        'stock', 10,
        'publish_markup_pct', '999'
      ),
      jsonb_build_object(
        'row_index', 4,
        'sku', 'SKU-MARKUP-TEST-EMPTY',
        'name', 'Producto Sin Columna Markup',
        'price_usd', 30.00,
        'stock', 10
      )
    ),
    jsonb_build_object('upsert_mode', 'update_all')
  );

  if (v_bulk ->> 'inserted')::int <> 2
     or (v_bulk ->> 'ignored_markup_rows')::int <> 1
     or jsonb_array_length(v_bulk -> 'errors') <> 1
     or (v_bulk -> 'errors' -> 0 ->> 'code') <> 'INVALID_PUBLISH_MARKUP_PCT' then
    raise exception 'Fallo #4/#5: resultado inesperado en carga masiva: %', v_bulk;
  end if;

  -- Verificar que el porcentaje efectivo del proveedor sigue siendo 25.00 (no bajó a 0)
  select platform_catalog_markup_pct into v_eff from public.profiles where id = v_imp;
  if v_eff <> 25.00 then
    raise exception 'Fallo #5b: carga masiva alteró porcentaje efectivo del proveedor (%)', v_eff;
  end if;

  -- Verificar que el precio base en products es exactamente 40.00 y custom_fields fue saneado
  select price_usd, custom_fields
    into v_base_price, v_custom
  from public.products
  where owner_id = v_imp and sku = 'SKU-MARKUP-TEST-OK';

  if v_base_price <> 40.00 or (v_custom ? 'publish_markup_pct') then
    raise exception 'Fallo #6b: precio base o custom_fields alterado (price=%, cf=%)', v_base_price, v_custom;
  end if;

  -- 7) Verificar que los snapshots de pedidos históricos NO cambiaron
  select total_ref, total_bs
    into v_snap_ref, v_snap_bs
  from public.transaction_requests
  where id = v_tr_hist;

  if v_snap_ref <> 100.00 or v_snap_bs <> 5000.00 then
    raise exception 'Fallo #7: cambio de porcentaje alteró snapshot histórico (ref=%, bs=%)', v_snap_ref, v_snap_bs;
  end if;

  raise notice 'ALL ADMIN CATALOG PUBLICATION MARKUP SQL CHECKS PASSED';
end $$;

rollback;
