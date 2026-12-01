alter table public.transaction_requests
  add column qty_adjustment_proposal_id uuid;

create index transaction_requests_qty_proposal_idx
  on public.transaction_requests (qty_adjustment_proposal_id)
  where qty_adjustment_proposal_id is not null;

-- RLS and the explicit participant filter preserve the caller's order scope.
create function public.count_order_badge(p_scope text)
returns integer
language sql stable security invoker
set search_path = public
as $$
  select count(distinct case when checkout_group_id is null
    then 'i:' || id::text else 'g:' || checkout_group_id::text end)::integer
  from public.transaction_requests
  where case p_scope
    when 'importador' then importador_id = auth.uid() and status = 'pendiente'
    when 'aliado' then aliado_id = auth.uid() and status = 'pendiente'
      and qty_adjustment_status = 'pendiente_aliado'
    when 'admin_active' then status in (
      'pendiente', 'en_preparacion', 'pedido_listo', 'en_transito', 'enviado'
    )
    when 'admin_pending' then status = 'pendiente'
    else false end;
$$;

create function public.importer_propose_order_quantities(
  p_request_id uuid, p_quantities jsonb, p_note text
)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_anchor public.transaction_requests%rowtype;
  v_line public.transaction_requests%rowtype;
  v_proposal uuid := gen_random_uuid();
  v_note text := nullif(btrim(p_note), '');
  v_qty integer;
  v_changed integer := 0;
  v_seen integer := 0;
  v_kept integer := 0;
begin
  select * into v_anchor from public.transaction_requests
  where id = p_request_id and importador_id = v_user;
  if not found or not exists (
    select 1 from public.profiles where id = v_user and role = 'importador'
  ) then
    raise exception 'Pedido no disponible.';
  end if;
  if jsonb_typeof(p_quantities) is distinct from 'object'
     or char_length(v_note) > 500 then
    raise exception 'Propuesta inválida.';
  end if;

  for v_line in
    select * from public.transaction_requests
    where importador_id = v_user and aliado_id = v_anchor.aliado_id
      and (id = p_request_id or checkout_group_id = v_anchor.checkout_group_id)
    order by id for update
  loop
    if v_line.status <> 'pendiente'
       or v_line.qty_adjustment_status = 'pendiente_aliado'
       or v_line.checkout_group_id is distinct from v_anchor.checkout_group_id then
      raise exception 'El pedido cambió o ya tiene una propuesta pendiente.';
    end if;
    if v_line.proveedor_factura_storage_path is not null
       or v_line.factura_url is not null
       or v_line.comprobante_pago_storage_path is not null
       or coalesce(v_line.credito_aplicado_monto, 0) > 0 then
      raise exception 'Este pedido tiene factura, comprobante o crédito aplicado. Coordine el ajuste antes de cambiar cantidades.';
    end if;
    v_qty := v_line.cantidad;
    if p_quantities ? v_line.id::text then
      v_seen := v_seen + 1;
      if jsonb_typeof(p_quantities -> v_line.id::text) <> 'number'
         or (p_quantities ->> v_line.id::text) !~ '^[0-9]+$' then
        raise exception 'Indique cantidades enteras.';
      end if;
      v_qty := (p_quantities ->> v_line.id::text)::integer;
    end if;
    if v_qty > v_line.cantidad then
      raise exception 'La cantidad propuesta supera la solicitada.';
    end if;
    if v_qty <> v_line.cantidad then
      v_changed := v_changed + 1;
    end if;
    if v_qty > 0 then
      v_kept := v_kept + 1;
    end if;
    update public.transaction_requests set
      qty_adjustment_proposal_id = v_proposal,
      qty_adjustment_status = 'pendiente_aliado',
      qty_adjustment_offered = v_qty,
      qty_adjustment_solicitada_snapshot = v_line.cantidad,
      qty_adjustment_note = v_note,
      updated_at = now()
    where id = v_line.id;
  end loop;
  if v_seen <> (select count(*) from jsonb_object_keys(p_quantities))
     or v_changed = 0 or v_kept = 0 then
    raise exception 'Ajuste al menos un producto y conserve al menos uno en el pedido.';
  end if;

  insert into public.notifications (user_id, title, body, type, related_id)
  values (v_anchor.aliado_id, 'Propuesta de ajuste del pedido',
    format('El proveedor ajustó %s producto(s). Revise la propuesta en Pedidos.', v_changed),
    'envio', p_request_id);
