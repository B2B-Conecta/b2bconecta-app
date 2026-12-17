-- Base del pedido intermediado por Administración:
-- 1) Audiencia en mensajes del pedido (Admin↔Minorista / Admin↔Mayorista / compartido).
-- 2) Reserva y vencimiento por proveedor (separado de vigencia de tasa/cotización).
-- 3) Bloqueo de tránsito si la reserva está vencida.

-- ---------------------------------------------------------------------------
-- Chat intermediado: audience en transaction_request_messages
-- shared | admin_aliado | admin_importador
-- ---------------------------------------------------------------------------
alter table public.transaction_request_messages
  add column if not exists audience text not null default 'shared';

alter table public.transaction_request_messages
  drop constraint if exists trm_audience_check;

alter table public.transaction_request_messages
  add constraint trm_audience_check
  check (audience in ('shared', 'admin_aliado', 'admin_importador'));

comment on column public.transaction_request_messages.audience is
  'Canal del mensaje: shared (visible a ambas partes), admin_aliado (Admin↔minorista), admin_importador (Admin↔mayorista).';

create index if not exists trm_audience_idx
  on public.transaction_request_messages (transaction_request_id, audience);

drop policy if exists trm_select_participants on public.transaction_request_messages;

create policy trm_select_participants
  on public.transaction_request_messages for select
  to authenticated
  using (
    exists (
      select 1
      from public.transaction_requests tr
      where tr.id = transaction_request_messages.transaction_request_id
        and (
          exists (
            select 1
            from public.profiles p
            where p.id = auth.uid ()
              and p.role = 'administrador'
          )
          or (
            tr.aliado_id = auth.uid ()
            and transaction_request_messages.audience in ('shared', 'admin_aliado')
          )
          or (
            tr.importador_id = auth.uid ()
            and transaction_request_messages.audience in ('shared', 'admin_importador')
          )
        )
    )
  );

drop policy if exists trm_insert_participants on public.transaction_request_messages;

create policy trm_insert_participants
  on public.transaction_request_messages for insert
  to authenticated
  with check (
    author_id = auth.uid ()
    and exists (
      select 1
      from public.transaction_requests tr
      where tr.id = transaction_request_id
        and (
          (
            exists (
              select 1
              from public.profiles p
              where p.id = auth.uid ()
                and p.role = 'administrador'
            )
            and author_role = 'administrador'
            and audience in ('shared', 'admin_aliado', 'admin_importador')
          )
          or (
            tr.aliado_id = auth.uid ()
            and author_role = 'aliado'
            and audience in ('shared', 'admin_aliado')
            and (
              tr.status not in ('entregado', 'rechazado')
              or (
                tr.status = 'entregado'
                and coalesce(tr.at_entregado, tr.updated_at)
                  >= now() - interval '7 days'
              )
            )
          )
          or (
            tr.importador_id = auth.uid ()
            and author_role = 'importador'
            and audience in ('shared', 'admin_importador')
            and (
              tr.status not in ('entregado', 'rechazado')
              or (
                tr.status = 'entregado'
                and coalesce(tr.at_entregado, tr.updated_at)
                  >= now() - interval '7 days'
              )
            )
          )
        )
    )
  );

-- Notificaciones respetan la audiencia (no filtrar al otro merchant).
create or replace function public.mc_notify_trm_insert ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado uuid;
  v_imp uuid;
  v_status text;
  v_product text;
  v_name text;
  v_admin_name text;
  v_preview text;
  v_body text;
  v_admin uuid;
  v_audience text;
