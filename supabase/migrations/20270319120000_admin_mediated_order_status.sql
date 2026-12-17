-- Flujo intermediado: el avance de estado del pedido lo gestiona Administración (B2B).
-- El importador/proveedor conserva factura, flete, chat y cancelación; no marca preparación/listo/tránsito.
-- Trazabilidad: status_changed_by / status_changed_at en cada cambio de status.

alter table public.transaction_requests
  add column if not exists status_changed_by uuid references public.profiles (id),
  add column if not exists status_changed_at timestamptz;

comment on column public.transaction_requests.status_changed_by is
  'Último actor (auth.uid) que cambió status; auditoría del flujo intermediado.';
comment on column public.transaction_requests.status_changed_at is
  'Momento del último cambio de status.';

create or replace function public.tr_guard_tr_status_actor ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
begin
  if tg_op <> 'UPDATE' then
    return new;
  end if;

  if old.status is not distinct from new.status then
    return new;
  end if;

  -- Timestamps de etapa (idempotentes).
  if new.status = 'en_preparacion' then
    new.at_en_preparacion := coalesce (new.at_en_preparacion, now ());
  elsif new.status = 'pedido_listo' then
    new.at_pedido_listo := coalesce (new.at_pedido_listo, now ());
  elsif new.status = 'en_transito' then
    new.at_en_transito := coalesce (new.at_en_transito, now ());
  elsif new.status = 'entregado' then
    new.at_entregado := coalesce (new.at_entregado, now ());
  elsif new.status = 'rechazado' then
    new.at_rechazado := coalesce (new.at_rechazado, now ());
  elsif new.status = 'aprobado_admin' then
    new.at_aprobado_admin := coalesce (new.at_aprobado_admin, now ());
  end if;

  if auth.uid () is not null then
    new.status_changed_by := auth.uid ();
    new.status_changed_at := now ();
  end if;

  -- Jobs / service_role sin JWT.
  if auth.uid () is null then
    return new;
  end if;

  select p.role
    into v_role
  from public.profiles p
  where p.id = auth.uid ()
    and p.deactivated_at is null;

  if v_role = 'administrador' then
    return new;
  end if;

  -- Tienda: solo cierre de recepción.
  if v_role = 'aliado'
     and old.aliado_id = auth.uid ()
     and old.status in ('en_transito', 'enviado')
     and new.status = 'entregado' then
    return new;
  end if;

  -- Tienda: cancelación propia → rechazado.
  if v_role = 'aliado'
     and old.aliado_id = auth.uid ()
     and new.status = 'rechazado'
     and old.status not in ('entregado', 'rechazado') then
    return new;
  end if;

  -- Proveedor: solo cancelación en gestión temprana (no avance de fulfillment).
  if v_role = 'importador'
     and old.importador_id = auth.uid ()
     and new.status = 'rechazado'
     and old.status in ('pendiente', 'aprobado_admin', 'en_preparacion', 'pedido_listo') then
    return new;
  end if;

  raise exception
    'El avance del estado del pedido lo gestiona B2B Conecta.';
end;
$$;

drop trigger if exists tr_guard_tr_status_actor on public.transaction_requests;

create trigger tr_guard_tr_status_actor
before update of status on public.transaction_requests
for each row
execute function public.tr_guard_tr_status_actor ();

-- Importador ya no marca en tránsito.
create or replace function public.importer_marca_pedido_en_transito (
  p_request_id uuid,
  p_transit_eta_days integer,
  p_transit_eta_hours integer
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  raise exception
    'El avance del estado del pedido lo gestiona B2B Conecta. '
    'Conserve factura y disponibilidad; Administración marca el tránsito.';
end;
$$;

grant execute on function public.importer_marca_pedido_en_transito (uuid, integer, integer)
  to authenticated;

-- Administración: avance unificado pendiente/prep/listo/tránsito.
create or replace function public.admin_avanza_pedido_estado (
  p_request_id uuid,
  p_next_status text,
  p_transit_eta_days integer default 0,
  p_transit_eta_hours integer default 0
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  st text;
  inv text;
  v_next text;
  v_days integer;
  v_hours integer;
begin
  perform public._assert_administrador ();

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  v_next := nullif (btrim (coalesce (p_next_status, '')), '');
  if v_next is null then
    raise exception 'Estado destino inválido';
  end if;

  select tr.status, tr.proveedor_factura_storage_path
    into st, inv
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if st is null then
    raise exception 'Pedido no encontrado';
  end if;

  if v_next = 'en_preparacion' then
    if st not in ('pendiente', 'aprobado_admin') then
      raise exception 'Solo pedidos nuevos pueden pasar a preparación';
    end if;
    update public.transaction_requests
    set
      status = 'en_preparacion',
      updated_at = now ()
    where id = p_request_id;
    return;
  end if;

  if v_next = 'pedido_listo' then
    if st is distinct from 'en_preparacion' then
      raise exception 'Solo pedidos en preparación pueden marcarse listos';
    end if;
    update public.transaction_requests
    set
      status = 'pedido_listo',
      updated_at = now ()
    where id = p_request_id;
    return;
  end if;

  if v_next = 'en_transito' then
    if st not in ('pedido_listo', 'en_preparacion') then
      raise exception 'El pedido no está en un estado válido para tránsito';
    end if;

    v_days := coalesce (p_transit_eta_days, 0);
    v_hours := coalesce (p_transit_eta_hours, 0);
    if v_days < 0 or v_days > 365 or v_hours < 0 or v_hours > 23 then
      raise exception 'ETA inválido: días 0–365, horas 0–23';
    end if;

    perform public.mc_assert_pedido_reserva_vigente (p_request_id);

    update public.transaction_requests
    set
      status = 'en_transito',
      transit_eta_days = v_days,
      transit_eta_hours = v_hours,
      transit_eta_set_at = case
        when v_days > 0 or v_hours > 0 then now ()
        else transit_eta_set_at
      end,
      updated_at = now ()
    where id = p_request_id;
    return;
  end if;

  raise exception 'Transición no permitida para administración: %', v_next;
end;
$$;

revoke all on function public.admin_avanza_pedido_estado (uuid, text, integer, integer)
  from public;
grant execute on function public.admin_avanza_pedido_estado (uuid, text, integer, integer)
  to authenticated;

-- Alias: admin_marca_pedido_en_transito delega al avance unificado.
create or replace function public.admin_marca_pedido_en_transito (
  p_request_id uuid,
  p_transit_eta_days integer default 0,
  p_transit_eta_hours integer default 0
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.admin_avanza_pedido_estado (
    p_request_id,
    'en_transito',
    p_transit_eta_days,
    p_transit_eta_hours
  );
end;
$$;

revoke all on function public.admin_marca_pedido_en_transito (uuid, integer, integer)
  from public;
grant execute on function public.admin_marca_pedido_en_transito (uuid, integer, integer)
  to authenticated;

notify pgrst, 'reload schema';
