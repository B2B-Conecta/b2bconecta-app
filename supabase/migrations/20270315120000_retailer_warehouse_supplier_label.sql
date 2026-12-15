-- Minorista: cara pública del proveedor = «Almacén [Estado]».
-- Sin nombre comercial, RIF, teléfono, dirección, ciudad ni logo reales.

create or replace function public.aliado_supplier_directory(
  p_query text default '', p_filter text default 'all',
  p_estado text default null, p_category text default null,
  p_limit integer default 40, p_offset integer default 0
) returns jsonb
language plpgsql stable security invoker set search_path = ''
as $$
declare
  v_query text := pg_catalog.translate(pg_catalog.lower(pg_catalog.left(pg_catalog.btrim(coalesce(p_query, '')), 120)), 'áéíóúüñ', 'aeiouun');
  v_result jsonb;
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles me where me.id = auth.uid()
      and me.role in ('aliado', 'administrador')
  ) then
    raise exception 'Acceso no permitido' using errcode = '42501';
  end if;
  if p_filter is null or p_filter not in ('all', 'purchased', 'rated') then
    raise exception 'Filtro de proveedores inválido' using errcode = '22023';
  end if;

  with stores as materialized (
    select p.id, p.business_name, p.estado, p.ciudad, p.logo_storage_path,
      p.rating_avg_received_rolling100, p.rating_count_received_rolling100,
      p.catalog_verified_at, p.catalog_featured_until,
      coalesce(p.catalog_publish_as_platform, false) as catalog_publish_as_platform,
      case
        when nullif(pg_catalog.btrim(p.estado), '') is not null
          then 'Almacén ' || pg_catalog.btrim(p.estado)
        else 'Almacén'::text
      end as display_name,
      coalesce((select pg_catalog.array_agg(distinct pg_catalog.btrim(x.category) order by pg_catalog.btrim(x.category))
        from public.products x where x.owner_id = p.id and x.is_active
        and nullif(pg_catalog.btrim(x.category), '') is not null), array[]::text[]) as categories,
      exists (select 1 from public.transaction_requests t
        where t.aliado_id = auth.uid() and t.importador_id = p.id
          and not coalesce(t.cancelado_por_aliado, false)
          and t.status not in ('rechazado', 'cancelado')
          and (t.status in ('aprobado_admin', 'en_preparacion', 'pedido_listo', 'en_transito', 'enviado', 'entregado')
               or t.pago_aprobado_at is not null)) as purchased
    from public.profiles p
    where p.role = 'importador' and p.deactivated_at is null
      and coalesce(nullif(pg_catalog.btrim(p.account_access_status), ''), 'active') = 'active'
      and exists (select 1 from public.products x where x.owner_id = p.id and x.is_active)
  ), matched as (
    select s.* from stores s
    where (p_filter <> 'purchased' or s.purchased)
      and (p_filter <> 'rated' or (s.rating_count_received_rolling100 > 0 and s.rating_avg_received_rolling100 is not null))
      and (nullif(p_estado, '') is null or s.estado = p_estado)
      and (nullif(p_category, '') is null or p_category = any(s.categories))
      and (v_query = '' or pg_catalog.strpos(pg_catalog.translate(pg_catalog.lower(pg_catalog.concat_ws(' ', s.display_name, s.estado)), 'áéíóúüñ', 'aeiouun'), v_query) > 0
        or exists (select 1 from public.products x where x.owner_id = s.id and x.is_active
          and (pg_catalog.strpos(pg_catalog.translate(pg_catalog.lower(pg_catalog.concat_ws(' ', x.name, x.sku, x.description, x.category)), 'áéíóúüñ', 'aeiouun'), v_query) > 0
            or exists (select 1 from pg_catalog.jsonb_each_text(case when pg_catalog.jsonb_typeof(x.custom_fields) = 'object' then x.custom_fields else '{}'::jsonb end) brand
              where brand.key in ('marca', 'brand', 'col_marca', 'col_brand', 'marca_proveedor')
                and (case when pg_catalog.jsonb_typeof(x.custom_fields -> '_aliado_visible_keys') = 'array' then x.custom_fields -> '_aliado_visible_keys' else '[]'::jsonb end) ? brand.key
                and pg_catalog.strpos(pg_catalog.translate(pg_catalog.lower(brand.value), 'áéíóúüñ', 'aeiouun'), v_query) > 0))))
  ), page as (
    select m.id, m.display_name as business_name, m.estado,
      null::text as ciudad,
      null::text as logo_storage_path,
      m.rating_avg_received_rolling100, m.rating_count_received_rolling100,
      m.catalog_verified_at, m.catalog_featured_until,
      m.catalog_publish_as_platform, m.categories, m.purchased
    from matched m
    order by case when p_filter = 'all' then m.purchased end desc nulls last,
      case when p_filter = 'rated' then m.rating_avg_received_rolling100 end desc nulls last,
      case when p_filter = 'rated' then m.rating_count_received_rolling100 end desc nulls last,
      pg_catalog.lower(coalesce(m.display_name, '')), m.id
    limit greatest(1, least(coalesce(p_limit, 40), 100)) offset greatest(coalesce(p_offset, 0), 0)
  )
  select pg_catalog.jsonb_build_object(
    'items', coalesce((select pg_catalog.jsonb_agg(pg_catalog.to_jsonb(page)) from page), '[]'::jsonb),
    'total', (select count(*) from matched),
    'states', coalesce((select pg_catalog.jsonb_agg(e order by e) from (select distinct estado e from stores where nullif(pg_catalog.btrim(estado), '') is not null) a), '[]'::jsonb),
    'categories', coalesce((select pg_catalog.jsonb_agg(c order by c) from (select distinct pg_catalog.unnest(categories) c from stores) a), '[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$$;

comment on function public.aliado_supplier_directory(text,text,text,text,integer,integer) is
  'Directorio paginado; business_name = Almacén [Estado] para el minorista.';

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
      when nullif(btrim(p.estado), '') is not null then 'Almacén ' || btrim(p.estado)
      else 'Almacén'::text
    end,
    null::text,
    null::text,
    p.estado,
    null::text,
    null::text,
    null::text,
    null::text,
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

comment on function public.aliado_importer_store_profile (uuid) is
  'Ficha de tienda para minorista: Almacén [Estado], sin RIF/tel/dirección/logo.';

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
    'custom_fields', public._public_shared_custom_fields(p_product.custom_fields),
    'profiles', jsonb_build_object(
      'business_name', case
        when nullif(btrim(p_profile.estado), '') is not null
          then 'Almacén ' || btrim(p_profile.estado)
        else 'Almacén'
      end,
      'logo_storage_path', null,
      'estado', p_profile.estado,
      'ciudad', null,
      'latitude', null,
      'longitude', null,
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

create or replace function public.public_shared_store (p_importador_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_profile public.profiles;
  v_products jsonb;
  v_name text;
begin
  select pf.*
    into v_profile
  from public.profiles pf
  where pf.id = p_importador_id
    and pf.role = 'importador';

  if v_profile.id is null then
    return null;
  end if;

  select coalesce(jsonb_agg(item.payload), '[]'::jsonb)
    into v_products
  from (
    select public._public_shared_product_json(pr, v_profile) as payload
    from public.products pr
    where pr.owner_id = v_profile.id
      and pr.is_active = true
    order by pr.name
    limit 40
  ) item;

  v_name := case
    when nullif(btrim(v_profile.estado), '') is not null
      then 'Almacén ' || btrim(v_profile.estado)
    else 'Almacén'
  end;

  return jsonb_build_object(
    'business_name', v_name,
    'logo_storage_path', null,
    'estado', v_profile.estado,
    'ciudad', null,
    'catalog_publish_as_platform', coalesce(v_profile.catalog_publish_as_platform, false),
    'products', v_products
  );
end;
$$;

comment on function public.public_shared_store (uuid) is
  'Vitrina pública: Almacén [Estado], sin identidad comercial del proveedor.';

notify pgrst, 'reload schema';
