-- Condición de pago al proveedor (por proveedor del carrito) + autorización de retiro.
-- Condiciones: por_acordar | antes_del_retiro | despues_de_entrega
-- Hitos (solo despues_de_entrega): entrega_confirmada | cobro_minorista_confirmado | fecha_pactada
-- Autorización de retiro = avance a en_transito (Administración).

alter table public.transaction_requests
  add column if not exists proveedor_pago_condicion text,
  add column if not exists proveedor_pago_condicion_nota text,
  add column if not exists proveedor_pago_condicion_at timestamptz,
  add column if not exists proveedor_pago_condicion_por uuid
    references public.profiles (id),
  add column if not exists proveedor_pago_hito text,
  add column if not exists proveedor_pago_hito_fecha timestamptz,
  add column if not exists proveedor_pago_confirmado_at timestamptz,
  add column if not exists proveedor_pago_confirmado_por uuid
    references public.profiles (id),
  add column if not exists proveedor_pago_confirmado_nota text;

alter table public.transaction_requests
  drop constraint if exists tr_proveedor_pago_condicion_check;

alter table public.transaction_requests
  add constraint tr_proveedor_pago_condicion_check
  check (
    proveedor_pago_condicion is null
    or proveedor_pago_condicion in (
      'por_acordar',
      'antes_del_retiro',
      'despues_de_entrega'
    )
  );

alter table public.transaction_requests
  drop constraint if exists tr_proveedor_pago_hito_check;

alter table public.transaction_requests
  add constraint tr_proveedor_pago_hito_check
  check (
    proveedor_pago_hito is null
    or proveedor_pago_hito in (
      'entrega_confirmada',
      'cobro_minorista_confirmado',
      'fecha_pactada'
    )
  );

comment on column public.transaction_requests.proveedor_pago_condicion is
  'Condición de pago al proveedor acordada por Admin: por_acordar | antes_del_retiro | despues_de_entrega.';
comment on column public.transaction_requests.proveedor_pago_condicion_nota is
  'Referencia al acuerdo (p. ej. chat Admin↔mayorista).';
comment on column public.transaction_requests.proveedor_pago_hito is
  'Hito de exigibilidad cuando la condición es despues_de_entrega.';
comment on column public.transaction_requests.proveedor_pago_hito_fecha is
  'Fecha pactada de exigibilidad (solo si hito = fecha_pactada).';
comment on column public.transaction_requests.proveedor_pago_confirmado_at is
  'Momento en que Admin confirmó el pago al proveedor.';

