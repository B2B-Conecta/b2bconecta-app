-- Pruebas de regresión SQL — Pasada 1 (integridad multiproveedor).
-- Se ejecutan en transacción y hacen ROLLBACK al final (sin alterar datos locales).
-- Cubre los 4 hallazgos confirmados:
--   1) Confirmación de retiro PICKUP en `tr_guard_tr_status_actor` (+ rechazo en DELIVERY/pedido_listo).
--   2) Anulación desde Admin (`admin_anula_pedido_por_motolink`) con 2 proveedores:
--      aislamiento por proveedor por defecto ('provider'), restitución de stock del proveedor
--      anulado sin tocar el otro, líneas `pendiente` elegibles, bloqueo de cuenta activa
--      solo-pendiente y alcance explícito 'checkout'.
--   3) Recálculo de tasa BCV (`admin_recalc_pedido_tasa_bcv`) con 2 proveedores:
--      solo líneas activas en BOLIVARES pendientes de cobro del proveedor elegido;
--      excluye DIVISAS, pagadas y retiradas; no bloquea ni modifica al segundo proveedor.
--   4) Anclas de notificaciones (`mc_tr_notif_anchor_id`, `mc_tr_group_anchor_line_id`,
--      `mc_tr_is_notification_anchor_row`): prioriza líneas activas tras retiro,
--      conserva fallback en grupo cerrado y evita duplicados.

begin;

do $qa$
declare
  v_admin uuid;
  v_buyer uuid;
  v_imp_a uuid;
  v_imp_b uuid;
  v_prod_a uuid;
  v_prod_b uuid;
  v_qty_a int;
  v_qty_b int;
  v_stock_a_before_cancel int;
  v_stock_b_before_cancel int;

  -- Caso 1: PICKUP
  v_pickup_group uuid := gen_random_uuid();
  v_pickup_ok uuid := gen_random_uuid();
  v_delivery_blocked uuid := gen_random_uuid();
  v_failed boolean;

  -- Caso 2: Admin cancel multiproveedor
  v_cancel_group uuid := gen_random_uuid();
  v_ca_prog uuid := gen_random_uuid();
  v_ca_pend uuid := gen_random_uuid();
  v_cb_prog uuid := gen_random_uuid();
  v_cancel_checkout_group uuid := gen_random_uuid();
  v_cc_a uuid := gen_random_uuid();
  v_cc_b uuid := gen_random_uuid();
  v_pending_only_group uuid := gen_random_uuid();
  v_po_a uuid := gen_random_uuid();

  -- Caso 3: Recálculo BCV multiproveedor
  v_bcv_group uuid := gen_random_uuid();
  v_bcv_a_bs_unpaid uuid := gen_random_uuid();
  v_bcv_a_bs_paid uuid := gen_random_uuid();
  v_bcv_a_divisas uuid := gen_random_uuid();
  v_bcv_a_retired uuid := gen_random_uuid();
  v_bcv_b_bs_unpaid uuid := gen_random_uuid();
  v_bcv_res_a jsonb;
  v_bcv_res_b jsonb;
  v_live_tasa numeric;

  -- Caso 4: Anclas de notificaciones
  v_notif_group uuid := gen_random_uuid();
  v_n1 uuid := gen_random_uuid();
  v_n2 uuid := gen_random_uuid();
  v_notif_count_before int;
  v_notif_count_after int;
  v_notif_dedup_count int;
  v_row_n1 public.transaction_requests%rowtype;
  v_row_n2 public.transaction_requests%rowtype;
