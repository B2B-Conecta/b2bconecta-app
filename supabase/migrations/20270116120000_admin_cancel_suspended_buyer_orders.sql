-- Allow a suspended retailer's unpaid, unprocessed orders to be closed by an
-- active administrator. All selected lines are validated and cancelled together.
create function public.admin_anula_pendientes_cuenta_suspendida(
  p_request_ids uuid[],
  p_motivo text
)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_admin uuid := auth.uid();
  v_motivo text := btrim(coalesce(p_motivo, ''));
  v_buyer uuid;
  v_group uuid;
  v_count integer;
begin
  if not exists (
    select 1 from public.profiles p
    where p.id = v_admin and p.role = 'administrador'
      and p.deactivated_at is null
      and p.account_access_status is distinct from 'rejected'
  ) then
    raise exception 'Solo un administrador activo puede anular estos pedidos.'
      using errcode = '42501';
  end if;

  if coalesce(cardinality(p_request_ids), 0) = 0
      or length(v_motivo) not between 3 and 4000 then
    raise exception 'Selecciona las partidas e indica un motivo de entre 3 y 4000 caracteres.';
  end if;

  select tr.aliado_id, coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id)
  into v_buyer, v_group
  from public.transaction_requests tr
  where tr.id = p_request_ids[1];

  -- Serializa la comprobación con una posible reactivación de la cuenta.
  perform 1 from public.profiles p
  where p.id = v_buyer and p.role = 'aliado'
    and p.account_access_status = 'rejected' and p.deactivated_at is null
  for share;
  if not found then
    raise exception 'La cuenta del minorista ya no está suspendida o el pedido no existe.';
  end if;

  -- Incluye todas las partidas del pedido para revisar facturas y pagos del proveedor,
  -- incluso si su comprobante está registrado solo en otra partida.
  perform 1 from public.transaction_requests tr
  where tr.aliado_id = v_buyer
    and coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id) = v_group
  order by tr.id
  for update;

  select count(*) into v_count
  from public.transaction_requests tr
  where tr.id = any(p_request_ids) and tr.aliado_id = v_buyer
    and coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id) = v_group
    and tr.status = 'pendiente';
  if v_count <> cardinality(p_request_ids) then
    raise exception 'Las partidas deben pertenecer al mismo pedido y seguir pendientes. Actualiza el listado.';
  end if;

  if exists (
    select 1
    from public.transaction_requests tr
    where tr.aliado_id = v_buyer
      and coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id) = v_group
      and tr.importador_id in (
        select selected.importador_id
        from public.transaction_requests selected
        where selected.id = any(p_request_ids)
      )
      and (
        nullif(btrim(tr.proveedor_factura_storage_path), '') is not null
        or tr.proveedor_factura_submitted_at is not null
        or nullif(btrim(tr.comprobante_pago_storage_path), '') is not null
        or tr.comprobante_pago_submitted_at is not null
        or tr.pago_aprobado_at is not null
        or btrim(tr.pago_estado_revision) in ('en_revision', 'aprobado')
        or nullif(btrim(tr.efectivo_respaldo_storage_path), '') is not null
        or tr.efectivo_respaldo_submitted_at is not null
        or nullif(btrim(tr.flete_factura_storage_path), '') is not null
        or tr.flete_factura_submitted_at is not null
        or nullif(btrim(tr.flete_comprobante_pago_storage_path), '') is not null
        or tr.flete_comprobante_submitted_at is not null
        or tr.flete_pago_aprobado_at is not null
        or btrim(tr.flete_pago_estado_revision) in ('en_revision', 'aprobado')
        or tr.credito_aplicado_monto > 0
      )
  ) then
    raise exception 'Uno de los proveedores seleccionados tiene una factura o un pago registrado. Actualiza el listado.';
  end if;

  -- El disparador de checkout restituye los débitos de inventario registrados.
  -- Adquirir primero los productos en orden estable evita cruces entre lotes.
  perform 1 from public.products p
  where p.id in (
    select tr.product_id from public.transaction_requests tr
    where tr.id = any(p_request_ids) and tr.checkout_stock_debited_qty > 0
  )
  order by p.id
  for no key update;

  update public.transaction_requests
  set status = 'rechazado',
      at_rechazado = now(),
      updated_at = now(),
      anulado_por_motolink = true,
      motolink_anulacion_motivo = v_motivo
  where id = any(p_request_ids);

  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, body
  )
  select tr.id, v_admin, 'administrador',
    format('Pedido anulado por MotoLink. Motivo: %s', v_motivo)
  from public.transaction_requests tr where tr.id = any(p_request_ids);

  insert into public.notifications (user_id, title, body, type, related_id)
  select distinct on (tr.importador_id)
    tr.importador_id, 'Pedido anulado por B2B Conecta',
    'B2B Conecta canceló las partidas pendientes de una cuenta suspendida. Revisa el motivo en el pedido.',
    'envio', tr.id
  from public.transaction_requests tr
  where tr.id = any(p_request_ids)
  order by tr.importador_id, tr.id;

  return v_count;
end;
$function$;

revoke all on function public.admin_anula_pendientes_cuenta_suspendida(uuid[], text)
  from public, anon, authenticated;
grant execute on function public.admin_anula_pendientes_cuenta_suspendida(uuid[], text)
  to authenticated;

notify pgrst, 'reload schema';