begin
  perform set_config('row_security', 'off', true);

  select tr.aliado_id, tr.importador_id, tr.status, nullif(btrim(pr.name), '')
    into v_aliado, v_imp, v_status, v_product
  from public.transaction_requests tr
  left join public.products pr on pr.id = tr.product_id
  where tr.id = new.transaction_request_id;

  if v_aliado is null then
    return new;
  end if;

  v_audience := coalesce(nullif(btrim(new.audience), ''), 'shared');
  v_preview := public.mc_message_preview(new.body, new.attachments);
  if v_product is not null then
    v_body := 'En el pedido de ' || v_product || ': ' || v_preview;
  else
    v_body := 'En tu pedido: ' || v_preview;
  end if;

  v_admin_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');

  if new.author_role = 'aliado' and v_imp is not null then
    v_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');
    if v_audience = 'shared' then
      perform public.mc_insert_notification(
        v_imp, v_name, v_body, 'mensaje', new.transaction_request_id::text
      );
    elsif v_audience = 'admin_aliado' then
      for v_admin in
        select adm.id
        from public.profiles adm
        where adm.role = 'administrador'
          and adm.deactivated_at is null
          and adm.id is distinct from new.author_id
      loop
        perform public.mc_insert_notification(
          v_admin, v_name, v_body, 'mensaje', new.transaction_request_id::text
        );
      end loop;
    end if;
  elsif new.author_role = 'importador' then
    v_name := coalesce(
      public.mc_actor_label_for_role(new.author_id, 'aliado'),
      'Almacén'
    );
    if v_audience = 'shared' then
      perform public.mc_insert_notification(
        v_aliado, v_name, v_body, 'mensaje', new.transaction_request_id::text
      );
    elsif v_audience = 'admin_importador' then
      v_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');
      for v_admin in
        select adm.id
        from public.profiles adm
        where adm.role = 'administrador'
          and adm.deactivated_at is null
          and adm.id is distinct from new.author_id
      loop
        perform public.mc_insert_notification(
          v_admin, v_name, v_body, 'mensaje', new.transaction_request_id::text
        );
      end loop;
    end if;
  elsif new.author_role = 'administrador' then
    if v_audience in ('shared', 'admin_aliado') then
      perform public.mc_insert_notification(
        v_aliado, 'B2B Conecta', v_body, 'mensaje', new.transaction_request_id::text
      );
    end if;
    if v_imp is not null and v_audience in ('shared', 'admin_importador') then
      perform public.mc_insert_notification(
        v_imp, 'B2B Conecta', v_body, 'mensaje', new.transaction_request_id::text
      );
    end if;
  end if;

  if new.author_role in ('aliado', 'importador')
     and v_status = 'entregado'
     and v_audience = 'shared' then
    for v_admin in
      select adm.id
      from public.profiles adm
      where adm.role = 'administrador'
        and adm.deactivated_at is null
        and adm.id is distinct from new.author_id
        and adm.id is distinct from v_aliado
        and adm.id is distinct from v_imp
    loop
      perform public.mc_insert_notification(
        v_admin, v_admin_name, v_body, 'mensaje', new.transaction_request_id::text
      );
    end loop;
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Reserva por proveedor (separada de vigencia de cotización / tasa Bs)
-- ---------------------------------------------------------------------------
alter table public.transaction_requests
  add column if not exists reserva_confirmada_at timestamptz,
  add column if not exists reserva_vence_at timestamptz,
  add column if not exists reserva_confirmada_por uuid references public.profiles (id),
  add column if not exists reserva_nota text,
  add column if not exists cotizacion_vigencia_nota text;

comment on column public.transaction_requests.reserva_confirmada_at is
  'Momento en que Administración registró la confirmación de reserva del mayorista.';
comment on column public.transaction_requests.reserva_vence_at is
  'Fecha/hora de vencimiento de la reserva de mercancía (no es vigencia de tasa/precio).';
comment on column public.transaction_requests.reserva_confirmada_por is
  'Administrador que registró o reconfirmó la reserva.';
comment on column public.transaction_requests.reserva_nota is
  'Nota operativa de la reserva (disponibilidad). No usar para tasa BCV ni vigencia de cotización.';
