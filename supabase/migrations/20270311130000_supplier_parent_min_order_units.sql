-- Mínimo padre por proveedor: las líneas pueden ir desde 1 unidad cuando
-- el proveedor define min_order_units, el producto está en un grupo combinado
-- en checkout, o el stock disponible no cubre el MOQ del SKU.
-- También se exige el mínimo de unidades del proveedor al cerrar el checkout.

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
    pf.min_order_units
  into v_min, v_name, v_group_id, v_owner, v_stock, v_product_moq, v_supplier_units
  from public.products p
  left join public.product_minimum_groups g
    on g.id = p.minimum_group_id and g.owner_id = p.owner_id
  left join public.profiles pf on pf.id = p.owner_id
  where p.id = new.product_id;

  if v_group_id is not null and new.importador_id is distinct from v_owner then
    raise exception 'El producto no corresponde al proveedor del pedido.'
      using errcode = '23514';
  end if;

  -- Piso de línea: 1 si aplica mínimo padre, grupo en checkout o remanente.
  if v_group_id is not null and new.checkout_group_id is not null then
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
  'MOQ por línea. Con mínimo padre del proveedor, grupo combinado en checkout '
  'o stock bajo el MOQ del SKU, el piso de la línea es 1.';

-- Acumulado de unidades por proveedor al confirmar el checkout.
create or replace function b2b_private.enforce_checkout_supplier_min_units()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_minimum integer;
  v_units bigint;
begin
  if new.checkout_group_id is null or new.promo_combo_id is not null then
    return null;
  end if;

  select pf.min_order_units
    into v_minimum
  from public.profiles pf
  where pf.id = new.importador_id;

  if v_minimum is null or v_minimum < 1 then
    return null;
  end if;

  select coalesce(sum(tr.cantidad), 0)
    into v_units
  from public.transaction_requests tr
  where tr.checkout_group_id = new.checkout_group_id
    and tr.aliado_id = new.aliado_id
    and tr.importador_id = new.importador_id
    and tr.promo_combo_id is null;

  if v_units < v_minimum then
    raise exception
      'Faltan % unidades para el mínimo del proveedor.',
      v_minimum - v_units
      using errcode = '23514';
  end if;
  return null;
end;
$$;

revoke all on function b2b_private.enforce_checkout_supplier_min_units()
  from public, anon, authenticated;

drop trigger if exists tr_checkout_supplier_min_units
  on public.transaction_requests;

create constraint trigger tr_checkout_supplier_min_units
after insert on public.transaction_requests
deferrable initially deferred
for each row
when (new.checkout_group_id is not null)
execute function b2b_private.enforce_checkout_supplier_min_units();

notify pgrst, 'reload schema';
