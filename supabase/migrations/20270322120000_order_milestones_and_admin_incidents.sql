-- Tres hitos independientes: entrega física · cobro al minorista · pago al proveedor.
-- Regla: marcar entregado NUNCA confirma cobro ni pago al proveedor.
-- Incidencias Admin: entrega_fallida | entrega_sin_cobro (abiertas hasta conciliar).

-- ---------------------------------------------------------------------------
-- Entrega fallida (no es «entregado»; el pedido sigue operativo en tránsito).
-- ---------------------------------------------------------------------------
alter table public.transaction_requests
  add column if not exists entrega_fallida_at timestamptz,
  add column if not exists entrega_fallida_nota text,
  add column if not exists entrega_fallida_por uuid references public.profiles (id),
  add column if not exists incidencia_entrega_fallida_abierta boolean not null default false,
  add column if not exists incidencia_sin_cobro_abierta boolean not null default false;

comment on column public.transaction_requests.entrega_fallida_at is
  'Último registro de intento de entrega fallido (Admin). No confirma recepción ni cobros.';
comment on column public.transaction_requests.incidencia_entrega_fallida_abierta is
  'Denorm: hay incidencia Admin abierta por entrega fallida.';
comment on column public.transaction_requests.incidencia_sin_cobro_abierta is
  'Denorm: hay incidencia Admin abierta por entrega sin cobro confirmado.';

-- ---------------------------------------------------------------------------
-- Incidencias operativas (solo Administración; no exponer liquidación a tienda).
-- ---------------------------------------------------------------------------
create table if not exists public.order_admin_incidents (
  id uuid primary key default gen_random_uuid (),
  transaction_request_id uuid not null
    references public.transaction_requests (id) on delete cascade,
  kind text not null check (kind in ('entrega_fallida', 'entrega_sin_cobro')),
  status text not null default 'abierta'
    check (status in ('abierta', 'resuelta')),
  body text not null check (char_length (btrim (body)) >= 3),
  opened_at timestamptz not null default now (),
  opened_by uuid references public.profiles (id),
  resolved_at timestamptz,
  resolved_by uuid references public.profiles (id),
  resolution_nota text,
  created_at timestamptz not null default now (),
  updated_at timestamptz not null default now ()
);

create index if not exists order_admin_incidents_tr_status_idx
  on public.order_admin_incidents (transaction_request_id, status, kind);

create unique index if not exists order_admin_incidents_one_open_per_kind
  on public.order_admin_incidents (transaction_request_id, kind)
  where status = 'abierta';

comment on table public.order_admin_incidents is
  'Incidencias operativas para Administración: entrega fallida o entrega sin cobro. No visibles a tienda/proveedor vía RLS.';

alter table public.order_admin_incidents enable row level security;

drop policy if exists order_admin_incidents_admin_select on public.order_admin_incidents;
create policy order_admin_incidents_admin_select
  on public.order_admin_incidents
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.profiles p
      where p.id = auth.uid ()
        and p.role = 'administrador'
        and p.deactivated_at is null
    )
  );

revoke all on table public.order_admin_incidents from public;
grant select on table public.order_admin_incidents to authenticated;

