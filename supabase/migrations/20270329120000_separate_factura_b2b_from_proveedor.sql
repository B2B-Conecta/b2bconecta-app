-- Separa factura del proveedor (Admin + mayorista) de la factura B2B al minorista.
-- No reclasifica históricos ambiguos (liberados sin archivo B2B propio).

alter table public.transaction_requests
  add column if not exists factura_b2b_storage_path text,
  add column if not exists factura_b2b_file_name text,
  add column if not exists factura_b2b_uploaded_at timestamptz;

comment on column public.transaction_requests.factura_b2b_storage_path is
  'Factura emitida por B2B para la tienda (order-invoices/factura_b2b/{request_id}/…).';
comment on column public.transaction_requests.factura_b2b_file_name is
  'Nombre original de la factura B2B al minorista.';
comment on column public.transaction_requests.factura_b2b_uploaded_at is
  'Cuándo Admin adjuntó la factura B2B (antes o al liberar).';

-- Históricos: liberados sin path B2B propio quedan ambiguos (sin backfill).
-- Consulta de revisión (no muta):
--   select id, proveedor_factura_storage_path, factura_b2b_liberada_at, factura_b2b_storage_path
--   from transaction_requests
--   where factura_b2b_liberada_at is not null
--     and nullif(btrim(factura_b2b_storage_path), '') is null;

-- Si cambia el archivo B2B, hay que volver a liberar.
create or replace function public.tr_clear_factura_b2b_liberada_on_b2b_path_change ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'UPDATE'
     and new.factura_b2b_storage_path is distinct from old.factura_b2b_storage_path
  then
    new.factura_b2b_liberada_at := null;
    new.factura_b2b_liberada_por := null;
    new.factura_b2b_liberada_nota := null;
  end if;
  return new;
end;
$$;

drop trigger if exists tr_clear_factura_b2b_liberada_on_b2b_path_change
  on public.transaction_requests;
create trigger tr_clear_factura_b2b_liberada_on_b2b_path_change
before update of factura_b2b_storage_path on public.transaction_requests
for each row
execute function public.tr_clear_factura_b2b_liberada_on_b2b_path_change ();

-- Deja de acoplar liberación a cambios de la factura del proveedor.
drop trigger if exists tr_clear_factura_b2b_liberada_on_path_change
  on public.transaction_requests;

