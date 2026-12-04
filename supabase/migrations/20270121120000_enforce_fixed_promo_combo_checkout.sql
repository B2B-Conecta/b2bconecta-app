-- The campaign is the source of truth for the recipe and its fixed USD amount.
alter table public.transaction_requests add column if not exists promo_combo_id uuid;

create function b2b_private.validate_fixed_promo_combos(p_lines jsonb, p_currencies jsonb)
returns void language plpgsql set search_path = ''
as $$
declare
  v_combo uuid;
  v_campaign public.promo_campaigns%rowtype;
  v_lines jsonb;
  v_products integer;
  v_smallest bigint;
  v_largest bigint;
  v_valid boolean;
begin
  for v_combo in
    select distinct (line->>'combo_campaign_id')::uuid
    from jsonb_array_elements(p_lines) line
    where line->>'combo_campaign_id' is not null order by 1
  loop
    select * into v_campaign from public.promo_campaigns c
    where c.id = v_combo and c.action_type = 'open_combo' and c.is_active
      and c.sponsor_type = 'importador' and c.audience in ('aliado', 'ambos')
      and public.promo_campaign_is_live(c.starts_at, c.ends_at)
      and c.combo_price_usd > 0
    for share;
    if not found then
      raise exception 'El combo ya no está vigente. Vuelve a abrir la promoción.' using errcode = '23514', hint = 'FIXED_PROMO_COMBO';
    end if;

    if p_currencies->>v_campaign.importador_id::text is distinct from 'DIVISAS' then
      raise exception 'El combo requiere pagar en divisas a este proveedor.' using errcode = '23514', hint = 'FIXED_PROMO_COMBO';
    end if;

    select jsonb_agg(line) into v_lines from jsonb_array_elements(p_lines) line
    where (line->>'combo_campaign_id')::uuid = v_combo;

    if exists (select 1 from jsonb_array_elements(v_lines) line
      where line->>'combo_price_cents' is distinct from
        ((v_campaign.combo_price_usd * 100)::bigint)::text) then
      raise exception 'El precio del combo cambió. Vuelve a agregarlo desde la promoción.' using errcode = '23514', hint = 'FIXED_PROMO_COMBO';
    end if;

    with selected as (
      select (line->>'product_id')::uuid id, sum((line->>'cantidad')::integer) qty
      from jsonb_array_elements(v_lines) line group by 1
    ), checked as (
      select s.qty, (v_campaign.product_quantities->>s.id::text)::bigint units,
        coalesce(p.owner_id = v_campaign.importador_id and p.is_active, false) available
      from selected s left join public.products p on p.id = s.id
    )
    select count(*), min(qty / units), max(qty / units),
      bool_and(available and units is not null and qty >= units and qty % units = 0)
    into v_products, v_smallest, v_largest, v_valid from checked;
    if not coalesce(v_valid, false) or v_smallest <> v_largest
        or v_products <> cardinality(v_campaign.product_ids) then
      raise exception 'El combo cambió o está incompleto. Vuelve a abrir la promoción.' using errcode = '23514', hint = 'FIXED_PROMO_COMBO';
    end if;
  end loop;
end;
$$;

revoke all on function b2b_private.validate_fixed_promo_combos(jsonb,jsonb)
from public, anon, authenticated;

-- Allocate in cents so even indivisible prices add up to the advertised total.
create function b2b_private.fixed_promo_combo_line_total(
  p_recipe jsonb, p_price numeric, p_product_id uuid, p_quantity integer
)
returns numeric language sql immutable set search_path = ''
as $$
  with recipe as (
    select key::uuid id, value::bigint units from jsonb_each_text(p_recipe)
  ), weights as (
    select sum(units) all_units,
      sum(units) filter (where id = p_product_id) item_units,
      coalesce(sum(units) filter (where id < p_product_id), 0) preceding_units
    from recipe
  )
  select (floor(p_price * 100 * (preceding_units + item_units) / all_units)
          - floor(p_price * 100 * preceding_units / all_units))
         * (p_quantity::bigint / item_units::bigint) / 100
  from weights;
$$;

revoke all on function b2b_private.fixed_promo_combo_line_total(jsonb,numeric,uuid,integer)
from public, anon, authenticated;

