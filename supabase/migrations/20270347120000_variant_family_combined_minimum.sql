-- Mínimo combinado para familias de variantes (`products.parent_sku`) sin
-- `minimum_group_id` explícito.
--
-- Regla:
-- 1. Si un producto pertenece a una familia con >= 2 variantes activas del
--    mismo proveedor (`owner_id`, `lower(btrim(parent_sku))`) y sin
--    `minimum_group_id`, el piso por línea en checkout es 1 unidad (cada SKU
--    conserva su cantidad y se valida contra su propio stock).
-- 2. Al cerrar el checkout (`DEFERRABLE INITIALLY DEFERRED`), se valida que
--    la suma de cantidades de esa familia en el carrito alcance el mínimo
--    compartido (`max(min_order_qty)` de las variantes activas de la familia),
--    siempre que no rija un mínimo padre del proveedor (`min_order_units`) y
--    exista stock conjunto suficiente.
-- 3. Productos sin `parent_sku` (o con una sola variante activa) y sin grupo
--    combinado mantienen intacto su `min_order_qty` individual.
-- 4. No modifica datos existentes.

create or replace function public.mc_tr_enforce_min_order_qty()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_min integer;
  v_name text;
  v_group_id uuid;
  v_owner uuid;
  v_stock integer;
  v_product_moq integer;
  v_supplier_units integer;
  v_parent_sku text;
  v_has_variant_family boolean := false;
begin
  if new.promo_combo_id is not null then
    return new;
  end if;

  select
    case
      when g.id is null then greatest(coalesce(p.min_order_qty, 1), 1)
      when new.checkout_group_id is null then g.minimum_units
      else 1
    end,
    coalesce(g.name, p.name),
    g.id,
    p.owner_id,
    greatest(p.stock - coalesce(p.stock_reserved, 0), 0),
    greatest(coalesce(p.min_order_qty, 1), 1),
    pf.min_order_units,
    nullif(lower(btrim(coalesce(p.parent_sku, ''))), '')
  into v_min, v_name, v_group_id, v_owner, v_stock, v_product_moq,
       v_supplier_units, v_parent_sku
  from public.products p
  left join public.product_minimum_groups g
    on g.id = p.minimum_group_id and g.owner_id = p.owner_id
  left join public.profiles pf on pf.id = p.owner_id
  where p.id = new.product_id;

  if v_group_id is not null and new.importador_id is distinct from v_owner then
    raise exception 'El producto no corresponde al proveedor del pedido.'
      using errcode = '23514';
  end if;

  if v_group_id is null
     and v_parent_sku is not null
     and new.checkout_group_id is not null then
    select count(*) >= 2
      into v_has_variant_family
    from public.products p2
    where p2.owner_id = v_owner
      and p2.minimum_group_id is null
      and p2.is_active = true
      and lower(btrim(coalesce(p2.parent_sku, ''))) = v_parent_sku;
  end if;

  -- Piso de línea: 1 si aplica mínimo padre, grupo o familia de variantes en
  -- checkout, o remanente bajo el MOQ del SKU.
  if v_group_id is not null and new.checkout_group_id is not null then
    v_min := 1;
  elsif v_has_variant_family then
    v_min := 1;
  elsif v_supplier_units is not null and v_supplier_units >= 1 then
    v_min := 1;
  elsif v_stock > 0 and v_stock < v_product_moq then
    v_min := 1;
  elsif v_group_id is null then
    v_min := v_product_moq;
  end if;

  if new.cantidad < v_min then
    raise exception 'Cantidad mínima de pedido para «%» es % unidad(es).',
      v_name, v_min;
  end if;
  return new;
end;
$$;

comment on function public.mc_tr_enforce_min_order_qty() is
  'MOQ por línea. Con mínimo padre del proveedor, grupo combinado o familia '
  'de variantes (parent_sku) en checkout, o stock bajo el MOQ del SKU, el piso '
  'de la línea es 1 y el acumulado se valida al cierre.';

