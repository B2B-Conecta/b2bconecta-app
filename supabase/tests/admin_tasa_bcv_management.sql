-- Regresión SQL (transaccional, ROLLBACK al final):
-- Gestión de tasa BCV global en Admin, permisos, snapshots históricos e independencia del recálculo.

begin;

do $$
declare
  v_admin uuid;
  v_aliado uuid;
  v_imp uuid;
  v_prod uuid;
  v_cg uuid := gen_random_uuid();
  v_cg_div uuid := gen_random_uuid();
  v_tr_hist uuid := gen_random_uuid();
  v_tr_div uuid := gen_random_uuid();

  v_tasa numeric;
  v_src text;
  v_fecha text;
  v_snap_tasa numeric;
  v_snap_bs numeric;
  v_recalc jsonb;
  v_err text;
begin
  -- Actores existentes en la BD local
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
    raise exception 'Faltan actores/producto base en la BD local para ejecutar las pruebas.';
  end if;

  update public.products set stock = greatest(coalesce(stock, 0), 20) where id = v_prod;

  -- 1) Admin actualiza por sincronización oficial -> guarda tasa, fuente y fecha valor.
  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);

  perform public.admin_set_tasa_bcv(52.4500, 'sync_bcv', '2026-12-21');

  select value_numeric, update_source, value_text
    into v_tasa, v_src, v_fecha
  from public.app_global_config
  where key = 'tasa_bcv';

  if v_tasa <> 52.4500 or v_src <> 'sync_bcv' or v_fecha <> '2026-12-21' then
    raise exception 'Fallo #1: sync_bcv no persistió correctamente (tasa=%, src=%, fecha=%)', v_tasa, v_src, v_fecha;
  end if;

  -- 2) Admin actualiza manualmente -> limpia fecha valor anterior y registra source = manual.
  perform public.admin_set_tasa_bcv(55.1250, 'manual', '2026-12-21');

  select value_numeric, update_source, value_text
    into v_tasa, v_src, v_fecha
  from public.app_global_config
  where key = 'tasa_bcv';

  if v_tasa <> 55.1250 or v_src <> 'manual' or v_fecha is not null then
    raise exception 'Fallo #2: manual no limpió value_text o no guardó source (tasa=%, src=%, fecha=%)', v_tasa, v_src, v_fecha;
  end if;

  -- 3) Validaciones de valores inválidos (0, negativo, > máximo, NaN, fuente inválida).
  begin
    perform public.admin_set_tasa_bcv(0);
    raise exception 'Fallo #3a: aceptó tasa 0';
  exception when others then
    if sqlerrm like 'Fallo #3a%' then raise; end if;
  end;

  begin
    perform public.admin_set_tasa_bcv(-15.5);
    raise exception 'Fallo #3b: aceptó tasa negativa';
  exception when others then
    if sqlerrm like 'Fallo #3b%' then raise; end if;
  end;

  begin
    perform public.admin_set_tasa_bcv(10000001);
    raise exception 'Fallo #3c: aceptó tasa sobre el rango máximo';
  exception when others then
    if sqlerrm like 'Fallo #3c%' then raise; end if;
  end;

  begin
    perform public.admin_set_tasa_bcv('NaN'::numeric);
    raise exception 'Fallo #3d: aceptó NaN';
  exception when others then
    if sqlerrm like 'Fallo #3d%' then raise; end if;
  end;

  begin
    perform public.admin_set_tasa_bcv(60.0, 'origen_desconocido', null);
    raise exception 'Fallo #3e: aceptó fuente inválida';
  exception when others then
    if sqlerrm like 'Fallo #3e%' then raise; end if;
  end;

  -- 4) Usuario sin permisos (aliado e importador) es rechazado por la RPC.
  perform set_config('request.jwt.claim.sub', v_aliado::text, true);
  begin
    perform public.admin_set_tasa_bcv(70.0);
    raise exception 'Fallo #4a: aliado pudo escribir tasa_bcv';
  exception when others then
    if sqlerrm like 'Fallo #4a%' then raise; end if;
  end;

  perform set_config('request.jwt.claim.sub', v_imp::text, true);
  begin
    perform public.admin_set_tasa_bcv(70.0);
    raise exception 'Fallo #4b: importador pudo escribir tasa_bcv';
  exception when others then
    if sqlerrm like 'Fallo #4b%' then raise; end if;
  end;

  -- La tasa anterior (55.1250) permanece intacta tras los intentos rechazados.
  select value_numeric into v_tasa from public.app_global_config where key = 'tasa_bcv';
  if v_tasa <> 55.1250 then
    raise exception 'Fallo #4c: tasa alterada tras intentos no autorizados (%)', v_tasa;
  end if;

  -- 5) Cambio global NO altera snapshots de pedidos históricos, y el recálculo puntual sigue siendo independiente.
  perform set_config('request.jwt.claim.sub', v_admin::text, true);

  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id,
    cantidad, precio_total_usd, total_ref, metodo_pago_moneda,
    tasa_bcv_aplicada, total_bs, status, pago_estado_revision
  )
  values (
    v_tr_hist, v_cg, v_aliado, v_imp, v_prod,
    10, 20.00, 20.00, 'BOLIVARES',
    55.1250, round(20.00 * 55.1250, 2), 'pendiente', 'pendiente'
  );

  -- Admin cambia la tasa global a 60.0000
  perform public.admin_set_tasa_bcv(60.0000, 'manual', null);

  select tasa_bcv_aplicada, total_bs
    into v_snap_tasa, v_snap_bs
  from public.transaction_requests
  where id = v_tr_hist;

  if v_snap_tasa <> 55.1250 or v_snap_bs <> round(20.00 * 55.1250, 2) then
    raise exception 'Fallo #5a: cambio global alteró snapshot histórico (tasa=%, bs=%)', v_snap_tasa, v_snap_bs;
  end if;

  -- Recálculo puntual sigue funcionando de manera independiente y solo al invocarse explícitamente.
  v_recalc := public.admin_recalc_pedido_tasa_bcv(v_tr_hist);
  select tasa_bcv_aplicada, total_bs
    into v_snap_tasa, v_snap_bs
  from public.transaction_requests
  where id = v_tr_hist;

  if v_snap_tasa <> 60.0000 or v_snap_bs <> 1200.00 then
    raise exception 'Fallo #5b: recálculo puntual no aplicó tasa vigente (tasa=%, bs=%, res=%)', v_snap_tasa, v_snap_bs, v_recalc;
  end if;

  -- 6) Sin tasa BCV válida, checkout en BOLIVARES se bloquea y DIVISAS sigue permitido.
  delete from public.app_global_config where key = 'tasa_bcv';

  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id,
    cantidad, precio_total_usd, status
  )
  values (
    v_tr_div, v_cg_div, v_aliado, v_imp, v_prod,
    10, 10.00, 'pendiente'
  );

  perform set_config('request.jwt.claim.sub', v_aliado::text, true);

  begin
    perform public.aliado_freeze_checkout_moneda(v_cg_div, 'BOLIVARES');
    raise exception 'Fallo #6a: permitió congelar BOLIVARES sin tasa BCV';
  exception when others then
    v_err := sqlerrm;
    if v_err like 'Fallo #6a%' then raise; end if;
  end;

  perform public.aliado_freeze_checkout_moneda(v_cg_div, 'DIVISAS');

  raise notice 'ALL ADMIN TASA BCV SQL CHECKS PASSED';
end $$;

rollback;
