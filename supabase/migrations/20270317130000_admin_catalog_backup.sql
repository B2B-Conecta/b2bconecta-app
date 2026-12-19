-- Backups restore products onto supplier accounts already present in the target.
create function public.admin_catalog_backup_products(p_supplier_id uuid)
returns setof public.products
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public._assert_administrador();
  return query select p.* from public.products p
  join public.profiles s on s.id = p.owner_id
  where s.id = p_supplier_id and s.role = 'importador' and s.deactivated_at is null;
end;
$$;

create function public.admin_restore_catalog_backup(
  p_catalogs jsonb, p_dry_run boolean, p_bucket_url text
) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_catalog jsonb;
  v_source_id uuid;
  v_product jsonb;
  v_supplier uuid;
  v_suppliers uuid[];
  v_seen uuid[] := '{}';
  v_rif text;
  v_row public.products;
  v_existing public.products;
  v_photos jsonb;
  v_photo text;
  v_slot int;
  v_path text;
  v_urls jsonb;
  v_inserted int := 0;
  v_updated int := 0;
begin
  perform public._assert_administrador();
  if p_dry_run is null or jsonb_typeof(p_catalogs) is distinct from 'array' then
    raise exception 'Respaldo de catálogos inválido.';
  end if;
  if not p_dry_run then
    if coalesce(p_bucket_url, '') !~ '^https?://[a-zA-Z0-9.:-]+/storage/v1/object/public/product-images$' then
      raise exception 'Destino de fotos inválido.';
    end if;
    lock table public.products in share row exclusive mode;
    perform set_config('b2b.catalog_bulk', '1', true);
  end if;
  for v_catalog in select value from jsonb_array_elements(p_catalogs)
  loop
    v_rif := regexp_replace(upper(coalesce(v_catalog->>'rif', '')), '[^A-Z0-9]', '', 'g');
    v_source_id := (v_catalog->>'supplier_id')::uuid;
    select id into v_supplier from public.profiles
    where id = v_source_id and role = 'importador' and deactivated_at is null
      and (v_rif = '' or regexp_replace(upper(coalesce(rif, '')), '[^A-Z0-9]', '', 'g') = v_rif);
    if v_supplier is null and v_source_id is not null and v_rif <> ''
      and not exists (select 1 from public.profiles where id = v_source_id) then
      select array_agg(id) into v_suppliers from public.profiles
      where role = 'importador' and deactivated_at is null
        and regexp_replace(upper(coalesce(rif, '')), '[^A-Z0-9]', '', 'g') = v_rif;
      if cardinality(v_suppliers) = 1 then
        v_supplier := v_suppliers[1];
      end if;
    end if;
    if v_supplier is null or v_supplier = any(v_seen) then
      raise exception 'Proveedor inexistente, ambiguo o repetido (%).', v_catalog->>'business_name';
    end if;
    v_seen := array_append(v_seen, v_supplier);
    if jsonb_typeof(v_catalog->'products') is distinct from 'array' then
      raise exception 'Lista de productos inválida.';
    end if;
    if exists (
      select 1 from jsonb_array_elements(v_catalog->'products') p
      group by lower(btrim(p->>'sku')) having count(*) > 1
    ) then
      raise exception 'El proveedor tiene SKU repetidos (%).', v_catalog->>'business_name';
    end if;
    for v_product in select value from jsonb_array_elements(v_catalog->'products')
    loop
      v_row := jsonb_populate_record(null::public.products, v_product);
      v_row.sku := btrim(v_row.sku);
      if coalesce(v_row.sku, '') = '' or coalesce(btrim(v_row.name), '') = ''
        or v_row.price_usd is null or v_row.price_usd < 0 or v_row.price_usd::text = 'NaN'
        or v_row.stock is null or v_row.stock < 0
        or v_row.min_order_qty is null or v_row.min_order_qty < 1
        or v_row.is_active is null then
        raise exception 'Datos inválidos en el SKU %.', v_row.sku;
      end if;
      select * into v_existing from public.products
      where owner_id = v_supplier and lower(btrim(sku)) = lower(v_row.sku);
      if v_row.stock < coalesce(v_existing.stock_reserved, 0) then
        raise exception 'El stock del SKU % es menor que sus reservas actuales.', v_row.sku;
      end if;
      v_photos := v_product->'photos';
      if jsonb_typeof(v_photos) is distinct from 'array' or jsonb_array_length(v_photos) > 3 then
        raise exception 'Galería inválida en el SKU %.', v_row.sku;
      end if;
      v_urls := '[]'::jsonb;
      v_slot := 0;
      for v_photo in select value from jsonb_array_elements_text(v_photos)
      loop
        v_slot := v_slot + 1;
        if v_photo is null or v_photo !~ '^[a-f0-9]{64}\.(jpeg|png|webp)$' then
          raise exception 'Foto inválida en el SKU %.', v_row.sku;
        end if;
        if not p_dry_run then
          v_path := auth.uid()::text || '/catalog-restore/' || v_slot || '-' || v_photo;
          if not exists (select 1 from storage.objects where bucket_id = 'product-images' and name = v_path) then
            raise exception 'Falta una foto del SKU % en almacenamiento.', v_row.sku;
          end if;
          v_urls := v_urls || jsonb_build_array(p_bucket_url || '/' || v_path);
        end if;
      end loop;
      if v_existing.id is null then
        v_inserted := v_inserted + 1;
      else
        v_updated := v_updated + 1;
      end if;
      if p_dry_run then continue; end if;
      insert into public.products (
        owner_id, sku, name, category, price_usd, sale_price_usd, stock,
        min_order_qty, is_active, description, compatibility, has_warranty,
        custom_fields, discount_rules, source_supplier_name, parent_sku,
        variant_attribute_name, variant_attribute_value, variant_attributes, image_urls, image_url
      ) values (
        v_supplier, v_row.sku, v_row.name, v_row.category, v_row.price_usd, v_row.sale_price_usd,
        v_row.stock, v_row.min_order_qty, v_row.is_active, v_row.description,
        v_row.compatibility, coalesce(v_row.has_warranty, false), coalesce(v_row.custom_fields, '{}'::jsonb),
        v_row.discount_rules, v_row.source_supplier_name, v_row.parent_sku,
        v_row.variant_attribute_name, v_row.variant_attribute_value, v_row.variant_attributes,
        v_urls, v_urls->>0
      ) on conflict (owner_id, lower(btrim(sku))) where btrim(sku) <> '' do update set
        name = excluded.name, category = excluded.category, price_usd = excluded.price_usd,
        sale_price_usd = excluded.sale_price_usd, stock = excluded.stock,
        min_order_qty = excluded.min_order_qty, is_active = excluded.is_active,
        description = excluded.description, compatibility = excluded.compatibility,
        has_warranty = excluded.has_warranty, custom_fields = excluded.custom_fields,
        discount_rules = excluded.discount_rules, source_supplier_name = excluded.source_supplier_name,
        parent_sku = excluded.parent_sku, variant_attribute_name = excluded.variant_attribute_name,
        variant_attribute_value = excluded.variant_attribute_value, variant_attributes = excluded.variant_attributes,
        image_urls = excluded.image_urls, image_url = excluded.image_url;
    end loop;
  end loop;
  return jsonb_build_object('inserted', v_inserted, 'updated', v_updated);
end;
$$;

revoke all on function public.admin_catalog_backup_products(uuid) from public, anon;
revoke all on function public.admin_restore_catalog_backup(jsonb, boolean, text) from public, anon;
grant execute on function public.admin_catalog_backup_products(uuid) to authenticated;
grant execute on function public.admin_restore_catalog_backup(jsonb, boolean, text) to authenticated;
