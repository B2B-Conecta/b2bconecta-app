-- Catálogo bajo marca B2B Conecta + trazabilidad interna del proveedor tercero.
-- profiles: permisos admin por mayorista.
-- products: origen interno (source_supplier_name) sin exponerse al minorista.

alter table public.profiles
  add column if not exists catalog_publish_as_platform boolean not null default false;

alter table public.profiles
  add column if not exists source_supplier_segmentation boolean not null default false;

comment on column public.profiles.catalog_publish_as_platform is
  'Admin: publica el catálogo del mayorista bajo el nombre comercial B2B Conecta (cara minorista).';

comment on column public.profiles.source_supplier_segmentation is
  'Admin: habilita segmentar por proveedor tercero origen en carga masiva, inventario y ajustes de pedido.';

alter table public.products
  add column if not exists source_supplier_name text;

comment on column public.products.source_supplier_name is
  'Proveedor tercero origen (uso interno Admin/gestión). No se muestra al minorista.';

create index if not exists products_owner_source_supplier_name_idx
  on public.products (owner_id, lower(btrim(source_supplier_name)))
  where source_supplier_name is not null
    and length(btrim(source_supplier_name)) > 0;

-- Sincroniza el origen desde custom_fields reservado en carga masiva flexible.
create or replace function public.mc_sync_product_source_supplier ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_from_cf text;
begin
  if new.custom_fields is not null
     and jsonb_typeof(new.custom_fields) = 'object'
     and new.custom_fields ? '_source_supplier_name' then
    v_from_cf := nullif(btrim(new.custom_fields ->> '_source_supplier_name'), '');
    new.source_supplier_name := v_from_cf;
  end if;

  if new.source_supplier_name is not null then
    new.source_supplier_name := nullif(btrim(new.source_supplier_name), '');
  end if;

  return new;
end;
$$;

drop trigger if exists mc_tr_sync_product_source_supplier on public.products;

create trigger mc_tr_sync_product_source_supplier
before insert or update of custom_fields, source_supplier_name
on public.products
for each row
execute function public.mc_sync_product_source_supplier ();

create or replace function public.admin_set_importer_platform_catalog_permissions (
  p_importador_id uuid,
  p_publish_as_platform boolean,
  p_source_segmentation boolean
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_publish boolean := coalesce(p_publish_as_platform, false);
  v_segment boolean := coalesce(p_source_segmentation, false);
begin
  perform public._assert_administrador ();

  if p_importador_id is null then
    raise exception 'Perfil requerido' using errcode = '22023';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = p_importador_id
      and p.role = 'importador'
      and p.deactivated_at is null
  ) then
    raise exception 'Mayorista no válido' using errcode = 'P0002';
  end if;

  update public.profiles
  set
    catalog_publish_as_platform = v_publish,
    source_supplier_segmentation = v_segment
  where id = p_importador_id;

  return jsonb_build_object(
    'catalog_publish_as_platform', v_publish,
    'source_supplier_segmentation', v_segment
  );
end;
$$;

comment on function public.admin_set_importer_platform_catalog_permissions (uuid, boolean, boolean) is
  'Admin: publicar catálogo como B2B Conecta y/o segmentar por proveedor tercero origen.';

grant execute on function public.admin_set_importer_platform_catalog_permissions (uuid, boolean, boolean)
  to authenticated;

-- Ficha pública del mayorista: flag para displaySupplier = B2B Conecta.
drop function if exists public.aliado_importer_store_profile (uuid);

create function public.aliado_importer_store_profile (p_importador_id uuid)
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
    p.business_name,
    p.rif,
    p.phone,
    p.estado,
    p.ciudad,
    p.direccion,
    p.fiscal_maps_url,
    p.logo_storage_path,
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
  'Tienda minorista: ficha pública del mayorista (incl. publicar como B2B Conecta).';

notify pgrst, 'reload schema';