-- Keep the current checkout's pricing, credit, delivery and stock behavior for
-- ordinary purchases. Fail the migration if any expected section has changed.
create function pg_temp.patch_fixed_combo(p_body text, p_old text, p_new text)
returns text language plpgsql as $$
begin
  if (length(p_body) - length(replace(p_body, p_old, ''))) <> length(p_old) then
    raise exception 'No se encontró una única sección de checkout: %', left(p_old, 110);
  end if;
  return replace(p_body, p_old, p_new);
end;
$$;

-- A test installation may have the earlier percentage-based combo prototype.
-- Only replace that prototype when there are no campaigns or orders to convert.
do $legacy$
declare
  v_core constant regprocedure :=
    'public.aliado_checkout_proveedores_v1(jsonb,boolean,text,text,jsonb,jsonb,jsonb,text,jsonb)';
  v_minimum constant regprocedure := 'public.mc_tr_enforce_min_order_qty()';
  v_combined constant regprocedure := 'b2b_private.enforce_checkout_combined_minimum()';
  v_body text;
begin
  if to_regprocedure('b2b_private.validate_checkout_promo_combos(jsonb)') is null then return; end if;

  lock table public.promo_campaigns, public.transaction_requests in share row exclusive mode;
  if exists (select 1 from public.promo_campaigns where combo_quantities <> '{}'::jsonb)
    or exists (select 1 from public.transaction_requests where promo_combo_id is not null) then
    raise exception 'Hay combos anteriores que requieren revisión antes de actualizar.';
  end if;

  v_body := replace(pg_get_functiondef(v_core), E'\r\n', E'\n');
  v_body := pg_temp.patch_fixed_combo(v_body,
    E'  perform b2b_private.validate_checkout_promo_combos(p_lines);\n\n', '');
  v_body := pg_temp.patch_fixed_combo(v_body,
$old$  for rec in
    select (elem->>'product_id')::uuid product_id,
      (elem->>'combo_campaign_id')::uuid combo_id,
      sum((elem->>'cantidad')::integer)::integer cantidad
    from jsonb_array_elements(p_lines) t(elem)
    group by 1, 2
    order by 1, 2 nulls first
  loop$old$,
$new$  for rec in
    with parsed as (
      select
        (elem ->> 'product_id')::uuid as product_id,
        (elem ->> 'cantidad')::integer as cantidad
      from jsonb_array_elements (p_lines) as t (elem)
    ),
    agg as (
      select product_id, sum(cantidad)::integer as cantidad
      from parsed
      group by product_id
    )
    select * from agg
  loop$new$);
  v_body := pg_temp.patch_fixed_combo(v_body,
$old$    if rec.combo_id is not null then
      select c.id, public.promo_effective_product_discount_percent(
        c.product_discount_percents, rec.product_id, c.discount_percent)
        into v_promo_id, v_promo_pct
      from public.promo_campaigns c where c.id = rec.combo_id;
      v_discount := coalesce(v_discount, '{}'::jsonb) - 'volume_tiers';
    else
$old$, '');
  v_body := pg_temp.patch_fixed_combo(v_body,
    E'    end if;\n\n    v_vol_pct := public.motoconecta_product_volume_discount_pct (',
    '    v_vol_pct := public.motoconecta_product_volume_discount_pct (');
  v_body := pg_temp.patch_fixed_combo(v_body, E'      promo_combo_id,\n', '');
  v_body := pg_temp.patch_fixed_combo(v_body, E'      rec.combo_id,\n', '');
  execute v_body;

  execute pg_temp.patch_fixed_combo(replace(pg_get_functiondef(v_minimum), E'\r\n', E'\n'),
$old$  if new.promo_combo_id is not null then
    if new.checkout_group_id is null or new.cantidad < 1 then
      raise exception 'Una línea de combo requiere el pedido completo.' using errcode = '23514';
    end if;
    return new;
  end if;
$old$, '');
  v_body := replace(pg_get_functiondef(v_combined), E'\r\n', E'\n');
  v_body := pg_temp.patch_fixed_combo(v_body,
    E'  if new.promo_combo_id is not null then return null; end if;\n', '');
  v_body := pg_temp.patch_fixed_combo(v_body, ' and tr.promo_combo_id is null;', ';');
  execute v_body;
  drop trigger tr_checkout_promo_combo on public.transaction_requests;
  revoke execute on function public.importador_configurar_combo(uuid,jsonb) from authenticated;
end;
$legacy$;

