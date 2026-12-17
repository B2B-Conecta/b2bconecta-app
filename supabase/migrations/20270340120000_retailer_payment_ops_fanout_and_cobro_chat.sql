-- Fan-out approve/reject of retailer payment proof to sibling lines that share
-- the same payment operation (same storage path within checkout group × supplier).
-- Keeps evidence files; idempotent for retries; does not reverse an already
-- confirmed cobro (aprobado stays aprobado).

create or replace function public.admin_aprobar_pago_aliado (p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_path text;
  v_updated integer := 0;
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

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  if coalesce (trim (v_tr.pago_estado_revision), '') <> 'en_revision' then
    raise exception 'El pago no está en revisión';
  end if;

  if trim (coalesce (v_tr.pago_metodo, '')) = 'efectivo' then
    null;
  elsif v_tr.comprobante_pago_storage_path is null
     or length (trim (v_tr.comprobante_pago_storage_path)) = 0 then
    raise exception 'No hay comprobante para aprobar';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_path := nullif (btrim (coalesce (v_tr.comprobante_pago_storage_path, '')), '');

  update public.transaction_requests tr
  set
    pago_estado_revision = 'aprobado',
    pago_comprobante_rechazo_nota = null,
    pago_aprobado_at = coalesce (tr.pago_aprobado_at, now ()),
    confirmado_por = auth.uid (),
    updated_at = now ()
  where tr.importador_id = v_tr.importador_id
    and coalesce (trim (tr.pago_estado_revision), '') = 'en_revision'
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        and (
          (v_path is not null
            and nullif (btrim (coalesce (tr.comprobante_pago_storage_path, '')), '') = v_path)
          or (v_path is null
            and coalesce (tr.pago_metodo, '') = coalesce (v_tr.pago_metodo, ''))
        )
      )
    );

  get diagnostics v_updated = row_count;
  if v_updated < 1 then
    raise exception 'El pago no está en revisión o el pedido no existe';
  end if;

  perform public._admin_resolve_order_incidents_of_kind (
    p_request_id,
    'entrega_sin_cobro',
    auth.uid (),
    'Cobro al minorista confirmado (comprobante aprobado).'
  );
end;
$$;

grant execute on function public.admin_aprobar_pago_aliado (uuid) to authenticated;

create or replace function public.admin_rechazar_comprobante_pago (
  p_request_id uuid,
  p_nota text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_path text;
  v_nota text;
  v_updated integer := 0;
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

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'El pago no está en revisión o el pedido no existe';
  end if;

  if coalesce (trim (v_tr.pago_estado_revision), '') <> 'en_revision' then
    raise exception 'El pago no está en revisión o el pedido no existe';
  end if;

  -- Never reverse an already-confirmed cobro via this path.
  if coalesce (trim (v_tr.pago_estado_revision), '') = 'aprobado' then
    raise exception 'El cobro ya está confirmado; no se puede rechazar el comprobante.';
  end if;

  v_nota := nullif (btrim (coalesce (p_nota, '')), '');
  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_path := nullif (btrim (coalesce (v_tr.comprobante_pago_storage_path, '')), '');

  update public.transaction_requests tr
  set
    pago_estado_revision = 'rechazado',
    pago_comprobante_rechazo_nota = v_nota,
    pago_aprobado_at = null,
    confirmado_por = auth.uid (),
    updated_at = now ()
    -- Keep comprobante_pago_storage_path / file_name as evidence.
  where tr.importador_id = v_tr.importador_id
    and coalesce (trim (tr.pago_estado_revision), '') = 'en_revision'
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        and (
          (v_path is not null
            and nullif (btrim (coalesce (tr.comprobante_pago_storage_path, '')), '') = v_path)
          or (v_path is null
            and coalesce (tr.pago_metodo, '') = coalesce (v_tr.pago_metodo, ''))
        )
      )
    );

  get diagnostics v_updated = row_count;
  if v_updated < 1 then
    raise exception 'El pago no está en revisión o el pedido no existe';
  end if;
end;
$$;

grant execute on function public.admin_rechazar_comprobante_pago (uuid, text) to authenticated;

comment on function public.admin_aprobar_pago_aliado (uuid) is
  'Admin: aprueba el comprobante vigente del Aliado y hace fan-out a partidas hermanas con la misma operación de pago.';

comment on function public.admin_rechazar_comprobante_pago (uuid, text) is
  'Admin: rechaza el comprobante vigente (conserva archivo), con fan-out a la misma operación; no revierte cobros ya confirmados.';

notify pgrst, 'reload schema';
