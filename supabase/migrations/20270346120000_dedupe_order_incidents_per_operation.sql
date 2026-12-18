-- Una incidencia lógica por operación (checkout_group + importador + kind).
-- Antes: al marcar varias partidas como entregado se abría una fila por partida
-- y admin_list_order_incidents las devolvía todas → duplicados en Admin.
--
-- Impacto en registros existentes: no se borran. La UI agrupa por operación;
-- nuevas aperturas reutilizan la incidencia abierta del grupo. Al resolver una,
-- se cierran las hermanas abiertas del mismo kind en el mismo grupo/proveedor.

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
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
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

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  -- Reutilizar incidencia abierta de la misma operación (hermanas del grupo).
  select c.id into v_id
  from public.order_admin_incidents c
  join public.transaction_requests tr on tr.id = c.transaction_request_id
  where c.kind = p_kind
    and c.status = 'abierta'
    and tr.importador_id = v_tr.importador_id
    and (
      c.transaction_request_id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
  order by c.opened_at asc, c.id asc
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
    update public.transaction_requests tr
    set
      incidencia_entrega_fallida_abierta = true,
      updated_at = now ()
    where tr.importador_id = v_tr.importador_id
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      );
  elsif p_kind = 'entrega_sin_cobro' then
    update public.transaction_requests tr
    set
      incidencia_sin_cobro_abierta = true,
      updated_at = now ()
    where tr.importador_id = v_tr.importador_id
      and coalesce (tr.pago_estado_revision, '') is distinct from 'aprobado'
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      );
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
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
begin
  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    return 0;
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  update public.order_admin_incidents c
  set
    status = 'resuelta',
    resolved_at = now (),
    resolved_by = coalesce (p_resolved_by, c.resolved_by),
    resolution_nota = coalesce (v_nota, c.resolution_nota),
    updated_at = now ()
  from public.transaction_requests tr
  where c.transaction_request_id = tr.id
    and c.kind = p_kind
    and c.status = 'abierta'
    and tr.importador_id = v_tr.importador_id
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );

  get diagnostics v_n = row_count;

  if p_kind = 'entrega_fallida' then
    update public.transaction_requests tr
    set
      incidencia_entrega_fallida_abierta = false,
      updated_at = now ()
    where tr.importador_id = v_tr.importador_id
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      );
  elsif p_kind = 'entrega_sin_cobro' then
    update public.transaction_requests tr
    set
      incidencia_sin_cobro_abierta = false,
      updated_at = now ()
    where tr.importador_id = v_tr.importador_id
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      );
  end if;

  return v_n;
end;
$$;

revoke all on function public._admin_resolve_order_incidents_of_kind (uuid, text, uuid, text)
  from public;

-- Resolver una tarjeta también cierra hermanas abiertas de la misma operación.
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
  v_n integer := 0;
begin
  perform public._assert_administrador ();

  select * into v_c
  from public.order_admin_incidents c
  where c.id = p_incident_id
  for update;

  if not found then
    raise exception 'Incidencia no encontrada.';
  end if;

  if v_c.status <> 'abierta' then
    return jsonb_build_object (
      'ok', true,
      'already_resolved', true,
      'id', v_c.id
    );
  end if;

  v_n := public._admin_resolve_order_incidents_of_kind (
    v_c.transaction_request_id,
    v_c.kind,
    auth.uid (),
    v_nota
  );

  return jsonb_build_object (
    'ok', true,
    'id', v_c.id,
    'resolved_siblings', v_n
  );
end;
$$;

revoke all on function public.admin_resuelve_order_incident (uuid, text) from public;
grant execute on function public.admin_resuelve_order_incident (uuid, text) to authenticated;

notify pgrst, 'reload schema';
