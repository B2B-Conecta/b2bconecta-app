-- Control exclusivo de Admin sobre el porcentaje de publicación de productos.
-- - Valor global predeterminado en app_global_config ('catalog_publish_markup_pct').
-- - Excepción (override) y habilitación de columna en carga masiva por proveedor en profiles.
-- - Auditoría mínima en catalog_markup_audit_log.
-- - Protección en DB/RPC/trigger/carga masiva: el proveedor nunca puede modificar el porcentaje.
-- Idempotente. No altera snapshots históricos de transaction_requests ni el precio base en products.

-- 1) Columnas por proveedor en profiles
alter table public.profiles
  add column if not exists platform_catalog_markup_override_pct numeric,
  add column if not exists platform_catalog_markup_bulk_column_enabled boolean not null default false,
  add column if not exists platform_catalog_markup_updated_at timestamptz,
  add column if not exists platform_catalog_markup_updated_by uuid references public.profiles (id) on delete set null;

alter table public.profiles
  drop constraint if exists profiles_platform_catalog_markup_override_pct_chk;

alter table public.profiles
  add constraint profiles_platform_catalog_markup_override_pct_chk
  check (
    platform_catalog_markup_override_pct is null
    or (
      platform_catalog_markup_override_pct >= 0
      and platform_catalog_markup_override_pct <= 500
    )
  );

comment on column public.profiles.platform_catalog_markup_pct is
  'Porcentaje efectivo de publicación (0–500) administrado por Admin: override del proveedor o valor global.';
comment on column public.profiles.platform_catalog_markup_override_pct is
  'Override explícito definido por Admin para este proveedor; NULL hereda el valor global predeterminado.';
comment on column public.profiles.platform_catalog_markup_bulk_column_enabled is
  'Admin: habilita la columna opcional de porcentaje de publicación en plantillas/carga masiva CSV/XLSX.';
comment on column public.profiles.platform_catalog_markup_updated_at is
  'Última actualización administrativa de la configuración de porcentaje de publicación.';
comment on column public.profiles.platform_catalog_markup_updated_by is
  'Admin que realizó la última actualización del porcentaje de publicación.';

-- 2) Valor global predeterminado en app_global_config
insert into public.app_global_config (
  key,
  value_numeric,
  value_text,
  update_source,
  updated_at,
  updated_by
)
values (
  'catalog_publish_markup_pct',
  0,
  null,
  'admin_default',
  now (),
  null
)
on conflict (key) do nothing;

-- 3) Backfill seguro: preserva overrides > 0 ya existentes en importadores sin tocar pedidos ni precios base.
do $$
begin
  perform set_config('b2b.profile_privilege_ok', '1', true);
  update public.profiles
  set platform_catalog_markup_override_pct = round(platform_catalog_markup_pct, 2)
  where role = 'importador'
    and platform_catalog_markup_pct > 0
    and platform_catalog_markup_override_pct is null
    and platform_catalog_markup_updated_at is null;
end $$;

-- 4) Auditoría mínima de cambios de porcentaje de publicación
create table if not exists public.catalog_markup_audit_log (
  id uuid primary key default gen_random_uuid (),
  scope text not null check (scope in ('global', 'supplier')),
  importador_id uuid references public.profiles (id) on delete cascade,
  action text not null check (
    action in (
      'set_global',
      'set_supplier_override',
      'reset_supplier_to_global',
      'set_bulk_column'
    )
  ),
  previous_pct numeric,
  new_pct numeric,
  previous_bulk_column_enabled boolean,
  new_bulk_column_enabled boolean,
  changed_by uuid references public.profiles (id) on delete set null,
  changed_at timestamptz not null default now ()
);

create index if not exists idx_catalog_markup_audit_log_changed_at
  on public.catalog_markup_audit_log (changed_at desc);

alter table public.catalog_markup_audit_log enable row level security;

drop policy if exists catalog_markup_audit_log_admin_select on public.catalog_markup_audit_log;
create policy catalog_markup_audit_log_admin_select
  on public.catalog_markup_audit_log
  for select
  to authenticated
  using (public._profiles_caller_is_admin ());

comment on table public.catalog_markup_audit_log is
  'Auditoría de cambios administrativos al porcentaje de publicación global y por proveedor.';

-- 5) Helper de fórmula publicada (misma fórmula existente: base * (1 + pct / 100), redondeado a 4 dec.)
create or replace function public.catalog_published_price_usd (
  p_base_price_usd numeric,
  p_markup_pct numeric
)
returns numeric
language sql
immutable
as $$
  select case
    when p_base_price_usd is null then null
    else round(
      (
        p_base_price_usd
        * (1 + greatest(0::numeric, least(500::numeric, coalesce(p_markup_pct, 0::numeric))) / 100.0)
      )::numeric,
      4
    )
  end;
