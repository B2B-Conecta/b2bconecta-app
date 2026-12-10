-- Restringe SELECT abierto sobre profiles (USING true) y aísla columnas sensibles.
-- Lectura de fila: propia, admin, contraparte de pedido/chat, o mayorista activo (vitrina).
-- Contacto sensible (RIF, teléfono, dirección, coords, instrucciones de pago, markup):
-- solo vía get_my_profile / get_profiles_contact / admin_select_profiles (security definer).

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
create or replace function public._profiles_caller_is_admin ()
returns boolean
language sql
stable
security definer
set search_path = public
set row_security = off
as $$
  select exists (
    select 1
    from public.profiles me
    where me.id = auth.uid ()
      and me.role = 'administrador'
      and me.deactivated_at is null
      and coalesce(me.account_access_status, 'active') is distinct from 'rejected'
  );
$$;

revoke all on function public._profiles_caller_is_admin () from public, anon, authenticated;
grant execute on function public._profiles_caller_is_admin () to authenticated, service_role;

create or replace function public._profiles_has_trade_relation (p_profile_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
set row_security = off
as $$
  select
    p_profile_id is not null
    and auth.uid () is not null
    and (
      exists (
        select 1
        from public.transaction_requests tr
        where (tr.aliado_id = auth.uid () and tr.importador_id = p_profile_id)
           or (tr.importador_id = auth.uid () and tr.aliado_id = p_profile_id)
      )
      or exists (
        select 1
        from public.store_supplier_threads t
        where (t.aliado_id = auth.uid () and t.importador_id = p_profile_id)
           or (t.importador_id = auth.uid () and t.aliado_id = p_profile_id)
      )
    );
$$;

revoke all on function public._profiles_has_trade_relation (uuid) from public, anon, authenticated;
grant execute on function public._profiles_has_trade_relation (uuid) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Políticas SELECT (reemplaza USING true)
-- ---------------------------------------------------------------------------
drop policy if exists profiles_select_authenticated on public.profiles;

drop policy if exists profiles_select_own on public.profiles;
create policy profiles_select_own
  on public.profiles
  for select
  to authenticated
  using (id = auth.uid ());

drop policy if exists profiles_select_admin on public.profiles;
create policy profiles_select_admin
  on public.profiles
  for select
  to authenticated
  using ((select public._profiles_caller_is_admin ()));

-- Pedidos + chat: helper con row_security=off (evita 42P17 con políticas de TR).
drop policy if exists profiles_select_order_counterparty on public.profiles;
create policy profiles_select_order_counterparty
  on public.profiles
  for select
  to authenticated
  using ((select public._profiles_has_trade_relation (id)));

drop policy if exists profiles_select_chat_counterparty on public.profiles;

-- Vitrina / catálogo: solo mayoristas activos (sin RIF/tel/dirección vía grants de columna).
drop policy if exists profiles_select_marketplace_importer on public.profiles;
create policy profiles_select_marketplace_importer
  on public.profiles
  for select
  to authenticated
  using (
    role = 'importador'
    and deactivated_at is null
    and coalesce(nullif(btrim(account_access_status), ''), 'active') = 'active'
  );

-- ---------------------------------------------------------------------------
-- Columnas sensibles: no SELECT directo para authenticated
-- ---------------------------------------------------------------------------
do $$
declare
  -- Coordenadas quedan en SELECT (ordenación «cerca de mí» en catálogo de
  -- mayoristas activos). RIF/tel/dirección/instrucciones/markup van por RPC.
  sensitive text[] := array[
    'rif',
    'phone',
    'direccion',
    'fiscal_maps_url',
    'legal_contact_name',
    'legal_contact_email',
    'legal_contact_phone',
    'legal_reference',
    'cedula',
    'pago_metodo_instrucciones',
    'platform_catalog_markup_pct',
    'referred_by_external_phone',
    'referred_by_external_email'
  ];
  grant_list text;
begin
  revoke select on table public.profiles from authenticated;
  revoke select on table public.profiles from anon;

  select string_agg(format('%I', c.column_name), ', ' order by c.ordinal_position)
    into grant_list
  from information_schema.columns c
  where c.table_schema = 'public'
    and c.table_name = 'profiles'
    and not (c.column_name = any (sensitive));

  if grant_list is null or btrim(grant_list) = '' then
    raise exception 'profiles: no hay columnas públicas para GRANT SELECT';
  end if;

  execute format(
    'grant select (%s) on table public.profiles to authenticated',
    grant_list
  );
end;
$$;

-- service_role / postgres conservan acceso pleno (Edge, migraciones, seeds).
grant select on table public.profiles to service_role;

-- ---------------------------------------------------------------------------
-- RPCs acotadas para datos sensibles
-- ---------------------------------------------------------------------------
create or replace function public.get_my_profile ()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
set row_security = off
as $$
declare
  v_uid uuid := auth.uid ();
  v_row jsonb;
begin
  if v_uid is null then
    return null;
  end if;
  select to_jsonb (p) into v_row
  from public.profiles p
  where p.id = v_uid;
  return v_row;
end;
$$;

revoke all on function public.get_my_profile () from public, anon;
grant execute on function public.get_my_profile () to authenticated;

comment on function public.get_my_profile () is
  'Perfil completo del usuario autenticado (incluye columnas de contacto sensibles).';

create or replace function public.get_profiles_contact (p_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = public
set row_security = off
as $$
declare
  v_uid uuid := auth.uid ();
  v_admin boolean := public._profiles_caller_is_admin ();
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;
  if p_ids is null or coalesce(cardinality(p_ids), 0) = 0 then
    return '[]'::jsonb;
  end if;

  return coalesce(
    (
      select jsonb_agg (
        jsonb_build_object(
          'id', p.id,
          'rif', p.rif,
          'phone', p.phone,
          'direccion', p.direccion,
          'fiscal_maps_url', p.fiscal_maps_url,
          'latitude', p.latitude,
          'longitude', p.longitude,
          'legal_contact_name', p.legal_contact_name,
          'legal_contact_email', p.legal_contact_email,
          'legal_contact_phone', p.legal_contact_phone,
          'cedula', p.cedula,
          'pago_metodo_instrucciones', p.pago_metodo_instrucciones,
          'platform_catalog_markup_pct', p.platform_catalog_markup_pct
        )
        order by p.id
      )
      from public.profiles p
      where p.id = any (p_ids)
        and (
          p.id = v_uid
          or v_admin
          or public._profiles_has_trade_relation (p.id)
        )
    ),
    '[]'::jsonb
  );
end;
$$;

revoke all on function public.get_profiles_contact (uuid[]) from public, anon;
grant execute on function public.get_profiles_contact (uuid[]) to authenticated;

comment on function public.get_profiles_contact (uuid[]) is
  'Contacto sensible de perfiles: solo propio, admin o contraparte de pedido/chat.';

create or replace function public.admin_select_profiles ()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
set row_security = off
as $$
begin
  perform public._assert_administrador ();
  return coalesce(
    (select jsonb_agg (to_jsonb (p) order by p.created_at desc nulls last) from public.profiles p),
    '[]'::jsonb
  );
end;
$$;

revoke all on function public.admin_select_profiles () from public, anon;
grant execute on function public.admin_select_profiles () to authenticated;

comment on function public.admin_select_profiles () is
  'Admin: listado completo de profiles (incluye columnas sensibles).';

-- ---------------------------------------------------------------------------
-- Tienda pública: ocultar contacto real si publica como B2B Conecta
-- ---------------------------------------------------------------------------
create or replace function public.aliado_importer_store_profile (p_importador_id uuid)
returns table (
  id uuid,
  business_name text,
  rif text,
  phone text,
  estado text,
  ciudad text,
  direccion text,
  fiscal_maps_url text,
  logo_storage_path text,
  rating_avg_received_rolling100 numeric,
  rating_count_received_rolling100 integer,
  min_order_amount_ref numeric,
  min_order_currency text,
  catalog_featured_until timestamptz,
  catalog_verified_at timestamptz,
  catalog_publish_as_platform boolean,
  pago_solo_divisas boolean,
  accepted_pago_metodos text[]
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public._assert_importer_store_viewer ();

  if p_importador_id is null or not public._importer_store_is_public (p_importador_id) then
    return;
  end if;

  return query
  select
    p.id,
    case
      when coalesce(p.catalog_publish_as_platform, false) then 'B2B Conecta'::text
      else p.business_name
    end,
    case when coalesce(p.catalog_publish_as_platform, false) then null else p.rif end,
    case when coalesce(p.catalog_publish_as_platform, false) then null else p.phone end,
    p.estado,
    p.ciudad,
    case when coalesce(p.catalog_publish_as_platform, false) then null else p.direccion end,
    case when coalesce(p.catalog_publish_as_platform, false) then null else p.fiscal_maps_url end,
    case
      when coalesce(p.catalog_publish_as_platform, false) then null
      else p.logo_storage_path
    end,
    p.rating_avg_received_rolling100,
    p.rating_count_received_rolling100,
    p.min_order_amount_ref,
    p.min_order_currency,
    p.catalog_featured_until,
    p.catalog_verified_at,
    coalesce(p.catalog_publish_as_platform, false),
    coalesce(p.pago_solo_divisas, false),
    p.accepted_pago_metodos
  from public.profiles p
  where p.id = p_importador_id;
end;
$$;

revoke all on function public.aliado_importer_store_profile (uuid) from public, anon;
grant execute on function public.aliado_importer_store_profile (uuid) to authenticated;

comment on function public.aliado_importer_store_profile (uuid) is
  'Ficha de tienda: sin RIF/tel/dirección/logo reales si catalog_publish_as_platform.';

-- ---------------------------------------------------------------------------
-- Vitrina pública compartida: sin coordenadas; nombre de marca plataforma
-- ---------------------------------------------------------------------------
create or replace function public._public_shared_custom_fields (p_fields jsonb)
returns jsonb
language sql
immutable
set search_path = public
as $$
  select case
    when jsonb_typeof(coalesce(p_fields -> '_aliado_visible_keys', 'null'::jsonb)) = 'array'
      and jsonb_array_length(coalesce(p_fields -> '_aliado_visible_keys', '[]'::jsonb)) > 0
    then (
      select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
        || jsonb_build_object(
          '_aliado_visible_keys',
          p_fields -> '_aliado_visible_keys'
        )
      from jsonb_each(coalesce(p_fields, '{}'::jsonb)) e
      where (p_fields -> '_aliado_visible_keys') ? e.key
        and e.key is distinct from '_source_supplier_name'
    )
    else '{}'::jsonb
  end;
$$;

create or replace function public._public_shared_product_json (
  p_product public.products,
  p_profile public.profiles
)
returns jsonb
language sql
stable
set search_path = public
as $$
  select jsonb_build_object(
    'id', p_product.id,
    'owner_id', p_product.owner_id,
    'name', p_product.name,
    'description', p_product.description,
    'compatibility', p_product.compatibility,
    'price_usd', p_product.price_usd,
    'sale_price_usd', p_product.sale_price_usd,
    'discount_rules', p_product.discount_rules,
    'stock', p_product.stock,
    'stock_reserved', p_product.stock_reserved,
    'min_order_qty', p_product.min_order_qty,
    'combined_minimum', p_product.combined_minimum,
    'image_url', p_product.image_url,
    'image_urls', p_product.image_urls,
    'sku', p_product.sku,
    'is_active', p_product.is_active,
    'category', p_product.category,
    'has_warranty', p_product.has_warranty,
    'custom_fields', public._public_shared_custom_fields (p_product.custom_fields),
    'profiles', jsonb_build_object(
      'business_name', case
        when coalesce(p_profile.catalog_publish_as_platform, false) then 'B2B Conecta'
        else p_profile.business_name
      end,
      'logo_storage_path', case
        when coalesce(p_profile.catalog_publish_as_platform, false) then null
        else p_profile.logo_storage_path
      end,
      'estado', p_profile.estado,
      'ciudad', p_profile.ciudad,
      'pago_solo_divisas', p_profile.pago_solo_divisas,
      'envio_tipo', p_profile.envio_tipo,
      'monto_minimo_envio_gratis', p_profile.monto_minimo_envio_gratis,
      'transportistas_habilitados', p_profile.transportistas_habilitados,
      'rating_avg_received_rolling100', p_profile.rating_avg_received_rolling100,
      'rating_count_received_rolling100', p_profile.rating_count_received_rolling100,
      'catalog_paid_orders_30d', p_profile.catalog_paid_orders_30d,
      'min_order_amount_ref', p_profile.min_order_amount_ref,
      'min_order_currency', p_profile.min_order_currency,
      'catalog_featured_until', p_profile.catalog_featured_until,
      'catalog_verified_at', p_profile.catalog_verified_at,
      'catalog_publish_as_platform', coalesce(p_profile.catalog_publish_as_platform, false)
    )
  );
$$;

-- ---------------------------------------------------------------------------
-- Favoritos aliado: sin coords; nombre público plataforma
-- ---------------------------------------------------------------------------
create or replace function public.list_aliado_product_favorites ()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;
  if not public._caller_is_aliado () then
    raise exception 'Solo la tienda minorista puede ver favoritos';
  end if;

  return coalesce(
    (
      select jsonb_agg (
        to_jsonb (p) - 'source_supplier_name'
          || jsonb_build_object(
            'custom_fields', public._public_shared_custom_fields (p.custom_fields),
            'profiles', jsonb_build_object(
              'business_name', case
                when coalesce(pr.catalog_publish_as_platform, false) then 'B2B Conecta'
                else pr.business_name
              end,
              'logo_storage_path', case
                when coalesce(pr.catalog_publish_as_platform, false) then null
                else pr.logo_storage_path
              end,
              'estado', pr.estado,
              'ciudad', pr.ciudad,
              'pago_solo_divisas', pr.pago_solo_divisas,
              'envio_tipo', pr.envio_tipo,
              'monto_minimo_envio_gratis', pr.monto_minimo_envio_gratis,
              'envio_gratis_todos', pr.envio_gratis_todos,
              'envio_gratis_estados', pr.envio_gratis_estados,
              'transportistas_habilitados', pr.transportistas_habilitados,
              'rating_avg_received_rolling100', pr.rating_avg_received_rolling100,
              'rating_count_received_rolling100', pr.rating_count_received_rolling100,
              'catalog_paid_orders_30d', pr.catalog_paid_orders_30d,
              'min_order_amount_ref', pr.min_order_amount_ref,
              'min_order_currency', pr.min_order_currency,
              'min_order_units', pr.min_order_units,
              'catalog_featured_until', pr.catalog_featured_until,
              'catalog_verified_at', pr.catalog_verified_at,
              'catalog_publish_as_platform', coalesce(pr.catalog_publish_as_platform, false),
              'source_supplier_segmentation', coalesce(pr.source_supplier_segmentation, false)
            )
          )
        order by f.created_at desc
      )
      from public.aliado_product_favorites f
      join public.products p on p.id = f.product_id
      left join public.profiles pr on pr.id = p.owner_id
      where f.user_id = v_uid
    ),
    '[]'::jsonb
  );
end;
$$;

revoke all on function public.list_aliado_product_favorites () from public;
grant execute on function public.list_aliado_product_favorites () to authenticated;

notify pgrst, 'reload schema';