create or replace function b2b_private.enforce_checkout_combined_minimum()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_group public.product_minimum_groups%rowtype;
  v_units bigint;
  v_owner uuid;
  v_name text;
  v_parent_sku text;
  v_supplier_units integer;
  v_family_count integer;
  v_family_min integer;
  v_family_stock bigint;
begin
  if new.promo_combo_id is not null then
    return null;
  end if;

  -- 1) Grupo combinado explícito (`product_minimum_groups`).
  select g.*
    into v_group
  from public.products p
  join public.product_minimum_groups g
    on g.id = p.minimum_group_id and g.owner_id = p.owner_id
  where p.id = new.product_id
    and p.owner_id = new.importador_id;

  if found then
    select coalesce(sum(tr.cantidad), 0)
      into v_units
    from public.transaction_requests tr
    join public.products p
      on p.id = tr.product_id and p.owner_id = tr.importador_id
    where tr.checkout_group_id = new.checkout_group_id
      and tr.aliado_id = new.aliado_id
      and tr.importador_id = v_group.owner_id
      and p.minimum_group_id = v_group.id
      and tr.promo_combo_id is null;

    if v_units < v_group.minimum_units then
      raise exception 'El mínimo combinado de «%» es % unidades. Llevas %.',
        v_group.name, v_group.minimum_units, v_units
        using errcode = '23514';
    end if;
    return null;
  end if;

  -- 2) Familia de variantes por catálogo (`owner_id`, `parent_sku`) sin grupo explícito.
  select
    p.owner_id,
    p.name,
    nullif(lower(btrim(coalesce(p.parent_sku, ''))), ''),
    pf.min_order_units
  into v_owner, v_name, v_parent_sku, v_supplier_units
  from public.products p
  left join public.profiles pf on pf.id = p.owner_id
  where p.id = new.product_id
    and p.owner_id = new.importador_id
    and p.minimum_group_id is null;

  if not found or v_parent_sku is null then
    return null;
  end if;

  -- Si el proveedor define mínimo padre en unidades, manda ese mínimo agregado.
  if v_supplier_units is not null and v_supplier_units >= 1 then
    return null;
  end if;

  select
    count(*)::integer,
    max(greatest(coalesce(p2.min_order_qty, 1), 1))::integer,
    coalesce(sum(greatest(p2.stock - coalesce(p2.stock_reserved, 0), 0)), 0)
  into v_family_count, v_family_min, v_family_stock
  from public.products p2
  where p2.owner_id = v_owner
    and p2.minimum_group_id is null
    and p2.is_active = true
    and lower(btrim(coalesce(p2.parent_sku, ''))) = v_parent_sku;

  if v_family_count < 2 or coalesce(v_family_min, 1) < 2 then
    return null;
  end if;

  select coalesce(sum(tr.cantidad), 0)
    into v_units
  from public.transaction_requests tr
  join public.products p
    on p.id = tr.product_id and p.owner_id = tr.importador_id
  where tr.checkout_group_id = new.checkout_group_id
    and tr.aliado_id = new.aliado_id
    and tr.importador_id = v_owner
    and p.minimum_group_id is null
    and lower(btrim(coalesce(p.parent_sku, ''))) = v_parent_sku
    and tr.promo_combo_id is null;

  -- No bloquear remanentes si el stock disponible total de la familia + lo ya reservado en este checkout no alcanza el mínimo.
  if (v_family_stock + v_units) < v_family_min then
    return null;
  end if;

  if v_units < v_family_min then
    raise exception 'El mínimo combinado de «%» es % unidades. Llevas %.',
      v_name, v_family_min, v_units
      using errcode = '23514';
  end if;

  return null;
end;
$$;

revoke all on function b2b_private.enforce_checkout_combined_minimum() from public, anon, authenticated;