$$;

comment on function public.catalog_published_price_usd (numeric, numeric) is
  'Precio publicado = precio_base * (1 + porcentaje_autorizado / 100), redondeado a 4 decimales.';

-- 6) Endurecer _profiles_privilege_guard para impedir mutación directa de columnas de porcentaje por no-admins
create or replace function public._profiles_privilege_guard ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_seed_owner boolean := false;
  v_email text;
  v_privilege_ok boolean := false;
  v_kyc text;
  v_global_markup numeric := 0;
begin
  v_privilege_ok :=
    coalesce(current_setting('b2b.profile_privilege_ok', true), '') = '1';

  if tg_op = 'INSERT' then
    select lower(coalesce(u.email, ''))
      into v_email
    from auth.users u
    where u.id = new.id;

    if v_email is null or v_email = '' then
      v_email := lower(coalesce(auth.jwt () ->> 'email', ''));
    end if;

    v_is_seed_owner :=
      v_email in ('gimenopueyo@gmail.com', 'owner@motoconecta.seed')
      and not exists (
        select 1
        from public.profiles p
        where p.is_owner
      );

    if v_is_seed_owner then
      new.is_owner := true;
      new.role := 'administrador';
      if new.account_access_status is null
         or new.account_access_status in ('draft', 'pending_review') then
        new.account_access_status := 'active';
      end if;
      new.deactivated_at := null;
      new.deactivated_by := null;
    elsif v_privilege_ok then
      null;
    else
      new.is_owner := false;
      new.deactivated_at := null;
      new.deactivated_by := null;

      if coalesce(new.role, '') not in ('aliado', 'importador') then
        raise exception 'Rol de perfil no permitido en el alta'
          using errcode = '42501';
      end if;

      new.account_access_status := 'draft';
      new.account_review_note := null;
      v_kyc := lower(coalesce(nullif(btrim(new.kyc_status), ''), 'pendiente'));
      if v_kyc in ('aprobado', 'en_revision') then
        new.kyc_status := 'pendiente';
      elsif new.kyc_status is null or btrim(new.kyc_status) = '' then
        new.kyc_status := 'pendiente';
      end if;

      -- El proveedor nunca puede fijar su porcentaje de publicación en el alta.
      select coalesce(c.value_numeric, 0)
        into v_global_markup
      from public.app_global_config c
      where c.key = 'catalog_publish_markup_pct';

      new.platform_catalog_markup_pct := round(greatest(0, least(500, coalesce(v_global_markup, 0))), 2);
      new.platform_catalog_markup_override_pct := null;
      new.platform_catalog_markup_bulk_column_enabled := false;
      new.platform_catalog_markup_updated_at := null;
      new.platform_catalog_markup_updated_by := null;
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if not v_privilege_ok then
      if new.is_owner is distinct from old.is_owner
         or new.role is distinct from old.role
         or new.deactivated_at is distinct from old.deactivated_at
         or new.deactivated_by is distinct from old.deactivated_by then
        raise exception 'No autorizado a cambiar rol o privilegios de cuenta'
          using errcode = '42501';
      end if;

      if new.account_access_status is distinct from old.account_access_status
         or new.kyc_status is distinct from old.kyc_status
         or new.account_review_note is distinct from old.account_review_note then
        raise exception
          'No autorizado a cambiar el estado de aprobación de la cuenta'
          using errcode = '42501';
      end if;

      if new.platform_catalog_markup_pct is distinct from old.platform_catalog_markup_pct
         or new.platform_catalog_markup_override_pct is distinct from old.platform_catalog_markup_override_pct
         or new.platform_catalog_markup_bulk_column_enabled is distinct from old.platform_catalog_markup_bulk_column_enabled
         or new.platform_catalog_markup_updated_at is distinct from old.platform_catalog_markup_updated_at
         or new.platform_catalog_markup_updated_by is distinct from old.platform_catalog_markup_updated_by then
        raise exception
          'No autorizado a modificar el porcentaje de publicación de productos'
          using errcode = '42501';
      end if;
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public._profiles_privilege_guard () from public;
grant execute on function public._profiles_privilege_guard () to postgres, authenticated, service_role;