comment on column public.transaction_requests.cotizacion_vigencia_nota is
  'Nota aparte sobre vigencia de cotización/precio o tasa en Bs. Independiente de reserva_vence_at.';

create or replace function public.mc_tr_reserva_vencida (
  p_reserva_vence_at timestamptz
)
returns boolean
language sql
immutable
as $$
  select p_reserva_vence_at is not null and p_reserva_vence_at < now();
$$;

comment on function public.mc_tr_reserva_vencida (timestamptz) is
  'True si la reserva tiene vencimiento y ya pasó.';

create or replace function public.mc_assert_pedido_reserva_vigente (p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_vence timestamptz;
  v_confirmada timestamptz;
begin
  select tr.reserva_vence_at, tr.reserva_confirmada_at
    into v_vence, v_confirmada
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  -- Sin reserva registrada: no bloquea (pedidos legacy / aún no intermediados).
  if v_confirmada is null and v_vence is null then
    return;
  end if;

  if public.mc_tr_reserva_vencida (v_vence) then
    raise exception
      'La reserva del mayorista está vencida. Administración debe reconfirmar disponibilidad antes del despacho.'
      using errcode = 'P0001';
  end if;
end;
$$;

revoke all on function public.mc_assert_pedido_reserva_vigente (uuid) from public;
grant execute on function public.mc_assert_pedido_reserva_vigente (uuid) to authenticated;

-- Admin registra / reconfirma reserva para todas las líneas del proveedor en el carrito.
create or replace function public.admin_set_pedido_reserva (
  p_request_id uuid,
  p_vence_at timestamptz,
  p_nota text default null,
  p_cotizacion_vigencia_nota text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_updated integer := 0;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = v_uid
      and p.role = 'administrador'
      and p.deactivated_at is null
  ) then
    raise exception 'Solo administración puede registrar la reserva.';
  end if;

  if p_vence_at is null then
    raise exception 'Indique la fecha/hora de vencimiento de la reserva.';
  end if;

  if p_vence_at <= now() then
    raise exception 'El vencimiento de la reserva debe ser posterior a ahora.';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  update public.transaction_requests tr
  set
    reserva_confirmada_at = now(),
    reserva_vence_at = p_vence_at,
    reserva_confirmada_por = v_uid,
    reserva_nota = nullif(btrim(coalesce(p_nota, '')), ''),
    cotizacion_vigencia_nota = case
      when p_cotizacion_vigencia_nota is null then tr.cotizacion_vigencia_nota
      else nullif(btrim(p_cotizacion_vigencia_nota), '')
    end,
    updated_at = now()
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and (
          tr.checkout_group_id = v_group
          or tr.original_checkout_group_id = v_group
        )
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  get diagnostics v_updated = row_count;

  return jsonb_build_object(
    'updated', v_updated,
    'importador_id', v_imp,
    'checkout_group_id', v_group,
    'reserva_vence_at', p_vence_at
  );
end;
$$;

revoke all on function public.admin_set_pedido_reserva (uuid, timestamptz, text, text) from public;
grant execute on function public.admin_set_pedido_reserva (uuid, timestamptz, text, text) to authenticated;

comment on function public.admin_set_pedido_reserva (uuid, timestamptz, text, text) is
  'Admin confirma reserva del mayorista y fija vencimiento en todas las líneas del proveedor del carrito.';

-- Limpia reserva (p. ej. cancelación operativa) sin tocar cotizacion_vigencia_nota.
create or replace function public.admin_clear_pedido_reserva (p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_updated integer := 0;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = v_uid
      and p.role = 'administrador'
      and p.deactivated_at is null
  ) then
    raise exception 'Solo administración puede limpiar la reserva.';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  update public.transaction_requests tr
  set
    reserva_confirmada_at = null,
    reserva_vence_at = null,
    reserva_confirmada_por = null,
    reserva_nota = null,
    updated_at = now()
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and (
          tr.checkout_group_id = v_group
          or tr.original_checkout_group_id = v_group
        )
      )
    );

  get diagnostics v_updated = row_count;

  return jsonb_build_object('updated', v_updated, 'importador_id', v_imp);