end;
$$;

create function public.aliado_respond_order_quantities(
  p_proposal_id uuid, p_accept boolean
)
returns void
language plpgsql security definer
set search_path = public
as $$
declare
  v_user uuid := auth.uid();
  v_line public.transaction_requests%rowtype;
  v_anchor public.transaction_requests%rowtype;
  v_ratio numeric;
begin
  if p_accept is null or not exists (
    select 1 from public.profiles where id = v_user and role = 'aliado'
  ) then
    raise exception 'Respuesta inválida.';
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
        qty_adjustment_proposal_id = null, qty_adjustment_status = null,
        qty_adjustment_offered = null, qty_adjustment_note = null,
        qty_adjustment_solicitada_snapshot = null, updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = 0 then
      update public.transaction_requests set
        qty_adjustment_proposal_id = null, qty_adjustment_status = 'aceptado',
        status = 'rechazado', at_rechazado = now(),
        cancelado_por_importador = true,
        importador_cancelacion_motivo = 'Producto sin disponibilidad en la propuesta aceptada.',
        original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id),
        checkout_group_id = null, updated_at = now()
      where id = v_line.id;
    else
      v_ratio := v_line.qty_adjustment_offered::numeric / v_line.cantidad;
      update public.transaction_requests set
        qty_adjustment_proposal_id = null, qty_adjustment_status = 'aceptado',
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

-- Ensure older clients cannot apply or cancel a single line of a pending batch.
create function public.guard_order_quantity_proposal()
returns trigger language plpgsql set search_path = public
as $$
begin
  if new.qty_adjustment_proposal_id is distinct from old.qty_adjustment_proposal_id
     and current_user in ('authenticated', 'anon') then
    raise exception 'Gestione la propuesta mediante los comandos del pedido.';
  end if;
  if old.qty_adjustment_proposal_id is not null
     and new.qty_adjustment_proposal_id is not distinct from old.qty_adjustment_proposal_id
     and (new.status is distinct from old.status or new.cantidad is distinct from old.cantidad
       or new.qty_adjustment_status is distinct from old.qty_adjustment_status
       or new.checkout_group_id is distinct from old.checkout_group_id
       or new.proveedor_factura_storage_path is distinct from old.proveedor_factura_storage_path
       or new.factura_url is distinct from old.factura_url
       or new.comprobante_pago_storage_path is distinct from old.comprobante_pago_storage_path
       or new.credito_aplicado_monto is distinct from old.credito_aplicado_monto) then
    raise exception 'Responda primero a la propuesta de ajuste del pedido.';
  end if;
  return new;
end;
$$;
create trigger guard_order_quantity_proposal
before update on public.transaction_requests for each row
execute function public.guard_order_quantity_proposal();

revoke all on function public.count_order_badge(text),
  public.importer_propose_order_quantities(uuid, jsonb, text),
  public.aliado_respond_order_quantities(uuid, boolean)
from public, anon;
grant execute on function public.count_order_badge(text),
  public.importer_propose_order_quantities(uuid, jsonb, text),
  public.aliado_respond_order_quantities(uuid, boolean)
to authenticated;

-- Approved removals are part of one adjustment, not separate rejected orders
-- for the purposes of notifying the buyer.
drop trigger trg_mc_notify_tr_status on public.transaction_requests;
create trigger trg_mc_notify_tr_status
after update on public.transaction_requests
for each row
when (not (
  old.qty_adjustment_proposal_id is not null
  and new.qty_adjustment_status is not distinct from 'aceptado'
  and new.status is not distinct from 'rechazado'
))
execute function public.mc_notify_tr_status_changed();

notify pgrst, 'reload schema';