-- 7) Bloquear escritura del porcentaje en la RPC histórica del proveedor
create or replace function public.importador_set_platform_catalog_commercial (
  p_markup_pct numeric,
  p_envio_tipo text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tipo text := nullif(btrim(coalesce(p_envio_tipo, '')), '');
  v_current_markup numeric;
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  if p_markup_pct is not null then
    raise exception 'El porcentaje de publicación es administrado exclusivamente por Administración.'
      using errcode = '42501';
  end if;

  select p.platform_catalog_markup_pct
    into v_current_markup
  from public.profiles p
  where p.id = v_uid
    and p.role = 'importador'
    and p.deactivated_at is null;

  if not found then
    raise exception 'Solo mayoristas activos' using errcode = '42501';
  end if;

  if v_tipo is not null then
    v_tipo := upper(v_tipo);
    if v_tipo not in ('INCLUIDO', 'APARTE') then
      raise exception 'Condición de envío inválida' using errcode = '22023';
    end if;
    update public.profiles
    set envio_tipo = v_tipo
    where id = v_uid;
  end if;

  return jsonb_build_object(
    'platform_catalog_markup_pct', coalesce(v_current_markup, 0),
    'envio_tipo', (select envio_tipo from public.profiles where id = v_uid)
  );
end;
$$;

comment on function public.importador_set_platform_catalog_commercial (numeric, text) is
  'Obsoleta para porcentaje de publicación: rechaza cualquier intento del proveedor de modificar platform_catalog_markup_pct.';

revoke all on function public.importador_set_platform_catalog_commercial (numeric, text) from public, anon;
grant execute on function public.importador_set_platform_catalog_commercial (numeric, text) to authenticated;

-- 8) RPCs administrativas para consultar y actualizar el porcentaje de publicación
create or replace function public.admin_get_catalog_markup_settings ()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
set row_security = off
as $$
declare
  v_global_pct numeric := 0;
  v_global_updated_at timestamptz;
  v_global_updated_by_name text;
  v_suppliers jsonb;
  v_audit jsonb;
begin
  perform public._assert_administrador ();

  select
    coalesce(c.value_numeric, 0),
    c.updated_at,
    nullif(btrim(coalesce(u.business_name, '')), '')
  into v_global_pct, v_global_updated_at, v_global_updated_by_name
  from public.app_global_config c
  left join public.profiles u on u.id = c.updated_by
  where c.key = 'catalog_publish_markup_pct';

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', p.id,
        'business_name', coalesce(nullif(btrim(p.business_name), ''), 'Sin nombre'),
        'catalog_publish_as_platform', coalesce(p.catalog_publish_as_platform, false),
        'effective_pct', round(coalesce(p.platform_catalog_markup_override_pct, v_global_pct, 0), 2),
        'override_pct', p.platform_catalog_markup_override_pct,
        'bulk_column_enabled', coalesce(p.platform_catalog_markup_bulk_column_enabled, false),
        'updated_at', p.platform_catalog_markup_updated_at,
        'updated_by_name', nullif(btrim(coalesce(ub.business_name, '')), '')
      )
      order by lower(coalesce(p.business_name, '')), p.id
    ),
    '[]'::jsonb
  )
  into v_suppliers
  from public.profiles p
  left join public.profiles ub on ub.id = p.platform_catalog_markup_updated_by
  where p.role = 'importador'
    and p.deactivated_at is null;

  select coalesce(
    jsonb_agg(row_json order by changed_at desc),
    '[]'::jsonb
  )
  into v_audit
  from (
    select
      a.changed_at,
      jsonb_build_object(
        'id', a.id,
        'scope', a.scope,
        'action', a.action,
        'importador_id', a.importador_id,
        'supplier_name', nullif(btrim(coalesce(sp.business_name, '')), ''),
        'previous_pct', a.previous_pct,
        'new_pct', a.new_pct,
        'previous_bulk_column_enabled', a.previous_bulk_column_enabled,
        'new_bulk_column_enabled', a.new_bulk_column_enabled,
        'changed_by_name', nullif(btrim(coalesce(cb.business_name, '')), ''),
        'changed_at', a.changed_at
      ) as row_json
    from public.catalog_markup_audit_log a
    left join public.profiles sp on sp.id = a.importador_id
    left join public.profiles cb on cb.id = a.changed_by
    order by a.changed_at desc
    limit 12
  ) sub;

  return jsonb_build_object(
    'global_default_pct', round(coalesce(v_global_pct, 0), 2),
    'global_updated_at', v_global_updated_at,
    'global_updated_by_name', v_global_updated_by_name,
    'suppliers', v_suppliers,
    'recent_audit', v_audit
  );
end;
$$;

revoke all on function public.admin_get_catalog_markup_settings () from public, anon;
grant execute on function public.admin_get_catalog_markup_settings () to authenticated;