do $migration$
declare
  v_core constant regprocedure :=
    'public.aliado_checkout_proveedores_v1(jsonb,boolean,text,text,jsonb,jsonb,jsonb,text,jsonb)';
  v_body text := replace(pg_get_functiondef(v_core), E'\r\n', E'\n');
  v_agg constant text := $original$
  for rec in
    with parsed as (
      select
        (elem ->> 'product_id')::uuid as product_id,
        (elem ->> 'cantidad')::integer as cantidad
      from jsonb_array_elements (p_lines) as t (elem)
    ),
    agg as (
      select product_id, sum(cantidad)::integer as cantidad
      from parsed
      group by product_id
    )
    select * from agg
  loop$original$;
  v_first integer;
  v_second integer;
begin
  v_first := position(v_agg in v_body);
  if v_first = 0 then raise exception 'Falta la validación de stock del checkout.'; end if;
  v_second := position(v_agg in substring(v_body from v_first + length(v_agg)));
  if v_second = 0 then raise exception 'Falta el cálculo de partidas del checkout.'; end if;
  v_body := overlay(v_body placing $new$
  for rec in
    select (elem->>'product_id')::uuid product_id,
      (elem->>'combo_campaign_id')::uuid combo_id,
      sum((elem->>'cantidad')::integer)::integer cantidad
    from jsonb_array_elements(p_lines) t(elem)
    group by 1, 2
    order by 1, 2 nulls first
  loop$new$
    from v_first + length(v_agg) + v_second - 1 for length(v_agg));
  v_body := overlay(v_body placing
    replace(v_agg, 'select * from agg', 'select * from agg order by product_id')
    from v_first for length(v_agg));

  -- Acquire recipe locks before product locks. An edit or expired quote cannot
  -- change the price between validation and insertion.
  v_body := overlay(v_body placing $new$
  if exists (select 1 from jsonb_array_elements(p_lines) line
      where coalesce((line->>'cantidad')::integer, 0) < 1) then
    raise exception 'Cantidad inválida en el carrito.' using errcode = '22023';
  end if;
  perform b2b_private.validate_fixed_promo_combos(p_lines, p_moneda_by_importador);
$new$ from v_first for 0);

  v_body := pg_temp.patch_fixed_combo(v_body,
    '  v_promo_id uuid;', E'  v_promo_id uuid;\n  v_combo public.promo_campaigns%rowtype;');

  v_body := pg_temp.patch_fixed_combo(v_body,
    '    v_preferred := null;',
    $new$    if rec.combo_id is not null then
      select * into strict v_combo from public.promo_campaigns where id = rec.combo_id;
      if v_combo.importador_id is distinct from v_owner then
        raise exception 'Un producto del combo cambió de proveedor.' using errcode = '23514', hint = 'FIXED_PROMO_COMBO';
      end if;
      v_promo_id := rec.combo_id;
      v_line_total := b2b_private.fixed_promo_combo_line_total(
        v_combo.product_quantities, v_combo.combo_price_usd, rec.product_id, rec.cantidad);
      v_unit := v_line_total / rec.cantidad;
      v_unit_ref := v_unit;
      v_unit_usd := v_unit;
      v_discount_snap := jsonb_build_object(
        'checkout_pricing_version', 1,
        'checkout_payment_currency', v_moneda,
        'checkout_ref_unit', v_unit,
        'checkout_usd_unit', v_unit,
        'promo_combo_price_usd', v_combo.combo_price_usd,
        'checkout_combo_line_usd', v_line_total);
    else
    v_preferred := null;$new$);

  v_body := pg_temp.patch_fixed_combo(v_body,
    E'        and c.ends_at >= now();',
    E'        and c.ends_at >= now()\n        and c.action_type <> ''open_combo'';');
  v_body := pg_temp.patch_fixed_combo(v_body,
    '    v_comm_rate := public.motoconecta_commission_rate_for_importador (v_owner);',
    E'    end if;\n    v_comm_rate := public.motoconecta_commission_rate_for_importador (v_owner);');
  v_body := pg_temp.patch_fixed_combo(v_body, E'      promo_campaign_id,\n',
    E'      promo_campaign_id,\n      promo_combo_id,\n');
  v_body := pg_temp.patch_fixed_combo(v_body, E'      v_promo_id,\n',
    E'      v_promo_id,\n      rec.combo_id,\n');
  v_body := pg_temp.patch_fixed_combo(v_body,
    E'      round(v_unit_ref*rec.cantidad,2),\n      case when v_tasa>0 then round(v_unit_ref*rec.cantidad*v_tasa,2) else null end',
    E'      case when rec.combo_id is not null then v_line_total else round(v_unit_ref*rec.cantidad,2) end,\n'
    || E'      case when v_tasa>0 then round((case when rec.combo_id is not null then v_line_total else v_unit_ref*rec.cantidad end)*v_tasa,2) else null end');
  v_body := replace(v_body, '(tr.discount_rules->>''checkout_ref_unit'')::numeric*tr.cantidad',
    'coalesce((tr.discount_rules->>''checkout_combo_line_usd'')::numeric, (tr.discount_rules->>''checkout_ref_unit'')::numeric*tr.cantidad)');
  execute v_body;

  execute pg_temp.patch_fixed_combo(replace(pg_get_functiondef('public.mc_tr_enforce_min_order_qty()'::regprocedure), E'\r\n', E'\n'),
    E'begin\n  select case',
    E'begin\n  if new.promo_combo_id is not null then return new; end if;\n  select case');

  v_body := replace(pg_get_functiondef('b2b_private.enforce_checkout_combined_minimum()'::regprocedure), E'\r\n', E'\n');
  v_body := pg_temp.patch_fixed_combo(v_body, E'begin\n  select g.*',
    E'begin\n  if new.promo_combo_id is not null then return null; end if;\n  select g.*');
  v_body := pg_temp.patch_fixed_combo(v_body,
    'and tr.importador_id = v_group.owner_id and p.minimum_group_id = v_group.id;',
    'and tr.importador_id = v_group.owner_id and p.minimum_group_id = v_group.id and tr.promo_combo_id is null;');
  execute v_body;
