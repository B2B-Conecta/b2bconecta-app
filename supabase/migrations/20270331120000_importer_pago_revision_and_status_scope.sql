-- Revisión del pago B2B → proveedor por el mayorista + avance de estado
-- al alcance del proveedor (mismo importador + checkout group).
-- Independiente del cobro al minorista y de la entrega física.

-- ─── Columnas de revisión del proveedor ─────────────────────────────────────
alter table public.transaction_requests
  add column if not exists proveedor_pago_revision_estado text,
  add column if not exists proveedor_pago_revision_at timestamptz,
  add column if not exists proveedor_pago_revision_por uuid,
  add column if not exists proveedor_pago_revision_nota text,
  add column if not exists proveedor_pago_comprobante_prev_storage_path text,
  add column if not exists proveedor_pago_comprobante_prev_file_name text;

comment on column public.transaction_requests.proveedor_pago_revision_estado is
  'Revisión del mayorista: pendiente | recibido | diferencia. Null si Admin aún no compartió pago.';
comment on column public.transaction_requests.proveedor_pago_revision_at is
  'Cuándo el mayorista confirmó recepción o reportó diferencia.';
comment on column public.transaction_requests.proveedor_pago_revision_por is
  'profiles.id del mayorista que actuó.';
comment on column public.transaction_requests.proveedor_pago_revision_nota is
  'Motivo si reporta diferencia.';
comment on column public.transaction_requests.proveedor_pago_comprobante_prev_storage_path is
  'Comprobante anterior cuando Admin sustituye uno ya revisado.';
comment on column public.transaction_requests.proveedor_pago_comprobante_prev_file_name is
  'Nombre del comprobante anterior sustituido.';

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'tr_proveedor_pago_revision_estado_chk'
  ) then
    alter table public.transaction_requests
      add constraint tr_proveedor_pago_revision_estado_chk
      check (
        proveedor_pago_revision_estado is null
        or proveedor_pago_revision_estado in ('pendiente', 'recibido', 'diferencia')
      );
  end if;
end
$$;