create or replace function public.admin_set_global_catalog_markup_pct (
  p_pct numeric
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_prev numeric := 0;
  v_next numeric;
  v_synced integer := 0;
begin
  perform public._assert_administrador ();

  if p_pct is null
     or p_pct = 'NaN'::numeric
     or p_pct < 0
     or p_pct > 500 then
    raise exception 'El porcentaje de publicación debe estar entre 0 y 500.'
      using errcode = '22023';
  end if;

  v_next := round(p_pct, 2);

  select coalesce(c.value_numeric, 0)
    into v_prev
  from public.app_global_config c
  where c.key = 'catalog_publish_markup_pct';

  insert into public.app_global_config (
    key,
    value_numeric,
    value_text,
    update_source,
    updated_at,
    updated_by
  )
  values (
    'catalog_publish_markup_pct',
    v_next,
    null,
    'admin_manual',
    now (),
    v_uid
  )
  on conflict (key) do update
  set
    value_numeric = excluded.value_numeric,
    update_source = excluded.update_source,
    updated_at = excluded.updated_at,
    updated_by = excluded.updated_by;

  -- Sincroniza solo proveedores que heredan el global (override IS NULL).
  -- No modifica products.price_usd ni transaction_requests.
  perform public._allow_profile_privilege ();
  update public.profiles
  set platform_catalog_markup_pct = v_next
  where role = 'importador'
    and platform_catalog_markup_override_pct is null;

  get diagnostics v_synced = row_count;

  insert into public.catalog_markup_audit_log (
    scope,
    importador_id,
    action,
    previous_pct,
    new_pct,
    changed_by,
    changed_at
  )
  values (
    'global',
    null,
    'set_global',
    v_prev,
    v_next,
    v_uid,
    now ()
  );

  return jsonb_build_object(
    'global_default_pct', v_next,
    'previous_pct', v_prev,
    'synced_suppliers', v_synced
  );
end;
$$;

revoke all on function public.admin_set_global_catalog_markup_pct (numeric) from public, anon;
grant execute on function public.admin_set_global_catalog_markup_pct (numeric) to authenticated;

create or replace function public.admin_set_supplier_catalog_markup_pct (
  p_importador_id uuid,
  p_override_pct numeric,
  p_bulk_column_enabled boolean default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_global numeric := 0;
  v_prev_effective numeric;
  v_prev_bulk boolean;
  v_next_override numeric;
  v_next_effective numeric;
  v_next_bulk boolean;
  v_action text;
begin
  perform public._assert_administrador ();

  if p_importador_id is null then
    raise exception 'Proveedor inválido.' using errcode = '22023';
  end if;

  if p_override_pct is not null then
    if p_override_pct = 'NaN'::numeric
       or p_override_pct < 0
       or p_override_pct > 500 then
      raise exception 'El porcentaje de publicación debe estar entre 0 y 500.'
        using errcode = '22023';
    end if;
    v_next_override := round(p_override_pct, 2);
    v_action := 'set_supplier_override';
  else
    v_next_override := null;
    v_action := 'reset_supplier_to_global';
  end if;

  select coalesce(c.value_numeric, 0)
    into v_global
  from public.app_global_config c
  where c.key = 'catalog_publish_markup_pct';

  select
    p.platform_catalog_markup_pct,
    coalesce(p.platform_catalog_markup_bulk_column_enabled, false)
  into v_prev_effective, v_prev_bulk
  from public.profiles p
  where p.id = p_importador_id
    and p.role = 'importador'
  for update;

  if not found then
    raise exception 'Proveedor no encontrado.' using errcode = 'P0002';
  end if;

  v_next_effective := round(coalesce(v_next_override, v_global, 0), 2);
  v_next_bulk := coalesce(p_bulk_column_enabled, v_prev_bulk);

  perform public._allow_profile_privilege ();
  update public.profiles
  set
    platform_catalog_markup_override_pct = v_next_override,
    platform_catalog_markup_pct = v_next_effective,
    platform_catalog_markup_bulk_column_enabled = v_next_bulk,
    platform_catalog_markup_updated_at = now (),
    platform_catalog_markup_updated_by = v_uid
  where id = p_importador_id;

  insert into public.catalog_markup_audit_log (
    scope,
    importador_id,
    action,
    previous_pct,
    new_pct,
    previous_bulk_column_enabled,
    new_bulk_column_enabled,
    changed_by,
    changed_at
  )
  values (
    'supplier',
    p_importador_id,
    v_action,
    v_prev_effective,
    v_next_effective,
    v_prev_bulk,
    v_next_bulk,
    v_uid,
    now ()
  );

  return jsonb_build_object(
    'importador_id', p_importador_id,
    'override_pct', v_next_override,
    'effective_pct', v_next_effective,
    'bulk_column_enabled', v_next_bulk
  );
end;
$$;

revoke all on function public.admin_set_supplier_catalog_markup_pct (uuid, numeric, boolean) from public, anon;
grant execute on function public.admin_set_supplier_catalog_markup_pct (uuid, numeric, boolean) to authenticated;

create or replace function public.admin_set_supplier_markup_bulk_column (
  p_importador_id uuid,
  p_enabled boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_prev_bulk boolean;
  v_effective numeric;
begin
  perform public._assert_administrador ();

  if p_importador_id is null or p_enabled is null then
    raise exception 'Parámetros inválidos.' using errcode = '22023';
  end if;

  select
    coalesce(p.platform_catalog_markup_bulk_column_enabled, false),
    coalesce(p.platform_catalog_markup_pct, 0)
  into v_prev_bulk, v_effective
  from public.profiles p
  where p.id = p_importador_id
    and p.role = 'importador'
  for update;

  if not found then
    raise exception 'Proveedor no encontrado.' using errcode = 'P0002';
  end if;

  perform public._allow_profile_privilege ();
  update public.profiles
  set
    platform_catalog_markup_bulk_column_enabled = p_enabled,
    platform_catalog_markup_updated_at = now (),
    platform_catalog_markup_updated_by = v_uid
  where id = p_importador_id;

  insert into public.catalog_markup_audit_log (
    scope,
    importador_id,
    action,
    previous_pct,
    new_pct,
    previous_bulk_column_enabled,
    new_bulk_column_enabled,
    changed_by,
    changed_at
  )
  values (
    'supplier',
    p_importador_id,
    'set_bulk_column',
    v_effective,
    v_effective,
    v_prev_bulk,
    p_enabled,
    v_uid,
    now ()
  );

  return jsonb_build_object(
    'importador_id', p_importador_id,
    'bulk_column_enabled', p_enabled,
    'effective_pct', v_effective
  );
end;
$$;

revoke all on function public.admin_set_supplier_markup_bulk_column (uuid, boolean) from public, anon;
grant execute on function public.admin_set_supplier_markup_bulk_column (uuid, boolean) to authenticated;

-- 9) Endurecer importador_bulk_upsert_products frente a columna de porcentaje manipulada/inválida
create or replace function public.importador_bulk_upsert_products (
  p_rows jsonb,
  p_options jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_solo_divisas boolean;
  v_effective_markup numeric := 0;
  v_bulk_markup_enabled boolean := false;
  v_upsert_mode text := lower(coalesce(p_options ->> 'upsert_mode', 'update_all'));
  v_new_active boolean := coalesce((p_options ->> 'new_products_active')::boolean, false);
  v_row jsonb;
  v_sku text;
  v_name text;
  v_price numeric;
  v_stock integer;
  v_min_qty integer;
  v_has_min boolean;
  v_sale numeric;
  v_desc text;
  v_category text;
  v_compat text;
  v_image text;
  v_warranty boolean;
  v_custom jsonb;
  v_discount jsonb;
  v_row_index integer;
  v_existing_id uuid;
  v_inserted integer := 0;
  v_updated integer := 0;
  v_skipped integer := 0;
  v_ignored_markup_rows integer := 0;
  v_errors jsonb := '[]'::jsonb;
  v_seen_skus jsonb := '{}'::jsonb;
  v_sku_key text;
  v_last_name text;
  v_last_id uuid;
  v_parent text;
  v_attr_name text;
  v_attr_value text;
  v_attrs jsonb;
  v_row_active boolean;
  v_has_active boolean;
  v_effective_active boolean;
  v_active_inserted integer := 0;
  v_variant_key text;
  v_variant_clash uuid;
  v_seen_variants jsonb := '{}'::jsonb;
  v_raw_markup text;
  v_parsed_markup numeric;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  select
    p.role,
    coalesce(p.pago_solo_divisas, false),
    coalesce(p.platform_catalog_markup_pct, 0),
    coalesce(p.platform_catalog_markup_bulk_column_enabled, false)
  into v_role, v_solo_divisas, v_effective_markup, v_bulk_markup_enabled
  from public.profiles p
  where p.id = v_uid;

  if v_role is distinct from 'importador' then
    raise exception 'Solo los importadores pueden importar productos';
  end if;

  if v_upsert_mode not in ('update_all', 'insert_only', 'price_stock_only') then
    raise exception 'upsert_mode inválido. Use update_all, insert_only o price_stock_only.';
  end if;

  if p_rows is null or jsonb_typeof(p_rows) <> 'array' then
    raise exception 'p_rows debe ser un arreglo JSON';
  end if;

  perform set_config('b2b.catalog_bulk', '1', true);

  for v_row in select * from jsonb_array_elements(p_rows)
  loop
    v_row_index := coalesce((v_row ->> 'row_index')::integer, 0);
    v_sku := trim(coalesce(v_row ->> 'sku', ''));
    v_name := trim(coalesce(v_row ->> 'name', ''));
    v_price := nullif(v_row ->> 'price_usd', '')::numeric;
    v_stock := nullif(v_row ->> 'stock', '')::integer;

    -- Columna de porcentaje de publicación: nunca puede modificar el porcentaje administrado
    -- por Admin ni el precio base. Si se envía un valor no numérico o fuera de 0..500, rechaza la fila.
    v_raw_markup := nullif(
      btrim(
        coalesce(
          v_row ->> 'publish_markup_pct',
          v_row ->> 'platform_catalog_markup_pct',
          v_row ->> 'porcentaje_publicacion',
          ''
        )
      ),
      ''
    );
    if v_raw_markup is not null then
      begin
        v_parsed_markup := replace(replace(v_raw_markup, '%', ''), ',', '.')::numeric;
        if v_parsed_markup = 'NaN'::numeric
           or v_parsed_markup < 0
           or v_parsed_markup > 500 then
          raise exception 'range';
        end if;
      exception
        when others then
          v_errors := v_errors || jsonb_build_array(jsonb_build_object(
            'row_index', v_row_index,
            'sku', v_sku,
            'code', 'INVALID_PUBLISH_MARKUP_PCT',
            'message', 'Porcentaje de publicación inválido (use un número entre 0 y 500). El porcentaje efectivo siempre lo controla Administración.'
          ));
          continue;
      end;
      -- Aunque sea válido (y aunque la columna esté habilitada), el rol proveedor
      -- nunca altera el porcentaje efectivo administrado por Admin.
      v_ignored_markup_rows := v_ignored_markup_rows + 1;
    end if;

    v_has_min := v_row ? 'min_order_qty';
    v_min_qty := null;
    if v_has_min then
      v_min_qty := coalesce(nullif(trim(v_row ->> 'min_order_qty'), '')::integer, 1);
      if v_min_qty < 1 then
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row_index', v_row_index,
          'sku', v_sku,
          'code', 'INVALID_MIN_ORDER_QTY',
          'message', 'La cantidad mínima de pedido debe ser 1 o más'
        ));
        continue;
      end if;
    end if;
    v_sale := nullif(v_row ->> 'sale_price_usd', '')::numeric;
    v_desc := nullif(trim(v_row ->> 'description'), '');
    v_category := nullif(trim(v_row ->> 'category'), '');
    v_compat := nullif(trim(v_row ->> 'compatibility'), '');
    v_image := nullif(trim(v_row ->> 'image_url'), '');
    v_warranty := coalesce((v_row ->> 'has_warranty')::boolean, false);
    v_custom := coalesce(v_row -> 'custom_fields', '{}'::jsonb)
      - 'publish_markup_pct'
      - 'platform_catalog_markup_pct'
      - 'porcentaje_publicacion'
      - 'markup_pct';
    v_discount := v_row -> 'discount_rules';

    if v_sku = '' then
      v_errors := v_errors || jsonb_build_array(jsonb_build_object(
        'row_index', v_row_index,
        'sku', v_sku,
        'code', 'REQUIRED_SKU',
        'message', 'SKU obligatorio'
      ));
      continue;
    end if;

    v_sku_key := lower(v_sku);
    if v_seen_skus ? v_sku_key then
      v_errors := v_errors || jsonb_build_array(jsonb_build_object(
        'row_index', v_row_index,
        'sku', v_sku,
        'code', 'DUPLICATE_SKU_IN_FILE',
        'message', 'SKU duplicado en el mismo lote'
      ));
      continue;
    end if;
    v_seen_skus := v_seen_skus || jsonb_build_object(v_sku_key, true);

    if v_name = '' then
      v_errors := v_errors || jsonb_build_array(jsonb_build_object(
        'row_index', v_row_index,
        'sku', v_sku,
        'code', 'REQUIRED_NAME',
        'message', 'Nombre obligatorio'
      ));
      continue;
    end if;

    if v_price is null or v_price < 0 then
      v_errors := v_errors || jsonb_build_array(jsonb_build_object(
        'row_index', v_row_index,
        'sku', v_sku,
        'code', 'INVALID_PRICE',
        'message', 'Precio inválido'
      ));
      continue;
    end if;

    if v_stock is null or v_stock < 0 then
      v_errors := v_errors || jsonb_build_array(jsonb_build_object(
        'row_index', v_row_index,
        'sku', v_sku,
        'code', 'INVALID_STOCK',
        'message', 'Stock inválido'
      ));
      continue;
    end if;

    if v_sale is not null and (v_sale <= 0 or v_sale >= v_price) then
      v_errors := v_errors || jsonb_build_array(jsonb_build_object(
        'row_index', v_row_index,
        'sku', v_sku,
        'code', 'INVALID_SALE_PRICE',
        'message', 'Precio oferta debe ser mayor a 0 y menor que precio lista'
      ));
      continue;
    end if;

    v_parent := nullif(lower(btrim(coalesce(v_row ->> 'parent_sku', ''))), '');
    v_attr_name := nullif(btrim(coalesce(v_row ->> 'variant_attribute_name', '')), '');
    v_attr_value := nullif(btrim(coalesce(v_row ->> 'variant_attribute_value', '')), '');
    v_has_active := v_row ? 'is_active';
    v_row_active := null;
    if v_has_active then
      begin
        v_row_active := (v_row ->> 'is_active')::boolean;
      exception
        when others then
          v_errors := v_errors || jsonb_build_array(jsonb_build_object(
            'row_index', v_row_index,
            'sku', v_sku,
            'code', 'INVALID_IS_ACTIVE',
            'message', 'Visibilidad inválida (use true/false o si/no en el archivo)'
          ));
          continue;
      end;
    end if;
    v_effective_active := coalesce(v_row_active, v_new_active);
    v_attrs := case
      when v_row ? 'variant_attributes'
        and jsonb_typeof(v_row -> 'variant_attributes') = 'object'
        and (v_row -> 'variant_attributes') <> '{}'::jsonb
        then v_row -> 'variant_attributes'
      when v_attr_name is not null and v_attr_value is not null
        then jsonb_build_object(v_attr_name, v_attr_value)
      else null
    end;

    if v_attrs is not null and (v_attr_name is null or v_attr_value is null) then
      select
        string_agg(key, ' / ' order by key),
        string_agg(value, ' / ' order by key)
        into v_attr_name, v_attr_value
      from jsonb_each_text(v_attrs);
    end if;

    if v_parent is not null and v_attr_value is null then
      v_errors := v_errors || jsonb_build_array(jsonb_build_object(
        'row_index', v_row_index,
        'sku', v_sku,
        'code', 'REQUIRED_VARIANT_VALUE',
        'message', 'La variante necesita un valor o atributos (presentación, talla, color)'
      ));
      continue;
    end if;

    if v_parent is not null then
      v_variant_key := v_parent || '|' || lower(v_attr_value);
      if v_seen_variants ? v_variant_key then
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row_index', v_row_index,
          'sku', v_sku,
          'code', 'DUPLICATE_VARIANT_IN_FILE',
          'message', 'Otra fila del lote ya usa esa opción para el mismo producto padre'
        ));
        continue;
      end if;
      v_seen_variants := v_seen_variants || jsonb_build_object(v_variant_key, true);
    end if;

    if v_solo_divisas and v_discount is not null then
      v_discount := v_discount - 'usd_payment_discount_pct';
    end if;

    select pr.id
      into v_existing_id
    from public.products pr
    where pr.owner_id = v_uid
      and lower(trim(pr.sku)) = v_sku_key
    limit 1;

    if v_parent is not null then
      select pr.id
        into v_variant_clash
      from public.products pr
      where pr.owner_id = v_uid
        and pr.parent_sku = v_parent
        and lower(btrim(pr.variant_attribute_value)) = lower(v_attr_value)
        and pr.id is distinct from v_existing_id
      limit 1;

      if v_variant_clash is not null then
        v_errors := v_errors || jsonb_build_array(jsonb_build_object(
          'row_index', v_row_index,
          'sku', v_sku,
          'code', 'DUPLICATE_VARIANT_OPTION',
          'message', 'Esa opción ya existe en otro SKU del mismo producto padre'
        ));
        continue;
      end if;
    end if;

    if v_existing_id is not null then
      if v_upsert_mode = 'insert_only' then
        v_skipped := v_skipped + 1;
        continue;
      end if;

      if v_upsert_mode = 'price_stock_only' then
        update public.products pr
        set
          price_usd = v_price,
          stock = v_stock,
          min_order_qty = case
            when v_has_min then v_min_qty
            else pr.min_order_qty
          end,
          sale_price_usd = v_sale,
          discount_rules = case
            when v_discount is null then pr.discount_rules
            when v_discount = 'null'::jsonb then null
            else v_discount
          end,
          has_warranty = v_warranty,
          custom_fields = coalesce(pr.custom_fields, '{}'::jsonb) || v_custom,
          is_active = case
            when v_has_active then v_row_active
            else pr.is_active
          end,
          parent_sku = case
            when v_row ? 'parent_sku' then v_parent
            else pr.parent_sku
          end,
          variant_attribute_name = case
            when v_row ? 'variant_attribute_name'
              or v_row ? 'variant_attributes' then v_attr_name
            else pr.variant_attribute_name
          end,
          variant_attribute_value = case
            when v_row ? 'variant_attribute_value'
              or v_row ? 'variant_attributes' then v_attr_value
            else pr.variant_attribute_value
          end,
          variant_attributes = case
            when v_row ? 'variant_attributes'
              or v_row ? 'variant_attribute_name'
              or v_row ? 'variant_attribute_value' then v_attrs
            else pr.variant_attributes
          end
        where pr.id = v_existing_id;
      else
        update public.products pr
        set
          sku = v_sku,
          name = v_name,
          description = v_desc,
          price_usd = v_price,
          stock = v_stock,
          min_order_qty = case
            when v_has_min then v_min_qty
            else pr.min_order_qty
          end,
          sale_price_usd = v_sale,
          category = v_category,
          compatibility = v_compat,
          image_url = v_image,
          has_warranty = v_warranty,
          is_active = case
            when v_has_active then v_row_active
            else pr.is_active
          end,
          discount_rules = case
            when v_discount is null then pr.discount_rules
            when v_discount = 'null'::jsonb then null
            else v_discount
          end,
          custom_fields = coalesce(pr.custom_fields, '{}'::jsonb) || v_custom,
          parent_sku = case
            when v_row ? 'parent_sku' then v_parent
            else pr.parent_sku
          end,
          variant_attribute_name = case
            when v_row ? 'variant_attribute_name'
              or v_row ? 'variant_attributes' then v_attr_name
            else pr.variant_attribute_name
          end,
          variant_attribute_value = case
            when v_row ? 'variant_attribute_value'
              or v_row ? 'variant_attributes' then v_attr_value
            else pr.variant_attribute_value
          end,
          variant_attributes = case
            when v_row ? 'variant_attributes'
              or v_row ? 'variant_attribute_name'
              or v_row ? 'variant_attribute_value' then v_attrs
            else pr.variant_attributes
          end
        where pr.id = v_existing_id;
      end if;

      v_updated := v_updated + 1;
    else
      insert into public.products (
        owner_id,
        sku,
        name,
        description,
        price_usd,
        sale_price_usd,
        stock,
        min_order_qty,
        category,
        compatibility,
        image_url,
        is_active,
        has_warranty,
        discount_rules,
        custom_fields,
        parent_sku,
        variant_attribute_name,
        variant_attribute_value,
        variant_attributes
      ) values (
        v_uid,
        v_sku,
        v_name,
        v_desc,
        v_price,
        v_sale,
        v_stock,
        coalesce(v_min_qty, 1),
        v_category,
        v_compat,
        v_image,
        v_effective_active,
        v_warranty,
        case
          when v_discount is null or v_discount = 'null'::jsonb then null
          else v_discount
        end,
        coalesce(v_custom, '{}'::jsonb),
        v_parent,
        v_attr_name,
        v_attr_value,
        v_attrs
      )
      returning id into v_last_id;

      v_last_name := v_name;
      v_inserted := v_inserted + 1;
      if v_effective_active then
        v_active_inserted := v_active_inserted + 1;
      end if;
    end if;
  end loop;

  if v_active_inserted > 0 then
    perform public.mc_notify_catalog_published(
      v_uid,
      v_active_inserted,
      case when v_active_inserted = 1 and v_inserted = 1 then v_last_name else null end,
      case when v_active_inserted = 1 and v_inserted = 1 then v_last_id else null end
    );
  end if;

  return jsonb_build_object(
    'inserted', v_inserted,
    'updated', v_updated,
    'skipped', v_skipped,
    'errors', v_errors,
    'ignored_markup_rows', v_ignored_markup_rows,
    'effective_markup_pct', v_effective_markup,
    'bulk_markup_column_enabled', v_bulk_markup_enabled
  );
end;
$$;

grant execute on function public.importador_bulk_upsert_products (jsonb, jsonb) to authenticated;
