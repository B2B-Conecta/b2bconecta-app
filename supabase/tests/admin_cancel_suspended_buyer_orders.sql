-- Run after the migration in a seeded sandbox. All changes are rolled back.
begin;

do $qa$
declare
  v_buyer constant uuid := 'c2000001-0000-4000-8000-000000000001';
  v_disc constant uuid := 'd1000004-0000-4000-8000-000000000002';
  v_led constant uuid := 'd100000b-0000-4000-8000-000000000004';
  v_group uuid := gen_random_uuid();
  v_line_a uuid := gen_random_uuid();
  v_line_b uuid := gen_random_uuid();
  v_line_c uuid := gen_random_uuid();
  v_other uuid := gen_random_uuid();
  v_admin uuid;
  v_first_supplier uuid;
  v_second_supplier uuid;
  v_disc_stock integer;
  v_led_stock integer;
  v_disc_units integer;
  v_led_units integer;
  v_failed boolean;
  v_count integer;
  v_all_group uuid := gen_random_uuid();
  v_all_first uuid := gen_random_uuid();
  v_all_second uuid := gen_random_uuid();
begin
  select id into strict v_admin from public.profiles
  where role = 'administrador' and deactivated_at is null
    and account_access_status is distinct from 'rejected'
  order by id limit 1;
  select owner_id, stock, greatest(coalesce(min_order_qty, 1), 1)
    into strict v_first_supplier, v_disc_stock, v_disc_units
  from public.products where id = v_disc;
  select owner_id, stock, greatest(coalesce(min_order_qty, 1), 1)
    into strict v_second_supplier, v_led_stock, v_led_units
  from public.products where id = v_led;
  if v_first_supplier is not distinct from v_second_supplier then
    raise exception 'QA requiere dos proveedores distintos';
  end if;

  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id, cantidad, precio_total_usd
  ) values
    (v_line_a, v_group, v_buyer, v_first_supplier, v_disc, v_disc_units, 10 * v_disc_units),
    (v_line_b, v_group, v_buyer, v_first_supplier, v_disc, v_disc_units + 1, 10 * (v_disc_units + 1)),
    (v_line_c, v_group, v_buyer, v_second_supplier, v_led, v_led_units, 10 * v_led_units),
    (v_other, gen_random_uuid(), v_buyer, v_second_supplier, v_led, v_led_units, 10 * v_led_units);

  perform set_config('request.jwt.claim.sub', v_buyer::text, true);
  v_failed := false;
  begin
    perform public.admin_anula_pendientes_cuenta_suspendida(array[v_line_a], 'QA rol');
  exception when insufficient_privilege then v_failed := true;
  end;
  if not v_failed then raise exception 'QA permitió cancelar a un minorista'; end if;

  perform set_config('request.jwt.claim.sub', v_admin::text, true);
  update public.profiles set account_access_status = 'active', deactivated_at = null
  where id = v_buyer;
  v_failed := false;
  begin
    perform public.admin_anula_pendientes_cuenta_suspendida(array[v_line_a], 'QA activa');
  exception when raise_exception then
    if sqlerrm not like '%suspendida%' then raise; end if;
    v_failed := true;
  end;
  if not v_failed then raise exception 'QA permitió cancelar un pedido de una cuenta activa'; end if;
  update public.profiles set account_access_status = 'rejected' where id = v_buyer;

  v_failed := false;
  begin
    perform public.admin_anula_pendientes_cuenta_suspendida(array[v_line_a, v_other], 'QA pedidos distintos');
  exception when raise_exception then
    if sqlerrm not like '%mismo pedido%' then raise; end if;
    v_failed := true;
  end;
  if not v_failed then raise exception 'QA permitió mezclar pedidos'; end if;

  -- One supplier can record the payment on a sibling line instead of the selected line.
  update public.transaction_requests set pago_estado_revision = 'aprobado' where id = v_line_b;
  v_failed := false;
  begin
    perform public.admin_anula_pendientes_cuenta_suspendida(array[v_line_a, v_line_c], 'QA pago registrado');
  exception when raise_exception then
    if sqlerrm not like '%pago registrado%' then raise; end if;
    v_failed := true;
  end;
  if not v_failed
    or (select status from public.transaction_requests where id = v_line_c) <> 'pendiente'
    or (select stock from public.products where id = v_led) <> v_led_stock - 2 * v_led_units then
    raise exception 'QA modificó una selección que incluía un proveedor pagado';
  end if;

  v_count := public.admin_anula_pendientes_cuenta_suspendida(
    array[v_line_c], 'QA solo proveedor sin pago');
  if v_count <> 1
    or (select stock from public.products where id = v_led) <> v_led_stock - v_led_units
    or (select stock from public.products where id = v_disc) <> v_disc_stock - (2 * v_disc_units + 1)
    or (select status from public.transaction_requests where id = v_line_b) <> 'pendiente' then
    raise exception 'QA falló la anulación independiente por proveedor';
  end if;

  update public.transaction_requests set pago_estado_revision = 'pendiente' where id = v_line_b;
  v_count := public.admin_anula_pendientes_cuenta_suspendida(
    array[v_line_a, v_line_b], 'QA resto del pedido');
  if v_count <> 2
    or (select stock from public.products where id = v_disc) <> v_disc_stock
    or (select account_access_status from public.profiles where id = v_buyer) <> 'rejected'
    or (select count(*) from public.transaction_requests
        where id in (v_line_a, v_line_b, v_line_c)
          and status = 'rechazado' and anulado_por_motolink and checkout_group_id is null
          and original_checkout_group_id = v_group and checkout_stock_debited_qty = 0
          and motolink_anulacion_motivo like 'QA %') <> 3
    or (select count(*) from public.transaction_request_messages
        where transaction_request_id in (v_line_a, v_line_b, v_line_c)
          and author_id = v_admin and body like '%Motivo: QA %') <> 3 then
    raise exception 'QA falló la restitución, conservación del grupo o auditoría';
  end if;

  v_failed := false;
  begin
    perform public.admin_anula_pendientes_cuenta_suspendida(array[v_line_c], 'QA reintento');
  exception when raise_exception then
    if sqlerrm not like '%seguir pendientes%' then raise; end if;
    v_failed := true;
  end;
  if not v_failed or (select stock from public.products where id = v_led) <> v_led_stock - v_led_units then
    raise exception 'QA el reintento devolvió inventario dos veces';
  end if;
  insert into public.transaction_requests (
    id, checkout_group_id, aliado_id, importador_id, product_id, cantidad, precio_total_usd
  ) values
    (v_all_first, v_all_group, v_buyer, v_first_supplier, v_disc, v_disc_units, 10 * v_disc_units),
    (v_all_second, v_all_group, v_buyer, v_second_supplier, v_led, v_led_units, 10 * v_led_units);
  v_count := public.admin_anula_pendientes_cuenta_suspendida(
    array[v_all_first, v_all_second], 'QA todos los proveedores');
  if v_count <> 2
    or (select stock from public.products where id = v_disc) <> v_disc_stock
    or (select stock from public.products where id = v_led) <> v_led_stock - v_led_units
    or (select status from public.transaction_requests where id = v_other) <> 'pendiente'
    or (select count(*) from public.notifications
        where related_id::text in (v_all_first::text, v_all_second::text)
          and type = 'envio') <> 2 then
    raise exception 'QA falló la anulación simultánea de varios proveedores';
  end if;
end;
$qa$;

rollback;