-- ─── Scope helper: incluye revisión + historial de comprobante ───────────────
create or replace function public._admin_apply_proveedor_pago_scope (
  p_request_id uuid,
  p_set jsonb
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_updated integer := 0;
  v_new_path text;
  v_replace_proof boolean := false;
begin
  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;
  v_new_path := nullif (btrim (coalesce (p_set ->> 'pago_comprobante_path', '')), '');

  -- Si Admin adjunta un comprobante distinto al vigente, archiva el previo y
  -- reinicia la revisión del mayorista sobre el archivo nuevo.
  if v_new_path is not null
     and v_tr.proveedor_pago_comprobante_storage_path is distinct from v_new_path then
    v_replace_proof := true;
  end if;

  update public.transaction_requests tr
  set
    proveedor_pago_condicion = coalesce (
      p_set ->> 'condicion',
      tr.proveedor_pago_condicion
    ),
    proveedor_pago_condicion_nota = case
      when p_set ? 'condicion_nota' then nullif (btrim (p_set ->> 'condicion_nota'), '')
      else tr.proveedor_pago_condicion_nota
    end,
    proveedor_pago_condicion_at = coalesce (
      (p_set ->> 'condicion_at')::timestamptz,
      tr.proveedor_pago_condicion_at
    ),
    proveedor_pago_condicion_por = coalesce (
      nullif (p_set ->> 'condicion_por', '')::uuid,
      tr.proveedor_pago_condicion_por
    ),
    proveedor_pago_hito = case
      when p_set ? 'hito' then nullif (btrim (p_set ->> 'hito'), '')
      else tr.proveedor_pago_hito
    end,
    proveedor_pago_hito_fecha = case
      when p_set ? 'hito_fecha' then nullif (p_set ->> 'hito_fecha', '')::timestamptz
      else tr.proveedor_pago_hito_fecha
    end,
    proveedor_pago_confirmado_at = case
      when p_set ? 'pago_confirmado_at'
        then nullif (p_set ->> 'pago_confirmado_at', '')::timestamptz
      else tr.proveedor_pago_confirmado_at
    end,
    proveedor_pago_confirmado_por = case
      when p_set ? 'pago_confirmado_por'
        then nullif (p_set ->> 'pago_confirmado_por', '')::uuid
      else tr.proveedor_pago_confirmado_por
    end,
    proveedor_pago_confirmado_nota = case
      when p_set ? 'pago_confirmado_nota'
        then nullif (btrim (p_set ->> 'pago_confirmado_nota'), '')
      else tr.proveedor_pago_confirmado_nota
    end,
    proveedor_pago_referencia = case
      when p_set ? 'pago_referencia'
        then nullif (btrim (p_set ->> 'pago_referencia'), '')
      else tr.proveedor_pago_referencia
    end,
    proveedor_pago_comprobante_prev_storage_path = case
      when v_replace_proof
        and tr.proveedor_pago_comprobante_storage_path is not null
        then tr.proveedor_pago_comprobante_storage_path
      when p_set ? 'pago_comprobante_prev_path'
        then nullif (btrim (p_set ->> 'pago_comprobante_prev_path'), '')
      else tr.proveedor_pago_comprobante_prev_storage_path
    end,
    proveedor_pago_comprobante_prev_file_name = case
      when v_replace_proof
        and tr.proveedor_pago_comprobante_file_name is not null
        then tr.proveedor_pago_comprobante_file_name
      when p_set ? 'pago_comprobante_prev_file'
        then nullif (btrim (p_set ->> 'pago_comprobante_prev_file'), '')
      else tr.proveedor_pago_comprobante_prev_file_name
    end,
    proveedor_pago_comprobante_storage_path = case
      when p_set ? 'pago_comprobante_path'
        then nullif (btrim (p_set ->> 'pago_comprobante_path'), '')
      else tr.proveedor_pago_comprobante_storage_path
    end,
    proveedor_pago_comprobante_file_name = case
      when p_set ? 'pago_comprobante_file'
        then nullif (btrim (p_set ->> 'pago_comprobante_file'), '')
      else tr.proveedor_pago_comprobante_file_name
    end,
    proveedor_pago_revision_estado = case
      when p_set ? 'revision_estado'
        then nullif (btrim (p_set ->> 'revision_estado'), '')
      when v_replace_proof or (
        p_set ? 'pago_confirmado_at'
        and nullif (p_set ->> 'pago_confirmado_at', '') is not null
      ) then 'pendiente'
      else tr.proveedor_pago_revision_estado
    end,
    proveedor_pago_revision_at = case
      when p_set ? 'revision_at'
        then nullif (p_set ->> 'revision_at', '')::timestamptz
      when v_replace_proof or (
        p_set ? 'pago_confirmado_at'
        and nullif (p_set ->> 'pago_confirmado_at', '') is not null
      ) then null
      else tr.proveedor_pago_revision_at
    end,
    proveedor_pago_revision_por = case
      when p_set ? 'revision_por'
        then nullif (p_set ->> 'revision_por', '')::uuid
      when v_replace_proof or (
        p_set ? 'pago_confirmado_at'
        and nullif (p_set ->> 'pago_confirmado_at', '') is not null
      ) then null
      else tr.proveedor_pago_revision_por
    end,
    proveedor_pago_revision_nota = case
      when p_set ? 'revision_nota'
        then nullif (btrim (p_set ->> 'revision_nota'), '')
      when v_replace_proof or (
        p_set ? 'pago_confirmado_at'
        and nullif (p_set ->> 'pago_confirmado_at', '') is not null
      ) then null
      else tr.proveedor_pago_revision_nota
    end,
    updated_at = now ()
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
  return v_updated;
end;
$$;

revoke all on function public._admin_apply_proveedor_pago_scope (uuid, jsonb)
  from public;

-- Al confirmar, deja revisión en pendiente para el mayorista.
create or replace function public.admin_confirma_pago_proveedor (
  p_request_id uuid,
  p_nota text default null,
  p_referencia text default null,
  p_comprobante_path text default null,
  p_comprobante_file_name text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_cond text;
  v_updated integer;
  v_path text := nullif (btrim (coalesce (p_comprobante_path, '')), '');
  v_file text := nullif (btrim (coalesce (p_comprobante_file_name, '')), '');
  v_ref text := nullif (btrim (coalesce (p_referencia, '')), '');
  v_imp uuid;
  v_anchor uuid;
begin
  perform public._assert_administrador ();

  select tr.proveedor_pago_condicion, tr.importador_id
    into v_cond, v_imp
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_cond is null then
    raise exception 'Registre primero la condición de pago al proveedor.';
  end if;

  if v_path is not null
     and v_path not like ('admin_proveedor_pago/' || p_request_id::text || '/%') then
    raise exception 'Ruta de comprobante inválida.';
  end if;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_strip_nulls (
      jsonb_build_object(
        'pago_confirmado_at', now ()::text,
        'pago_confirmado_por', v_uid::text,
        'pago_confirmado_nota', coalesce (p_nota, ''),
        'pago_referencia', coalesce (v_ref, ''),
        'pago_comprobante_path', v_path,
        'pago_comprobante_file', v_file,
        'revision_estado', 'pendiente'
      )
    )
  );

  -- Aviso al mayorista para revisar el comprobante.
  begin
    v_anchor := public.mc_tr_notif_anchor_id (p_request_id);
    insert into public.notifications (
      user_id, type, title, body, related_id, is_read
    )
    values (
      v_imp,
      'pago_proveedor_revision',
      'Comprobante de pago de B2B Conecta',
      'Revise el comprobante del pago a su negocio y confirme recepción o reporte una diferencia.',
      coalesce (v_anchor, p_request_id),
      false
    );
  exception
    when others then
      null;
  end;

  return jsonb_build_object(
    'updated', v_updated,
    'confirmado', true,
    'tiene_comprobante', v_path is not null,
    'tiene_referencia', v_ref is not null,
    'revision_estado', 'pendiente'
  );
end;
$$;

revoke all on function public.admin_confirma_pago_proveedor (
  uuid, text, text, text, text
) from public;
grant execute on function public.admin_confirma_pago_proveedor (
  uuid, text, text, text, text
) to authenticated;

-- ─── RPCs del mayorista ─────────────────────────────────────────────────────
create or replace function public.importador_confirma_pago_b2b (
  p_request_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_updated integer;
begin
  if v_uid is null then
    raise exception 'Sesión requerida.';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.importador_id is distinct from v_uid then
    raise exception 'Solo el proveedor de este pedido puede confirmar el pago.';
  end if;

  if v_tr.proveedor_pago_confirmado_at is null then
    raise exception 'Aún no hay pago registrado por B2B Conecta.';
  end if;

  if coalesce (v_tr.proveedor_pago_revision_estado, 'pendiente') = 'recibido' then
    return jsonb_build_object('updated', 0, 'estado', 'recibido');
  end if;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_build_object(
      'revision_estado', 'recibido',
      'revision_at', now ()::text,
      'revision_por', v_uid::text,
      'revision_nota', ''
    )
  );

  return jsonb_build_object(
    'updated', v_updated,
    'estado', 'recibido'
  );
end;
$$;

revoke all on function public.importador_confirma_pago_b2b (uuid) from public;
grant execute on function public.importador_confirma_pago_b2b (uuid) to authenticated;

create or replace function public.importador_reporta_diferencia_pago_b2b (
  p_request_id uuid,
  p_motivo text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_motivo text := nullif (btrim (coalesce (p_motivo, '')), '');
  v_updated integer;
  v_anchor uuid;
begin
  if v_uid is null then
    raise exception 'Sesión requerida.';
  end if;

  if v_motivo is null or char_length (v_motivo) < 4 then
    raise exception 'Indique el motivo de la diferencia (mín. 4 caracteres).';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.importador_id is distinct from v_uid then
    raise exception 'Solo el proveedor de este pedido puede reportar una diferencia.';
  end if;

  if v_tr.proveedor_pago_confirmado_at is null then
    raise exception 'Aún no hay pago registrado por B2B Conecta.';
  end if;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_build_object(
      'revision_estado', 'diferencia',
      'revision_at', now ()::text,
      'revision_por', v_uid::text,
      'revision_nota', v_motivo
    )
  );

  begin
    v_anchor := public.mc_tr_notif_anchor_id (p_request_id);
    insert into public.notifications (
      user_id, type, title, body, related_id, is_read
    )
    select p.id,
      'pago_proveedor_diferencia',
      'Diferencia en pago al proveedor',
      left (
        'El mayorista reportó una diferencia en el comprobante: ' || v_motivo,
        280
      ),
      coalesce (v_anchor, p_request_id),
      false
    from public.profiles p
    where p.role = 'administrador'
      and coalesce (p.account_access_status, 'active') = 'active';
  exception
    when others then
      null;
  end;

  return jsonb_build_object(
    'updated', v_updated,
    'estado', 'diferencia'
  );
end;
$$;

revoke all on function public.importador_reporta_diferencia_pago_b2b (uuid, text)
  from public;
grant execute on function public.importador_reporta_diferencia_pago_b2b (uuid, text)
  to authenticated;

-- ─── Avance Admin al alcance del proveedor (mismo grupo + importador) ───────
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
  v_next text;
  v_days integer;
  v_hours integer;
  v_imp uuid;
  v_group uuid;
  v_from text[];
begin
  perform public._assert_administrador ();

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  v_next := nullif (btrim (coalesce (p_next_status, '')), '');
  if v_next is null then
    raise exception 'Estado destino inválido';
  end if;

  select tr.status, tr.importador_id,
         coalesce (tr.checkout_group_id, tr.original_checkout_group_id)
    into st, v_imp, v_group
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
    v_from := array['pendiente', 'aprobado_admin'];
    update public.transaction_requests tr
    set
      status = 'en_preparacion',
      updated_at = now ()
    where tr.importador_id = v_imp
      and tr.status = any (v_from)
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
    return;
  end if;

  if v_next = 'pedido_listo' then
    if st is distinct from 'en_preparacion' then
      raise exception 'Solo pedidos en preparación pueden marcarse listos';
    end if;
    update public.transaction_requests tr
    set
      status = 'pedido_listo',
      updated_at = now ()
    where tr.importador_id = v_imp
      and tr.status = 'en_preparacion'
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

    -- Gate de retiro sobre la línea ancla (condición / pago / reserva).
    perform public.mc_assert_pedido_retiro_autorizado (p_request_id);

    v_from := array['pedido_listo', 'en_preparacion'];
    update public.transaction_requests tr
    set
      status = 'en_transito',
      transit_eta_days = v_days,
      transit_eta_hours = v_hours,
      transit_eta_set_at = case
        when v_days > 0 or v_hours > 0 then now ()
        else transit_eta_set_at
      end,
      updated_at = now ()
    where tr.importador_id = v_imp
      and tr.status = any (v_from)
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
    return;
  end if;

  raise exception 'Transición no permitida para administración: %', v_next;
end;
$$;

revoke all on function public.admin_avanza_pedido_estado (uuid, text, integer, integer)
  from public;
grant execute on function public.admin_avanza_pedido_estado (uuid, text, integer, integer)
  to authenticated;

-- Limpiar confirmación también limpia la revisión del mayorista.
create or replace function public.admin_clear_pago_proveedor_confirmacion (
  p_request_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_updated integer;
begin
  perform public._assert_administrador ();

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_build_object(
      'pago_confirmado_at', '',
      'pago_confirmado_por', '',
      'pago_confirmado_nota', '',
      'pago_referencia', '',
      'pago_comprobante_path', '',
      'pago_comprobante_file', '',
      'revision_estado', '',
      'revision_at', '',
      'revision_por', '',
      'revision_nota', ''
    )
  );

  return jsonb_build_object('updated', v_updated, 'cleared', true);
end;
$$;

revoke all on function public.admin_clear_pago_proveedor_confirmacion (uuid)
  from public;
grant execute on function public.admin_clear_pago_proveedor_confirmacion (uuid)
  to authenticated;

-- Realtime: listados/ficha del Mayorista reaccionan a cambios de estado/pago.
do $$
begin
  alter publication supabase_realtime add table public.transaction_requests;
exception
  when duplicate_object then
    null;
  when undefined_object then
    null;
end
$$;

notify pgrst, 'reload schema';