begin
  -- Descubrir cuentas y productos reales del seed local (2 proveedores distintos).
  select p.id
    into strict v_admin
  from public.profiles p
  where p.role = 'administrador'
    and p.deactivated_at is null
    and p.account_access_status is distinct from 'rejected'
  order by p.id
  limit 1;

  select p.id
    into strict v_buyer
  from public.profiles p
  where p.role = 'aliado'
    and p.deactivated_at is null
    and p.account_access_status is distinct from 'rejected'
  order by p.id
  limit 1;

  select pr.owner_id, pr.id, greatest(coalesce(pr.min_order_qty, 1), 1)
    into strict v_imp_a, v_prod_a, v_qty_a
  from public.products pr
  join public.profiles o on o.id = pr.owner_id and o.role = 'importador' and o.deactivated_at is null
  where pr.stock >= greatest(coalesce(pr.min_order_qty, 1), 1) * 15
  order by pr.owner_id, pr.id
  limit 1;

  select pr.owner_id, pr.id, greatest(coalesce(pr.min_order_qty, 1), 1)
    into strict v_imp_b, v_prod_b, v_qty_b
  from public.products pr
  join public.profiles o on o.id = pr.owner_id and o.role = 'importador' and o.deactivated_at is null
  where pr.owner_id <> v_imp_a
    and pr.stock >= greatest(coalesce(pr.min_order_qty, 1), 1) * 15
  order by pr.owner_id, pr.id
  limit 1;

  -- Asegurar tasa BCV vigente conocida para las pruebas de recálculo.
  insert into public.app_global_config (key, value_numeric)
  values ('tasa_bcv', 60.0000)
  on conflict (key) do update set value_numeric = 60.0000;
  v_live_tasa := 60.0000;

  -- =========================================================================
  -- 1) Confirmación de retiro PICKUP en `tr_guard_tr_status_actor`
  -- =========================================================================
  perform set_config('request.jwt.claim.sub', v_admin::text, true);

  -- Configurar el contexto real de entrega v2 para que el almacén A quede en PICKUP
  -- y el almacén B en DELIVERY.
  perform set_config(
    'b2b.checkout_delivery_v2',
    jsonb_build_object(
      'user_id', v_buyer::text,
      'suppliers', jsonb_build_object(
        v_imp_a::text, jsonb_build_object(
          'mode', 'PICKUP',
          'location_id', null,
          'snapshot', jsonb_build_object('mode', 'PICKUP', 'label', 'Sede QA')
        ),
        v_imp_b::text, jsonb_build_object(
          'mode', 'DELIVERY',
          'snapshot', jsonb_build_object('mode', 'DELIVERY')
        )
      )
    )::text,
    true
  );

  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id,
    cantidad, precio_total_usd, status
  ) values
    (v_pickup_ok, v_pickup_group, v_buyer, v_imp_a, v_prod_a,
     v_qty_a, 25.00, 'pendiente'),
    (v_delivery_blocked, v_pickup_group, v_buyer, v_imp_b, v_prod_b,
     v_qty_b, 30.00, 'pendiente');

  perform set_config('b2b.checkout_delivery_v2', '', true);

  if (select customer_delivery_mode from public.transaction_requests where id = v_pickup_ok) <> 'PICKUP'
     or (select customer_delivery_mode from public.transaction_requests where id = v_delivery_blocked) <> 'DELIVERY' then
    raise exception 'Setup #1: no se configuraron PICKUP/DELIVERY correctamente';
  end if;

  update public.transaction_requests
  set status = 'pedido_listo'
  where id in (v_pickup_ok, v_delivery_blocked);

  -- Como minorista: confirmar retiro PICKUP en `pedido_listo` DEBE prosperar.
  perform set_config('request.jwt.claim.sub', v_buyer::text, true);
  perform public.aliado_marca_pedido_entregado(v_pickup_ok);

  if (select status from public.transaction_requests where id = v_pickup_ok) <> 'entregado'
     or (select at_entregado from public.transaction_requests where id = v_pickup_ok) is null then
    raise exception 'FAIL #1a: aliado no pudo confirmar retiro PICKUP en pedido_listo';
  end if;

  -- Como minorista: intentar confirmar DELIVERY en `pedido_listo` DEBE seguir bloqueado.
  v_failed := false;
  begin
    update public.transaction_requests
    set status = 'entregado'
    where id = v_delivery_blocked;
  exception when raise_exception then
    v_failed := true;
  end;
  if not v_failed then
    raise exception 'FAIL #1b: tr_guard_tr_status_actor permitió al aliado entregar DELIVERY desde pedido_listo';
  end if;

  -- El almacén B del mismo checkout permaneció intacto.
  if (select status from public.transaction_requests where id = v_delivery_blocked) <> 'pedido_listo' then
    raise exception 'FAIL #1c: el retiro PICKUP del almacén A alteró el almacén B';
  end if;

  -- =========================================================================
  -- 2) Anulación desde Admin multiproveedor ('provider' vs 'checkout')
  -- =========================================================================
  perform set_config('request.jwt.claim.sub', v_admin::text, true);

  -- 2a) Dos proveedores en el mismo checkout; Proveedor A tiene 1 en_preparacion + 1 pendiente;
  --     Proveedor B tiene 1 en_preparacion.
  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id,
    cantidad, precio_total_usd, status
  ) values
    (v_ca_prog, v_cancel_group, v_buyer, v_imp_a, v_prod_a, v_qty_a, 40.00, 'pendiente'),
    (v_ca_pend, v_cancel_group, v_buyer, v_imp_a, v_prod_a, v_qty_a, 20.00, 'pendiente'),
    (v_cb_prog, v_cancel_group, v_buyer, v_imp_b, v_prod_b, v_qty_b, 50.00, 'pendiente');

  update public.transaction_requests
  set status = 'en_preparacion'
  where id in (v_ca_prog, v_cb_prog);

  select stock into v_stock_a_before_cancel from public.products where id = v_prod_a;
  select stock into v_stock_b_before_cancel from public.products where id = v_prod_b;

  -- Llamada con alcance por defecto ('provider') sobre Proveedor A:
  perform public.admin_anula_pedido_por_motolink(v_ca_prog, 'QA anulación solo almacén A');

  -- Proveedor A (en_preparacion + su hermana pendiente) debe quedar rechazado y anulado_por_motolink.
  if (select count(*) from public.transaction_requests
      where id in (v_ca_prog, v_ca_pend)
        and status = 'rechazado'
        and anulado_por_motolink = true
        and checkout_group_id is null
        and original_checkout_group_id = v_cancel_group) <> 2 then
    raise exception 'FAIL #2a: no se anularon todas las partidas elegibles (en curso + pendiente hermana) del almacén A';
  end if;

  -- Stock del producto A restituido (+ 2 * v_qty_a); stock del producto B intacto:
  if (select stock from public.products where id = v_prod_a) <> v_stock_a_before_cancel + (2 * v_qty_a)
     or (select stock from public.products where id = v_prod_b) <> v_stock_b_before_cancel then
    raise exception 'FAIL #2a2: restitución de stock incorrecta (A=% esperado %, B=% esperado %)',
      (select stock from public.products where id = v_prod_a),
      v_stock_a_before_cancel + (2 * v_qty_a),
      (select stock from public.products where id = v_prod_b),
      v_stock_b_before_cancel;
  end if;

  -- Proveedor B DEBE permanecer completamente intacto.
  if (select status from public.transaction_requests where id = v_cb_prog) <> 'en_preparacion'
     or (select anulado_por_motolink from public.transaction_requests where id = v_cb_prog) is true
     or (select checkout_group_id from public.transaction_requests where id = v_cb_prog) <> v_cancel_group then
    raise exception 'FAIL #2b: anulación del almacén A afectó al almacén B';
  end if;

  -- Auditoría: solo en almacén A (2 audiencias: admin_aliado + admin_importador), cero en almacén B.
  if (select count(*) from public.transaction_request_messages
      where transaction_request_id in (v_ca_prog, v_ca_pend)
        and body like '%QA anulación solo almacén A%') <> 2 then
    raise exception 'FAIL #2c: faltan mensajes de auditoría del almacén A';
  end if;
  if (select count(*) from public.transaction_request_messages
      where transaction_request_id = v_cb_prog) <> 0 then
    raise exception 'FAIL #2d: se insertó auditoría de anulación en el almacén B no afectado';
  end if;

  -- 2b) Alcance explícito 'checkout': anula ambos proveedores del pedido.
  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id,
    cantidad, precio_total_usd, status
  ) values
    (v_cc_a, v_cancel_checkout_group, v_buyer, v_imp_a, v_prod_a, v_qty_a, 45.00, 'pendiente'),
    (v_cc_b, v_cancel_checkout_group, v_buyer, v_imp_b, v_prod_b, v_qty_b, 55.00, 'pendiente');

  update public.transaction_requests set status = 'en_preparacion' where id = v_cc_a;
  update public.transaction_requests set status = 'pedido_listo' where id = v_cc_b;

  perform public.admin_anula_pedido_por_motolink(v_cc_a, 'QA anulación pedido completo', 'checkout');

  if (select count(*) from public.transaction_requests
      where id in (v_cc_a, v_cc_b)
        and status = 'rechazado'
        and anulado_por_motolink = true) <> 2 then
    raise exception 'FAIL #2e: p_scope=checkout no anuló ambos almacenes elegibles';
  end if;

  -- 2c) Cuenta activa con solo partidas `pendiente` sigue bloqueada.
  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id,
    cantidad, precio_total_usd, status
  ) values
    (v_po_a, v_pending_only_group, v_buyer, v_imp_a, v_prod_a, v_qty_a, 15.00, 'pendiente');

  v_failed := false;
  begin
    perform public.admin_anula_pedido_por_motolink(v_po_a, 'QA bloqueo pendiente cuenta activa', 'provider');
  exception when raise_exception then
    v_failed := true;
  end;
  if not v_failed then
    raise exception 'FAIL #2f: permitió anular pedido solo-pendiente de cuenta activa';
  end if;

  -- 2d) Cuenta suspendida con partida `pendiente` sin facturación/pago SÍ es elegible.
  perform set_config('b2b.profile_privilege_ok', '1', true);
  update public.profiles set account_access_status = 'rejected' where id = v_buyer;
  perform set_config('b2b.profile_privilege_ok', '', true);
  perform public.admin_anula_pedido_por_motolink(v_po_a, 'QA pendiente cuenta suspendida', 'provider');
  if (select status from public.transaction_requests where id = v_po_a) <> 'rechazado' then
    raise exception 'FAIL #2g: no anuló partida pendiente elegible de cuenta suspendida';
  end if;
  perform set_config('b2b.profile_privilege_ok', '1', true);
  update public.profiles set account_access_status = 'active' where id = v_buyer;
  perform set_config('b2b.profile_privilege_ok', '', true);

  -- =========================================================================
  -- 3) Recálculo de tasa BCV multiproveedor (aislamiento + filtros exactos)
  -- =========================================================================
  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id,
    cantidad, precio_total_usd, total_ref, status,
    metodo_pago_moneda, tasa_bcv_aplicada, total_bs,
    pago_estado_revision, pago_aprobado_at
  ) values
    -- Almacén A: 1 activa BS impaga (ELEGIBLE)
    (v_bcv_a_bs_unpaid, v_bcv_group, v_buyer, v_imp_a, v_prod_a,
     v_qty_a, 100.00, 100.00, 'pendiente',
     'BOLIVARES', 40.0000, 4000.00, 'pendiente', null),
    -- Almacén A: 1 activa BS ya cobrada (EXCLUIDA)
    (v_bcv_a_bs_paid, v_bcv_group, v_buyer, v_imp_a, v_prod_a,
     v_qty_a, 50.00, 50.00, 'pendiente',
     'BOLIVARES', 40.0000, 2000.00, 'aprobado', now()),
    -- Almacén A: 1 activa DIVISAS (EXCLUIDA)
    (v_bcv_a_divisas, v_bcv_group, v_buyer, v_imp_a, v_prod_a,
     v_qty_a, 80.00, 80.00, 'pendiente',
     'DIVISAS', 40.0000, null, 'pendiente', null),
    -- Almacén A: 1 retirada por ajuste/rechazada en BS (EXCLUIDA)
    (v_bcv_a_retired, v_bcv_group, v_buyer, v_imp_a, v_prod_a,
     v_qty_a, 30.00, 30.00, 'pendiente',
     'BOLIVARES', 40.0000, 1200.00, 'pendiente', null),
    -- Almacén B: 1 activa BS impaga (OTRO PROVEEDOR — debe quedar intacta y elegible luego)
    (v_bcv_b_bs_unpaid, v_bcv_group, v_buyer, v_imp_b, v_prod_b,
     v_qty_b, 200.00, 200.00, 'pendiente',
     'BOLIVARES', 40.0000, 8000.00, 'pendiente', null);

  update public.transaction_requests
  set status = 'aprobado_admin'
  where id in (v_bcv_a_bs_unpaid, v_bcv_a_bs_paid, v_bcv_a_divisas, v_bcv_b_bs_unpaid);
  update public.transaction_requests
  set status = 'rechazado'
  where id = v_bcv_a_retired;

  v_bcv_res_a := public.admin_recalc_pedido_tasa_bcv(v_bcv_a_bs_unpaid);

  if (v_bcv_res_a ->> 'updated_rows')::int <> 1
     or (v_bcv_res_a ->> 'new_total_bs')::numeric <> 6000.00 then
    raise exception 'FAIL #3a: recálculo almacén A inesperado: %', v_bcv_res_a;
  end if;

  -- Línea elegible de A actualizada a 60.0000 / 6000.00 Bs:
  if (select total_bs from public.transaction_requests where id = v_bcv_a_bs_unpaid) <> 6000.00
     or (select tasa_bcv_aplicada from public.transaction_requests where id = v_bcv_a_bs_unpaid) <> v_live_tasa then
    raise exception 'FAIL #3b: línea BS impaga del almacén A no se actualizó correctamente';
  end if;

  -- Líneas excluidas de A (pagada, divisas, retirada) permanecen intactas:
  if (select total_bs from public.transaction_requests where id = v_bcv_a_bs_paid) <> 2000.00
     or (select tasa_bcv_recalc_at from public.transaction_requests where id = v_bcv_a_bs_paid) is not null then
    raise exception 'FAIL #3c: se modificó una línea ya pagada del almacén A';
  end if;
  if (select tasa_bcv_aplicada from public.transaction_requests where id = v_bcv_a_divisas) <> 40.0000
     or (select total_bs from public.transaction_requests where id = v_bcv_a_divisas) is not null then
    raise exception 'FAIL #3d: se modificó una línea en DIVISAS del almacén A';
  end if;
  if (select total_bs from public.transaction_requests where id = v_bcv_a_retired) <> 1200.00
     or (select tasa_bcv_recalc_at from public.transaction_requests where id = v_bcv_a_retired) is not null then
    raise exception 'FAIL #3e: se modificó una línea retirada/rechazada del almacén A';
  end if;

  -- Almacén B sigue intacto tras recalcular A:
  if (select total_bs from public.transaction_requests where id = v_bcv_b_bs_unpaid) <> 8000.00
     or (select tasa_bcv_aplicada from public.transaction_requests where id = v_bcv_b_bs_unpaid) <> 40.0000
     or (select tasa_bcv_recalc_at from public.transaction_requests where id = v_bcv_b_bs_unpaid) is not null then
    raise exception 'FAIL #3f: el recálculo del almacén A alteró al almacén B';
  end if;

  -- Reintentar recálculo en Almacén A DEBE bloquearse (una sola vez por proveedor):
  v_failed := false;
  begin
    perform public.admin_recalc_pedido_tasa_bcv(v_bcv_a_bs_unpaid);
  exception when raise_exception then
    v_failed := true;
  end;
  if not v_failed then
    raise exception 'FAIL #3g: permitió un segundo recálculo BCV en el mismo almacén A';
  end if;

  -- Ejecutar recálculo en Almacén B DEBE prosperar de forma independiente:
  v_bcv_res_b := public.admin_recalc_pedido_tasa_bcv(v_bcv_b_bs_unpaid);
  if (v_bcv_res_b ->> 'updated_rows')::int <> 1
     or (select total_bs from public.transaction_requests where id = v_bcv_b_bs_unpaid) <> 12000.00 then
    raise exception 'FAIL #3h: el recálculo del almacén A bloqueó al almacén B: %', v_bcv_res_b;
  end if;

  -- =========================================================================
  -- 4) Anclas de notificaciones: priorizar activas + fallback + sin duplicados
  -- =========================================================================
  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id,
    cantidad, precio_total_usd, status, created_at
  ) values
    (v_n1, v_notif_group, v_buyer, v_imp_a, v_prod_a,
     v_qty_a, 10.00, 'pendiente', now() - interval '2 minutes'),
    (v_n2, v_notif_group, v_buyer, v_imp_a, v_prod_a,
     v_qty_a, 20.00, 'pendiente', now() - interval '1 minute');

  update public.transaction_requests
  set status = 'aprobado_admin'
  where id in (v_n1, v_n2);

  -- Retirar la primera línea (v_n1 → rechazado) dejando v_n2 activa.
  update public.transaction_requests
  set status = 'rechazado'
  where id = v_n1;

  select * into v_row_n1 from public.transaction_requests where id = v_n1;
  select * into v_row_n2 from public.transaction_requests where id = v_n2;

  -- Ancla del grupo DEBE apuntar a v_n2 (activa), no a v_n1 (rechazada).
  if public.mc_tr_group_anchor_line_id(v_row_n2) <> v_n2
     or public.mc_tr_group_anchor_line_id(v_row_n1) <> v_n2 then
    raise exception 'FAIL #4a: mc_tr_group_anchor_line_id no priorizó la línea activa v_n2';
  end if;
  if not public.mc_tr_is_notification_anchor_row(v_row_n2, 'aliado_importador')
     or public.mc_tr_is_notification_anchor_row(v_row_n1, 'aliado_importador') then
    raise exception 'FAIL #4b: mc_tr_is_notification_anchor_row no eligió a la línea activa v_n2';
  end if;

  -- Al avanzar v_n2 a `en_preparacion`, DEBE emitirse notificación al minorista.
  select count(*) into v_notif_count_before
  from public.notifications
  where user_id = v_buyer
    and type = 'pedido'
    and title = 'Pedido en preparación'
    and related_id = v_n2::text;

  update public.transaction_requests
  set status = 'en_preparacion'
  where id = v_n2;

  select count(*) into v_notif_count_after
  from public.notifications
  where user_id = v_buyer
    and type = 'pedido'
    and title = 'Pedido en preparación'
    and related_id = v_n2::text;

  if v_notif_count_after <> v_notif_count_before + 1 then
    raise exception 'FAIL #4c: no se emitió la notificación al avanzar v_n2 tras retirar v_n1 (antes=%, después=%)',
      v_notif_count_before, v_notif_count_after;
  end if;

  -- Cerrar todo el grupo (v_n2 también a rechazado): debe conservar fallback histórico determinístico
  -- (exactamente 1 fila ancla: la más antigua v_n1) y no duplicar notificaciones.
  update public.transaction_requests
  set status = 'rechazado'
  where id = v_n2;

  select * into v_row_n1 from public.transaction_requests where id = v_n1;
  select * into v_row_n2 from public.transaction_requests where id = v_n2;

  if public.mc_tr_notif_anchor_id(v_row_n1) <> v_notif_group
     or public.mc_tr_notif_anchor_id(v_row_n2) <> v_notif_group then
    raise exception 'FAIL #4d: mc_tr_notif_anchor_id perdió original_checkout_group_id en grupo cerrado';
  end if;

  if public.mc_tr_group_anchor_line_id(v_row_n2) <> v_n1
     or not public.mc_tr_is_notification_anchor_row(v_row_n1, 'aliado_importador')
     or public.mc_tr_is_notification_anchor_row(v_row_n2, 'aliado_importador') then
    raise exception 'FAIL #4e: fallback histórico determinístico roto en grupo completamente cerrado';
  end if;

  -- Verificar deduplicación: exactamente 1 notificación para `en_preparacion` sobre v_n2.
  select count(*) into v_notif_dedup_count
  from public.notifications
  where user_id = v_buyer
    and dedup_key = 'tr_status:en_preparacion:aliado:' || v_n2::text;
  if v_notif_dedup_count <> 1 then
    raise exception 'FAIL #4f: se esperaba exactamente 1 notificación deduplicada para v_n2 (encontradas=%)',
      v_notif_dedup_count;
  end if;

  raise notice 'PASS: todas las pruebas de regresión SQL de Pasada 1 pasaron correctamente.';
end;
$qa$;

rollback;
