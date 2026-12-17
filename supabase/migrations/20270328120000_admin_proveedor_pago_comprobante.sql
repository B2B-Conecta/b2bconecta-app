-- Soporte documental al confirmar pago al proveedor (referencia + comprobante).
-- Separado del cobro COD al minorista y de la entrega física.

alter table public.transaction_requests
  add column if not exists proveedor_pago_referencia text,
  add column if not exists proveedor_pago_comprobante_storage_path text,
  add column if not exists proveedor_pago_comprobante_file_name text;

comment on column public.transaction_requests.proveedor_pago_referencia is
  'Referencia bancaria u operación del pago B2B → proveedor.';
comment on column public.transaction_requests.proveedor_pago_comprobante_storage_path is
  'Comprobante Admin en order-invoices (carpeta admin_proveedor_pago/{request_id}/).';
comment on column public.transaction_requests.proveedor_pago_comprobante_file_name is
  'Nombre original del comprobante de pago al proveedor.';

-- Amplía el helper de alcance por proveedor del carrito.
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
    proveedor_pago_referencia = case
      when p_set ? 'pago_referencia'
        then nullif (btrim (p_set ->> 'pago_referencia'), '')
      else tr.proveedor_pago_referencia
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

drop function if exists public.admin_confirma_pago_proveedor (uuid, text);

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

  if v_path is not null
     and v_path not like ('admin_proveedor_pago/' || p_request_id::text || '/%') then
    raise exception 'Ruta de comprobante inválida.';
  end if;

  -- No borrar comprobante existente si no se envía uno nuevo.
  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_strip_nulls (
      jsonb_build_object(
        'pago_confirmado_at', now ()::text,
        'pago_confirmado_por', v_uid::text,
        'pago_confirmado_nota', coalesce (p_nota, ''),
        'pago_referencia', coalesce (v_ref, ''),
        'pago_comprobante_path', v_path,
        'pago_comprobante_file', v_file
      )
    )
  );

  return jsonb_build_object(
    'updated', v_updated,
    'confirmado', true,
    'tiene_comprobante', v_path is not null,
    'tiene_referencia', v_ref is not null
  );
end;
$$;

revoke all on function public.admin_confirma_pago_proveedor (
  uuid, text, text, text, text
) from public;
grant execute on function public.admin_confirma_pago_proveedor (
  uuid, text, text, text, text
) to authenticated;

comment on function public.admin_confirma_pago_proveedor (
  uuid, text, text, text, text
) is
  'Admin confirma pago al proveedor con nota, referencia y comprobante opcionales.';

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
      'pago_comprobante_file', ''
    )
  );

  return jsonb_build_object('updated', v_updated, 'cleared', true);
end;
$$;

-- Storage: Admin sube comprobantes bajo admin_proveedor_pago/{request_id}/…
drop policy if exists "order_inv_insert_admin_proveedor_pago" on storage.objects;
create policy "order_inv_insert_admin_proveedor_pago"
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_proveedor_pago'
  and exists (
    select 1
    from public.profiles p
    where p.id = auth.uid ()
      and p.role = 'administrador'
  )
  and exists (
    select 1
    from public.transaction_requests tr
    where tr.id::text = (storage.foldername (name))[2]
  )
);

drop policy if exists "order_inv_update_admin_proveedor_pago" on storage.objects;
create policy "order_inv_update_admin_proveedor_pago"
on storage.objects
for update
to authenticated
using (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_proveedor_pago'
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid () and p.role = 'administrador'
  )
)
with check (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_proveedor_pago'
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid () and p.role = 'administrador'
  )
);

drop policy if exists "order_inv_delete_admin_proveedor_pago" on storage.objects;
create policy "order_inv_delete_admin_proveedor_pago"
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_proveedor_pago'
  and exists (
    select 1 from public.profiles p
    where p.id = auth.uid () and p.role = 'administrador'
  )
);

-- Lectura: Admin + mayorista del pedido (nunca el minorista).
drop policy if exists "order_inv_select_admin_proveedor_pago" on storage.objects;
create policy "order_inv_select_admin_proveedor_pago"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_proveedor_pago'
  and (
    exists (
      select 1 from public.profiles p
      where p.id = auth.uid () and p.role = 'administrador'
    )
    or exists (
      select 1
      from public.transaction_requests tr
      where tr.id::text = (storage.foldername (name))[2]
        and tr.importador_id = auth.uid ()
    )
  )
);