-- ---------------------------------------------------------------------------
-- Gate de autorización de retiro (en_transito)
-- ---------------------------------------------------------------------------
create or replace function public.mc_assert_pedido_retiro_autorizado (p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cond text;
  v_pago_at timestamptz;
  v_hito text;
  v_hito_fecha timestamptz;
begin
  select
    tr.proveedor_pago_condicion,
    tr.proveedor_pago_confirmado_at,
    tr.proveedor_pago_hito,
    tr.proveedor_pago_hito_fecha
  into v_cond, v_pago_at, v_hito, v_hito_fecha
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  -- Reserva vencida (si hubo registro).
  perform public.mc_assert_pedido_reserva_vigente (p_request_id);

  if v_cond is null or v_cond = 'por_acordar' then
    raise exception
      'Condición de pago «Por acordar»: registre Antes del retiro o Después de la entrega antes de autorizar el retiro.'
      using errcode = 'P0001';
  end if;

  if v_cond = 'antes_del_retiro' then
    if v_pago_at is null then
      raise exception
        'Condición «Antes del retiro»: confirme el pago al proveedor antes de autorizar el retiro.'
        using errcode = 'P0001';
    end if;
    return;
  end if;

  if v_cond = 'despues_de_entrega' then
    if v_hito is null then
      raise exception
        'Condición «Después de la entrega»: registre el hito de exigibilidad del pago.'
        using errcode = 'P0001';
    end if;
    if v_hito = 'fecha_pactada' and v_hito_fecha is null then
      raise exception
        'Indique la fecha pactada de exigibilidad del pago al proveedor.'
        using errcode = 'P0001';
    end if;
    return;
  end if;

  raise exception 'Condición de pago al proveedor no reconocida.';
end;
$$;

revoke all on function public.mc_assert_pedido_retiro_autorizado (uuid) from public;
grant execute on function public.mc_assert_pedido_retiro_autorizado (uuid) to authenticated;

comment on function public.mc_assert_pedido_retiro_autorizado (uuid) is
  'Valida reserva vigente + condición de pago al proveedor antes de autorizar retiro (en_transito).';

-- Helper: actualiza columnas de condición en todas las líneas del proveedor del carrito.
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
begin
  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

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

-- Admin registra / actualiza condición de pago al proveedor.
create or replace function public.admin_set_proveedor_pago_condicion (
  p_request_id uuid,
  p_condicion text,
  p_nota text default null,
  p_hito text default null,
  p_hito_fecha timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_cond text;
  v_hito text;
  v_updated integer;
  v_payload jsonb;
begin
  perform public._assert_administrador ();

  v_cond := nullif (btrim (coalesce (p_condicion, '')), '');
  if v_cond is null
     or v_cond not in ('por_acordar', 'antes_del_retiro', 'despues_de_entrega') then
    raise exception
      'Condición inválida. Use por_acordar, antes_del_retiro o despues_de_entrega.';
  end if;

  v_hito := nullif (btrim (coalesce (p_hito, '')), '');

  if v_cond = 'despues_de_entrega' then
    if v_hito is null
       or v_hito not in (
         'entrega_confirmada',
         'cobro_minorista_confirmado',
         'fecha_pactada'
       ) then
      raise exception
        'Para «Después de la entrega» indique el hito: entrega_confirmada, cobro_minorista_confirmado o fecha_pactada.';
    end if;
    if v_hito = 'fecha_pactada' and p_hito_fecha is null then
      raise exception 'Indique la fecha pactada de exigibilidad.';
    end if;
  else
    v_hito := null;
    p_hito_fecha := null;
  end if;

  v_payload := jsonb_build_object(
    'condicion', v_cond,
    'condicion_nota', coalesce (p_nota, ''),
    'condicion_at', now (),
    'condicion_por', v_uid::text,
    'hito', coalesce (v_hito, ''),
    'hito_fecha', case
      when p_hito_fecha is null then ''
      else p_hito_fecha::text
    end
  );

  v_updated := public._admin_apply_proveedor_pago_scope (p_request_id, v_payload);

  return jsonb_build_object(
    'updated', v_updated,
    'condicion', v_cond,
    'hito', v_hito
  );
end;
$$;

revoke all on function public.admin_set_proveedor_pago_condicion (
  uuid, text, text, text, timestamptz
) from public;
grant execute on function public.admin_set_proveedor_pago_condicion (
  uuid, text, text, text, timestamptz
) to authenticated;

-- Admin confirma pago realizado al proveedor (exigido si antes_del_retiro).
create or replace function public.admin_confirma_pago_proveedor (
  p_request_id uuid,
  p_nota text default null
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
begin
  perform public._assert_administrador ();

  select tr.proveedor_pago_condicion
    into v_cond
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_cond is null then
    raise exception 'Registre primero la condición de pago al proveedor.';
  end if;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_build_object(
      'pago_confirmado_at', now ()::text,
      'pago_confirmado_por', v_uid::text,
      'pago_confirmado_nota', coalesce (p_nota, '')
    )
  );

  return jsonb_build_object('updated', v_updated, 'confirmado', true);
end;
$$;

revoke all on function public.admin_confirma_pago_proveedor (uuid, text) from public;
grant execute on function public.admin_confirma_pago_proveedor (uuid, text)
  to authenticated;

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
      'pago_confirmado_nota', ''
    )
  );

  return jsonb_build_object('updated', v_updated, 'cleared', true);
end;
$$;

revoke all on function public.admin_clear_pago_proveedor_confirmacion (uuid)
  from public;
grant execute on function public.admin_clear_pago_proveedor_confirmacion (uuid)
  to authenticated;

-- Integra el gate en el avance a en_transito.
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
begin
  perform public._assert_administrador ();

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  v_next := nullif (btrim (coalesce (p_next_status, '')), '');
  if v_next is null then
    raise exception 'Estado destino inválido';
  end if;

  select tr.status
    into st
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

    -- Reserva + condición de pago al proveedor.
    perform public.mc_assert_pedido_retiro_autorizado (p_request_id);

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

notify pgrst, 'reload schema';
