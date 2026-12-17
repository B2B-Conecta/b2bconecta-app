-- El catálogo minorista muestra productos publicados con stock bajo o en cero.
-- La compra sigue exigiendo stock disponible y el mínimo del SKU.

create or replace function public.aliado_catalog_categories ()
returns table (category text)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public._assert_importer_store_viewer ();

  return query
  select distinct btrim(pr.category) as category
  from public.products pr
  where pr.is_active = true
    and nullif(btrim(pr.category), '') is not null
    and public._importer_store_is_public (pr.owner_id)
  order by 1;
end;
$$;

revoke all on function public.aliado_catalog_categories () from public, anon;
grant execute on function public.aliado_catalog_categories () to authenticated;

comment on function public.aliado_catalog_categories () is
  'Categorías distintas de products.category en el catálogo publicado, incluido stock bajo o en cero.';

create or replace function public.aliado_importer_store_categories (p_importador_id uuid)
returns table (category text)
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
  select distinct pr.category as category
  from public.products pr
  where pr.owner_id = p_importador_id
    and pr.is_active = true
    and nullif(btrim(pr.category), '') is not null
  order by 1;
end;
$$;

revoke all on function public.aliado_importer_store_categories (uuid) from public, anon;
grant execute on function public.aliado_importer_store_categories (uuid) to authenticated;

comment on function public.aliado_importer_store_categories (uuid) is
  'Categorías distintas de products.category del mayorista, incluidos publicados con stock bajo o en cero.';

create or replace function public.mc_notify_product_hidden_below_moq()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  v_min integer := case when new.minimum_group_id is null then new.min_order_qty else 1 end;
begin
  if new.owner_id is not null and old.stock_covers_min_order and not new.stock_covers_min_order then
    perform public.mc_insert_notification(
      new.owner_id,
      'Producto sin stock suficiente',
      format('«%s» tiene %s unidad(es) disponibles y necesita al menos %s para venderse. Sigue visible en el catálogo.',
        coalesce(nullif(btrim(new.name), ''), nullif(btrim(new.sku), ''), 'SKU'),
        greatest(new.stock - new.stock_reserved, 0), v_min),
      'inventario',
      new.id::text
    );
  end if;
  return new;
end;
$$;

notify pgrst, 'reload schema';