-- ---------------------------------------------------------------------------
-- Helpers de incidencia
-- ---------------------------------------------------------------------------
create or replace function public._admin_open_order_incident (
  p_request_id uuid,
  p_kind text,
  p_body text,
  p_opened_by uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_body text := btrim (coalesce (p_body, ''));
begin
  if p_kind not in ('entrega_fallida', 'entrega_sin_cobro') then
    raise exception 'Tipo de incidencia inválido.';
  end if;
  if char_length (v_body) < 3 then
    v_body := case p_kind
      when 'entrega_fallida' then 'Entrega fallida registrada por Administración.'
      else 'Entrega física sin cobro al minorista confirmado.'
    end;
  end if;

  select c.id into v_id
  from public.order_admin_incidents c
  where c.transaction_request_id = p_request_id
    and c.kind = p_kind
    and c.status = 'abierta'
  limit 1;

  if v_id is not null then
    update public.order_admin_incidents
    set
      body = v_body,
      updated_at = now ()
    where id = v_id;
  else
    insert into public.order_admin_incidents (
      transaction_request_id,
      kind,
      status,
      body,
      opened_by
    )
    values (
      p_request_id,
      p_kind,
      'abierta',
      v_body,
      p_opened_by
    )
    returning id into v_id;
  end if;

  if p_kind = 'entrega_fallida' then
    update public.transaction_requests
    set
      incidencia_entrega_fallida_abierta = true,
      updated_at = now ()
    where id = p_request_id;
  elsif p_kind = 'entrega_sin_cobro' then
    update public.transaction_requests
    set
      incidencia_sin_cobro_abierta = true,
      updated_at = now ()
    where id = p_request_id;
  end if;

  return v_id;
end;
$$;

revoke all on function public._admin_open_order_incident (uuid, text, text, uuid) from public;

create or replace function public._admin_resolve_order_incidents_of_kind (
  p_request_id uuid,
  p_kind text,
  p_resolved_by uuid default null,
  p_nota text default null
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n integer := 0;
  v_nota text := nullif (btrim (coalesce (p_nota, '')), '');
begin
  update public.order_admin_incidents c
  set
    status = 'resuelta',
    resolved_at = now (),
    resolved_by = coalesce (p_resolved_by, c.resolved_by),
    resolution_nota = coalesce (v_nota, c.resolution_nota),
    updated_at = now ()
  where c.transaction_request_id = p_request_id
    and c.kind = p_kind
    and c.status = 'abierta';

  get diagnostics v_n = row_count;

  if p_kind = 'entrega_fallida' then
    update public.transaction_requests
    set
      incidencia_entrega_fallida_abierta = false,
      updated_at = now ()
    where id = p_request_id;
  elsif p_kind = 'entrega_sin_cobro' then
    update public.transaction_requests
    set
      incidencia_sin_cobro_abierta = false,
      updated_at = now ()
    where id = p_request_id;
  end if;

  return v_n;
end;
$$;

revoke all on function public._admin_resolve_order_incidents_of_kind (uuid, text, uuid, text)
  from public;

-- ---------------------------------------------------------------------------
-- Trigger: al pasar a entregado → NO tocar cobros; abrir incidencia sin cobro.
-- ---------------------------------------------------------------------------
create or replace function public.tr_order_entregado_milestones ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op <> 'UPDATE' then
    return new;
  end if;

  if old.status is not distinct from new.status then
    return new;
  end if;

  if new.status = 'entregado' and old.status is distinct from 'entregado' then
    -- Garantiza independencia de hitos: la entrega no confirma cobros.
    new.pago_estado_revision := old.pago_estado_revision;
    new.pago_aprobado_at := old.pago_aprobado_at;
    new.confirmado_por := old.confirmado_por;
    new.proveedor_pago_confirmado_at := old.proveedor_pago_confirmado_at;
    new.proveedor_pago_confirmado_por := old.proveedor_pago_confirmado_por;
    new.proveedor_pago_confirmado_nota := old.proveedor_pago_confirmado_nota;

    -- Una entrega exitosa cierra incidencia de fallo previo.
    new.entrega_fallida_at := null;
    new.entrega_fallida_nota := null;
    new.entrega_fallida_por := null;
  end if;

  return new;
end;
$$;

drop trigger if exists tr_order_entregado_milestones on public.transaction_requests;
create trigger tr_order_entregado_milestones
before update of status on public.transaction_requests
for each row
execute function public.tr_order_entregado_milestones ();

create or replace function public.tr_order_entregado_open_sin_cobro ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op <> 'UPDATE' then
    return new;
  end if;

  if new.status = 'entregado'
     and old.status is distinct from 'entregado'
     and coalesce (new.pago_estado_revision, '') is distinct from 'aprobado' then
    perform public._admin_open_order_incident (
      new.id,
      'entrega_sin_cobro',
      case
        when new.minorista_pago_condicion = 'contra_entrega' then
          'Entrega física confirmada · cobro contra entrega pendiente.'
        else
          'Entrega física confirmada · cobro al minorista aún no confirmado.'
      end,
      null
    );
    -- Resolver fallos abiertos al lograr entrega.
    perform public._admin_resolve_order_incidents_of_kind (
      new.id,
      'entrega_fallida',
      null,
      'Entrega física confirmada posteriormente.'
    );
  end if;

  return new;
end;
$$;

drop trigger if exists tr_order_entregado_open_sin_cobro on public.transaction_requests;
create trigger tr_order_entregado_open_sin_cobro
after update of status on public.transaction_requests
for each row
execute function public.tr_order_entregado_open_sin_cobro ();

-- ---------------------------------------------------------------------------
-- Aliado confirma recepción: solo entrega física.
-- ---------------------------------------------------------------------------
create or replace function public.aliado_marca_pedido_entregado (p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid () is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  update public.transaction_requests tr
  set
    status = 'entregado',
    updated_at = now ()
  where tr.id = p_request_id
    and tr.aliado_id = auth.uid ()
    and (
      tr.status in ('en_transito', 'enviado')
      or (
        tr.customer_delivery_mode = 'PICKUP'
        and tr.status = 'pedido_listo'
      )
    );

  if not found then
    raise exception 'No se puede confirmar la recepción (estado o permiso inválido).';
  end if;
  -- Cobro al minorista y pago al proveedor quedan intactos (hitos independientes).
end;
$$;

create or replace function public.aliado_marca_pedidos_entregados_importador_en_grupo (
  p_checkout_group_id uuid,
  p_importador_id uuid
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n integer;
begin
  if auth.uid () is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  update public.transaction_requests tr
  set
    status = 'entregado',
    updated_at = now ()
  where tr.checkout_group_id = p_checkout_group_id
    and tr.importador_id = p_importador_id
    and tr.aliado_id = auth.uid ()
    and (
      tr.status in ('en_transito', 'enviado')
      or (
        tr.customer_delivery_mode = 'PICKUP'
        and tr.status = 'pedido_listo'
      )
    );

  get diagnostics v_n = row_count;
  if v_n < 1 then
    raise exception 'No se puede confirmar la recepción (estado o permiso inválido).';
  end if;
  return v_n;
end;
$$;

grant execute on function public.aliado_marca_pedido_entregado (uuid) to authenticated;
grant execute on function public.aliado_marca_pedidos_entregados_importador_en_grupo (uuid, uuid)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Admin: entrega fallida → incidencia abierta (sin marcar entregado ni cobros).
-- ---------------------------------------------------------------------------
create or replace function public.admin_registra_entrega_fallida (
  p_request_id uuid,
  p_nota text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_nota text;
  v_incident uuid;
  v_updated integer := 0;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.status not in ('en_transito', 'enviado', 'pedido_listo') then
    raise exception
      'Solo puede registrar entrega fallida en pedidos listos o en tránsito.';
  end if;

  if v_tr.status = 'entregado' then
    raise exception 'El pedido ya tiene entrega física confirmada.';
  end if;

  v_nota := nullif (btrim (coalesce (p_nota, '')), '');
  if v_nota is null then
    v_nota := 'Entrega fallida · pendiente de reintento o conciliación.';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  update public.transaction_requests tr
  set
    entrega_fallida_at = now (),
    entrega_fallida_nota = v_nota,
    entrega_fallida_por = auth.uid (),
    updated_at = now ()
  where tr.importador_id = v_imp
    and tr.status in ('en_transito', 'enviado', 'pedido_listo')
    and tr.status is distinct from 'entregado'
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );

  get diagnostics v_updated = row_count;

  for v_tr in
    select *
    from public.transaction_requests tr
    where tr.importador_id = v_imp
      and tr.status in ('en_transito', 'enviado', 'pedido_listo')
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
  loop
    v_incident := public._admin_open_order_incident (
      v_tr.id,
      'entrega_fallida',
      v_nota,
      auth.uid ()
    );
  end loop;

  return jsonb_build_object (
    'ok', true,
    'updated', v_updated,
    'incident_id', v_incident
  );
end;
$$;

revoke all on function public.admin_registra_entrega_fallida (uuid, text) from public;
grant execute on function public.admin_registra_entrega_fallida (uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Admin: listar / resolver incidencias
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_order_incidents (
  p_request_id uuid default null,
  p_only_open boolean default true
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_rows jsonb;
begin
  perform public._assert_administrador ();

  select coalesce (jsonb_agg (row_to_json (x)::jsonb order by x.opened_at desc), '[]'::jsonb)
  into v_rows
  from (
    select
      c.id,
      c.transaction_request_id,
      c.kind,
      c.status,
      c.body,
      c.opened_at,
      c.opened_by,
      c.resolved_at,
      c.resolved_by,
      c.resolution_nota,
      tr.checkout_group_id,
      tr.importador_id,
      tr.aliado_id,
      tr.status as order_status
    from public.order_admin_incidents c
    join public.transaction_requests tr on tr.id = c.transaction_request_id
    where (p_request_id is null or c.transaction_request_id = p_request_id
      or (
        p_request_id is not null
        and exists (
          select 1
          from public.transaction_requests anchor
          where anchor.id = p_request_id
            and coalesce (tr.checkout_group_id, tr.original_checkout_group_id)
              is not distinct from
              coalesce (anchor.checkout_group_id, anchor.original_checkout_group_id)
            and tr.importador_id = anchor.importador_id
        )
      ))
      and (not p_only_open or c.status = 'abierta')
  ) x;

  return v_rows;
end;
$$;

revoke all on function public.admin_list_order_incidents (uuid, boolean) from public;
grant execute on function public.admin_list_order_incidents (uuid, boolean) to authenticated;

create or replace function public.admin_resuelve_order_incident (
  p_incident_id uuid,
  p_nota text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_c public.order_admin_incidents%rowtype;
  v_nota text := nullif (btrim (coalesce (p_nota, '')), '');
begin
  perform public._assert_administrador ();

  select * into v_c
  from public.order_admin_incidents c
  where c.id = p_incident_id
  for update;

  if not found then
    raise exception 'Incidencia no encontrada.';
  end if;

  if v_c.status = 'resuelta' then
    return jsonb_build_object ('ok', true, 'already_resolved', true);
  end if;

  update public.order_admin_incidents
  set
    status = 'resuelta',
    resolved_at = now (),
    resolved_by = auth.uid (),
    resolution_nota = v_nota,
    updated_at = now ()
  where id = p_incident_id;

  if v_c.kind = 'entrega_fallida' then
    update public.transaction_requests
    set
      incidencia_entrega_fallida_abierta = false,
      updated_at = now ()
    where id = v_c.transaction_request_id
      and not exists (
        select 1
        from public.order_admin_incidents o
        where o.transaction_request_id = v_c.transaction_request_id
          and o.kind = 'entrega_fallida'
          and o.status = 'abierta'
          and o.id is distinct from p_incident_id
      );
  elsif v_c.kind = 'entrega_sin_cobro' then
    update public.transaction_requests
    set
      incidencia_sin_cobro_abierta = false,
      updated_at = now ()
    where id = v_c.transaction_request_id
      and not exists (
        select 1
        from public.order_admin_incidents o
        where o.transaction_request_id = v_c.transaction_request_id
          and o.kind = 'entrega_sin_cobro'
          and o.status = 'abierta'
          and o.id is distinct from p_incident_id
      );
  end if;

  return jsonb_build_object (
    'ok', true,
    'kind', v_c.kind,
    'transaction_request_id', v_c.transaction_request_id
  );
end;
$$;

revoke all on function public.admin_resuelve_order_incident (uuid, text) from public;
grant execute on function public.admin_resuelve_order_incident (uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Al confirmar cobro al minorista → cerrar incidencia entrega_sin_cobro.
-- ---------------------------------------------------------------------------
create or replace function public.admin_confirma_cobro_minorista (
  p_request_id uuid,
  p_nota text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_updated integer := 0;
  v_nota text;
  v_id uuid;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.status not in ('en_transito', 'enviado', 'entregado') then
    raise exception
      'Confirme el cobro cuando el pedido esté en tránsito o entregado.';
  end if;

  v_nota := nullif (btrim (coalesce (p_nota, '')), '');
  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  update public.transaction_requests tr
  set
    pago_metodo = coalesce (nullif (btrim (tr.pago_metodo), ''), 'efectivo'),
    pago_estado_revision = 'aprobado',
    pago_comprobante_rechazo_nota = null,
    pago_aprobado_at = coalesce (tr.pago_aprobado_at, now ()),
    confirmado_por = auth.uid (),
    minorista_pago_condicion_nota = case
      when v_nota is null then tr.minorista_pago_condicion_nota
      when tr.minorista_pago_condicion_nota is null
        or btrim (tr.minorista_pago_condicion_nota) = '' then v_nota
      else tr.minorista_pago_condicion_nota || E'\n' || v_nota
    end,
    updated_at = now ()
  where tr.importador_id = v_imp
    and tr.status in ('en_transito', 'enviado', 'entregado')
    and coalesce (tr.pago_estado_revision, '') is distinct from 'aprobado'
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );

  get diagnostics v_updated = row_count;

  for v_id in
    select tr.id
    from public.transaction_requests tr
    where tr.importador_id = v_imp
      and coalesce (tr.pago_estado_revision, '') = 'aprobado'
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
  loop
    perform public._admin_resolve_order_incidents_of_kind (
      v_id,
      'entrega_sin_cobro',
      auth.uid (),
      coalesce (v_nota, 'Cobro al minorista confirmado.')
    );
  end loop;

  return jsonb_build_object (
    'ok', true,
    'updated', v_updated
  );
end;
$$;

revoke all on function public.admin_confirma_cobro_minorista (uuid, text) from public;
grant execute on function public.admin_confirma_cobro_minorista (uuid, text) to authenticated;

-- También al aprobar comprobante del aliado.
create or replace function public.admin_aprobar_pago_aliado (p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_path text;
  v_pe text;
  v_metodo text;
begin
  if auth.uid () is null then
    raise exception 'No autenticado';
  end if;
  if not exists (
    select 1
    from public.profiles p
    where p.id = auth.uid ()
      and p.role = 'administrador'
  ) then
    raise exception 'Solo administradores' using errcode = '42501';
  end if;

  select
    tr.comprobante_pago_storage_path,
    tr.pago_estado_revision,
    tr.pago_metodo
  into v_path, v_pe, v_metodo
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if v_pe is null then
    raise exception 'Pedido no encontrado';
  end if;
  if coalesce (trim (v_pe), '') <> 'en_revision' then
    raise exception 'El pago no está en revisión';
  end if;
  if trim (coalesce (v_metodo, '')) = 'efectivo' then
  elsif v_path is null or length (trim (v_path)) = 0 then
    raise exception 'No hay comprobante para aprobar';
  end if;

  update public.transaction_requests
  set
    pago_estado_revision = 'aprobado',
    pago_comprobante_rechazo_nota = null,
    pago_aprobado_at = now (),
    confirmado_por = auth.uid (),
    updated_at = now ()
  where id = p_request_id;

  perform public._admin_resolve_order_incidents_of_kind (
    p_request_id,
    'entrega_sin_cobro',
    auth.uid (),
    'Cobro al minorista confirmado (comprobante aprobado).'
  );
end;
$$;

grant execute on function public.admin_aprobar_pago_aliado (uuid) to authenticated;

notify pgrst, 'reload schema';