end;
$$;

revoke all on function public.admin_clear_pedido_reserva (uuid) from public;
grant execute on function public.admin_clear_pedido_reserva (uuid) to authenticated;

-- Gate: importador no despacha si la reserva está vencida.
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
declare
  v_importador uuid;
  st text;
  inv text;
  v_days integer;
  v_hours integer;
begin
  if not exists (
    select 1
    from public.profiles p
    where p.id = auth.uid ()
      and p.role = 'importador'
  ) then
    raise exception 'Solo importadores pueden marcar en tránsito.';
  end if;

  v_days := coalesce(p_transit_eta_days, 0);
  v_hours := coalesce(p_transit_eta_hours, 0);

  if v_days < 0 or v_days > 365 or v_hours < 0 or v_hours > 23 then
    raise exception 'ETA inválido: días 0–365, horas 0–23.';
  end if;

  if v_days = 0 and v_hours = 0 then
    raise exception 'Indique al menos un día o una hora de tránsito estimado.';
  end if;

  select
    tr.importador_id,
    tr.status,
    tr.proveedor_factura_storage_path
  into
    v_importador, st, inv
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if v_importador is null then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_importador is distinct from auth.uid () then
    raise exception 'No autorizado para este pedido.';
  end if;

  if st is distinct from 'pedido_listo' then
    raise exception 'Solo pedidos listos para despacho pueden pasar a en tránsito.';
  end if;

  if coalesce(btrim(inv), '') = '' then
    raise exception 'Adjunte la factura del proveedor antes de marcar en tránsito.';
  end if;

  perform public.mc_assert_pedido_reserva_vigente (p_request_id);

  update public.transaction_requests
  set
    status = 'en_transito',
    transit_eta_days = v_days,
    transit_eta_hours = v_hours,
    transit_eta_set_at = now(),
    at_en_transito = coalesce(at_en_transito, now()),
    updated_at = now()
  where id = p_request_id;
end;
$$;

grant execute on function public.importer_marca_pedido_en_transito (uuid, integer, integer)
  to authenticated;

-- Admin tránsito (presente en app; asegura gate de reserva).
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
declare
  st text;
  inv text;
  v_days integer;
  v_hours integer;
begin
  if not exists (
    select 1
    from public.profiles p
    where p.id = auth.uid ()
      and p.role = 'administrador'
      and p.deactivated_at is null
  ) then
    raise exception 'Solo administración puede marcar en tránsito.';
  end if;

  v_days := coalesce(p_transit_eta_days, 0);
  v_hours := coalesce(p_transit_eta_hours, 0);

  if v_days < 0 or v_days > 365 or v_hours < 0 or v_hours > 23 then
    raise exception 'ETA inválido: días 0–365, horas 0–23.';
  end if;

  select tr.status, tr.proveedor_factura_storage_path
    into st, inv
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if st is null then
    raise exception 'Pedido no encontrado.';
  end if;

  if st not in ('pedido_listo', 'en_preparacion') then
    raise exception 'El pedido no está en un estado válido para tránsito.';
  end if;

  perform public.mc_assert_pedido_reserva_vigente (p_request_id);

  update public.transaction_requests
  set
    status = 'en_transito',
    transit_eta_days = v_days,
    transit_eta_hours = v_hours,
    transit_eta_set_at = case
      when v_days > 0 or v_hours > 0 then now()
      else transit_eta_set_at
    end,
    at_en_transito = coalesce(at_en_transito, now()),
    updated_at = now()
  where id = p_request_id;
end;
$$;

revoke all on function public.admin_marca_pedido_en_transito (uuid, integer, integer) from public;
grant execute on function public.admin_marca_pedido_en_transito (uuid, integer, integer) to authenticated;