-- Admin adjunta la factura B2B (path ya subido a Storage).
create or replace function public.admin_adjuntar_factura_b2b (
  p_request_id uuid,
  p_storage_path text,
  p_file_name text default null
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
  v_path text := nullif (btrim (coalesce (p_storage_path, '')), '');
  v_file text := nullif (btrim (coalesce (p_file_name, '')), '');
  v_now timestamptz := now ();
  v_updated integer := 0;
begin
  perform public._assert_administrador ();

  if v_path is null then
    raise exception 'Indique la ruta del archivo de factura B2B.';
  end if;

  if v_path not like ('factura_b2b/' || p_request_id::text || '/%') then
    raise exception 'Ruta de factura B2B inválida.';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.status = 'rechazado' then
    raise exception 'No se puede adjuntar factura B2B en un pedido cancelado.';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  update public.transaction_requests tr
  set
    factura_b2b_storage_path = v_path,
    factura_b2b_file_name = coalesce (v_file, tr.factura_b2b_file_name),
    factura_b2b_uploaded_at = v_now,
    -- El trigger limpia liberación si el path cambió.
    updated_at = v_now
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status is distinct from 'rechazado';

  get diagnostics v_updated = row_count;

  return jsonb_build_object (
    'ok', true,
    'updated', v_updated,
    'storage_path', v_path
  );
end;
$$;

revoke all on function public.admin_adjuntar_factura_b2b (uuid, text, text)
  from public;
grant execute on function public.admin_adjuntar_factura_b2b (uuid, text, text)
  to authenticated;

comment on function public.admin_adjuntar_factura_b2b (uuid, text, text) is
  'Admin registra el archivo de factura B2B (separado de la factura del proveedor).';

-- Liberación: exige archivo B2B propio; idempotente (no reescribe liberada_at).
create or replace function public.admin_libera_factura_b2b (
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
  v_now timestamptz := now ();
  v_already boolean := false;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.status = 'rechazado' then
    raise exception 'No se puede liberar factura B2B en un pedido cancelado.';
  end if;

  if nullif (btrim (v_tr.factura_b2b_storage_path), '') is null then
    raise exception
      'Adjunte primero la factura B2B emitida para la tienda (archivo distinto al del proveedor).';
  end if;

  v_already := v_tr.factura_b2b_liberada_at is not null;
  v_nota := nullif (btrim (coalesce (p_nota, '')), '');
  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  update public.transaction_requests tr
  set
    factura_b2b_liberada_at = coalesce (tr.factura_b2b_liberada_at, v_now),
    factura_b2b_liberada_por = coalesce (tr.factura_b2b_liberada_por, auth.uid ()),
    factura_b2b_liberada_nota = case
      when v_nota is null then tr.factura_b2b_liberada_nota
      when tr.factura_b2b_liberada_nota is null
        or btrim (tr.factura_b2b_liberada_nota) = '' then v_nota
      else tr.factura_b2b_liberada_nota || E'\n' || v_nota
    end,
    -- Propaga el archivo B2B del ancla a líneas hermanas sin archivo propio.
    factura_b2b_storage_path = coalesce (
      nullif (btrim (tr.factura_b2b_storage_path), ''),
      v_tr.factura_b2b_storage_path
    ),
    factura_b2b_file_name = coalesce (
      nullif (btrim (tr.factura_b2b_file_name), ''),
      v_tr.factura_b2b_file_name
    ),
    factura_b2b_uploaded_at = coalesce (
      tr.factura_b2b_uploaded_at,
      v_tr.factura_b2b_uploaded_at,
      v_now
    ),
    updated_at = v_now
  where tr.importador_id = v_imp
    and nullif (btrim (coalesce (tr.factura_b2b_storage_path, v_tr.factura_b2b_storage_path)), '')
      is not null
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status is distinct from 'rechazado';

  get diagnostics v_updated = row_count;

  return jsonb_build_object (
    'ok', true,
    'updated', v_updated,
    'liberada_at', coalesce (v_tr.factura_b2b_liberada_at, v_now),
    'already_liberated', v_already
  );
end;
$$;

revoke all on function public.admin_libera_factura_b2b (uuid, text) from public;
grant execute on function public.admin_libera_factura_b2b (uuid, text) to authenticated;

comment on function public.admin_libera_factura_b2b (uuid, text) is
  'Libera la factura B2B (archivo propio) a la tienda. No usa la factura del proveedor.';

-- Storage: políticas de selección.
-- Proveedor: {request_id}/… y bundle_* → importador + Admin.
-- Factura B2B: factura_b2b/{request_id}/… → Admin siempre; aliado solo si liberada.
-- Pago proveedor: admin_proveedor_pago/… → Admin + importador (ya existente).

drop policy if exists "order_inv_select_participants" on storage.objects;
create policy "order_inv_select_participants"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'order-invoices'
  and (
    -- Admin: todo el bucket.
    exists (
      select 1
      from public.profiles p
      where p.id = auth.uid ()
        and p.role = 'administrador'
    )
    -- Mayorista: factura propia del pedido (no factura_b2b ni admin_proveedor_pago).
    or (
      (storage.foldername (name))[1] not in ('factura_b2b', 'admin_proveedor_pago')
      and exists (
        select 1
        from public.transaction_requests tr
        where tr.id::text = (storage.foldername (name))[1]
          and tr.importador_id = auth.uid ()
      )
    )
    or (
      (storage.foldername (name))[1] like 'bundle\_%'
      and exists (
        select 1
        from public.transaction_requests tr
        where tr.checkout_group_id::text =
          substring ((storage.foldername (name))[1] from 8)
          and tr.importador_id = auth.uid ()
      )
    )
    -- Minorista: SOLO factura_b2b liberada de su pedido.
    or (
      (storage.foldername (name))[1] = 'factura_b2b'
      and exists (
        select 1
        from public.transaction_requests tr
        where tr.id::text = (storage.foldername (name))[2]
          and tr.aliado_id = auth.uid ()
          and tr.factura_b2b_liberada_at is not null
          and nullif (btrim (tr.factura_b2b_storage_path), '') is not null
          and tr.factura_b2b_storage_path = name
      )
    )
  )
);

drop policy if exists "order_inv_insert_admin_factura_b2b" on storage.objects;
create policy "order_inv_insert_admin_factura_b2b"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'factura_b2b'
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid () and p.role = 'administrador'
  )
  and exists (
    select 1 from public.transaction_requests tr
    where tr.id::text = (storage.foldername (name))[2]
  )
);

drop policy if exists "order_inv_update_admin_factura_b2b" on storage.objects;
create policy "order_inv_update_admin_factura_b2b"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'factura_b2b'
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid () and p.role = 'administrador'
  )
)
with check (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'factura_b2b'
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid () and p.role = 'administrador'
  )
);

drop policy if exists "order_inv_delete_admin_factura_b2b" on storage.objects;
create policy "order_inv_delete_admin_factura_b2b"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'factura_b2b'
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid () and p.role = 'administrador'
  )
);

-- Guard de pago aliado: exige liberación + archivo B2B propio.
create or replace function public.tr_guard_aliado_pago_requiere_factura_b2b ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
begin
  if v_uid is null or new.aliado_id is distinct from v_uid then
    return new;
  end if;

  if tg_op = 'UPDATE'
     and (
       new.comprobante_pago_storage_path
         is distinct from old.comprobante_pago_storage_path
       or new.pago_metodo is distinct from old.pago_metodo
       or (
         new.pago_estado_revision is distinct from old.pago_estado_revision
         and new.pago_estado_revision in ('en_revision', 'pendiente')
       )
       or new.pago_declaracion is distinct from old.pago_declaracion
     )
     and (
       new.factura_b2b_liberada_at is null
       or nullif (btrim (coalesce (new.factura_b2b_storage_path, '')), '') is null
     )
  then
    raise exception
      'Espere a que B2B Conecta envíe la factura a la tienda antes de registrar el pago.';
  end if;

  return new;
end;
$$;

-- Notificación al liberar: solo transición null → not null (sin duplicar reintentos).
-- El cuerpo de mc_notify_tr_pago_y_factura ya filtra old.factura_b2b_liberada_at is null.