end;
$migration$;

-- The ID is set by checkout's definer. Direct API writes cannot use it to
-- bypass individual minimums. Existing staff operations may still change state.
create function b2b_private.guard_fixed_promo_combo_line()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.promo_combo_id is not null
       and (current_user in ('anon', 'authenticated') or new.checkout_group_id is null) then
      raise exception 'Los combos deben confirmarse desde la bolsa.' using errcode = '23514';
    end if;
  elsif new.promo_combo_id is distinct from old.promo_combo_id
      or (old.promo_combo_id is not null and
        (new.product_id is distinct from old.product_id or new.cantidad is distinct from old.cantidad)) then
    raise exception 'Las cantidades de un combo se gestionan como conjunto.' using errcode = '23514';
  end if;
  return new;
end;
$$;
revoke all on function b2b_private.guard_fixed_promo_combo_line() from public, anon, authenticated;
create trigger tr_guard_fixed_promo_combo_line
before insert or update of promo_combo_id, product_id, cantidad on public.transaction_requests
for each row execute function b2b_private.guard_fixed_promo_combo_line();

-- Calling a distinct endpoint prevents a client from submitting a fixed price
-- to a server that has not installed the combo pricing rules yet.
create function public.aliado_checkout_confirmar_combo_v1(
  p_request_id uuid, p_lines jsonb, p_destino_entrega_usa_perfil boolean,
  p_destino_entrega_texto text, p_destino_entrega_maps_url text,
  p_promo_by_importador jsonb, p_carriers_by_importador jsonb,
  p_apply_credit_by_importador jsonb, p_moneda_by_importador jsonb,
  p_delivery_by_importador jsonb, p_saved_address_id uuid
) returns text language sql set search_path = '' as $$
  select public.aliado_checkout_confirmar_v2(
    p_request_id, p_lines, p_destino_entrega_usa_perfil, p_destino_entrega_texto,
    p_destino_entrega_maps_url, p_promo_by_importador, p_carriers_by_importador,
    p_apply_credit_by_importador, p_moneda_by_importador, p_delivery_by_importador,
    p_saved_address_id
  );
$$;

revoke all on function public.aliado_checkout_confirmar_combo_v1(
  uuid,jsonb,boolean,text,text,jsonb,jsonb,jsonb,jsonb,jsonb,uuid
) from public, anon;
grant execute on function public.aliado_checkout_confirmar_combo_v1(
  uuid,jsonb,boolean,text,text,jsonb,jsonb,jsonb,jsonb,jsonb,uuid
) to authenticated;

notify pgrst, 'reload schema';
