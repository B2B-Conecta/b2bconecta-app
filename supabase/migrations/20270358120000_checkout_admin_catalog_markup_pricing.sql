-- =============================================================================
-- Admin Catalog Publication Markup — End-to-End Purchase Flow Enforcement
-- =============================================================================
-- Ensures the Admin-managed catalog publication percentage (supplier override
-- or global default in app_global_config('catalog_publish_markup_pct')) is
-- applied consistently and authoritatively server-side across:
--   1. Retailer catalog visibility via SECURITY DEFINER computed columns
--      public.published_price_usd(products) and public.published_sale_price_usd(products)
--      (without exposing sensitive profiles.platform_catalog_markup_pct).
--   2. Server-side checkout pricing in aliado_checkout_proveedores_v1
--      (used by aliado_checkout_confirmar_v2 and aliado_checkout_confirmar_combo_v1)
--      and aliado_checkout_multi_importador_moneda, rejecting client-manipulated
--      amounts/prices with errcode 22023 / hint PRICE_MISMATCH.
--   3. Immutable order snapshots on transaction_requests
--      (catalog_markup_pct_snapshot, precio_publicado_unitario, and discount_rules)
--      while preserving products.price_usd and precio_unitario_proveedor as
--      supplier base price.
--   4. Cart minimum order validation (mc_assert_cart_min_order_amounts) and
--      catalog adjustment/substitution quotes (order_proposal_quote +
--      aliado_respond_catalog_adjustment).
--   5. Bulk import defense-in-depth stripping synthetic pricing keys from
--      custom_fields / discount_rules.
-- =============================================================================

-- 1. Authoritative effective catalog markup resolver (override > global > 0)
create or replace function public.effective_catalog_markup_pct (
  p_importador_id uuid
)
returns numeric
language sql
stable
security definer
set search_path = public
set row_security = off
as $$
  select round(
    greatest(
      0::numeric,
      least(
        500::numeric,
        coalesce(
          (
            select p.platform_catalog_markup_override_pct
            from public.profiles p
            where p.id = p_importador_id
          ),
          (
            select c.value_numeric
            from public.app_global_config c
            where c.key = 'catalog_publish_markup_pct'
          ),
          0::numeric
        )
      )
    ),
    2
  );
$$;

revoke all on function public.effective_catalog_markup_pct (uuid) from public;
grant execute on function public.effective_catalog_markup_pct (uuid) to anon, authenticated, service_role;

-- 2. PostgREST computed columns on public.products (safe for catalog/cart queries)
create or replace function public.published_price_usd (
  p public.products
)
returns numeric
language sql
stable
security definer
set search_path = public
set row_security = off
as $$
  select public.catalog_published_price_usd(
    p.price_usd,
    public.effective_catalog_markup_pct(p.owner_id)
  );
$$;

revoke all on function public.published_price_usd (public.products) from public;
grant execute on function public.published_price_usd (public.products) to anon, authenticated, service_role;

create or replace function public.published_sale_price_usd (
  p public.products
)
returns numeric
language sql
stable
security definer
set search_path = public
set row_security = off
as $$
  select case
    when p.sale_price_usd is not null and p.sale_price_usd > 0
      then public.catalog_published_price_usd(
        p.sale_price_usd,
        public.effective_catalog_markup_pct(p.owner_id)
      )
    else null
  end;
$$;

revoke all on function public.published_sale_price_usd (public.products) from public;
grant execute on function public.published_sale_price_usd (public.products) to anon, authenticated, service_role;

-- 3. Immutable pricing snapshot columns on public.transaction_requests
alter table public.transaction_requests
  add column if not exists catalog_markup_pct_snapshot numeric(6, 2) not null default 0;

alter table public.transaction_requests
  add column if not exists precio_publicado_unitario numeric(14, 4);

comment on column public.transaction_requests.catalog_markup_pct_snapshot is
  'Porcentaje de publicación administrado por Admin congelado al confirmar el pedido (override proveedor o global).';

comment on column public.transaction_requests.precio_publicado_unitario is
  'Precio unitario publicado (base proveedor + porcentaje Admin) congelado al confirmar el pedido antes de descuentos de volumen/promo/divisas.';

-- 4. Server-side client price manipulation / stale cart validator
create or replace function public._mc_validate_checkout_line_client_price (
  p_lines jsonb,
  p_product_id uuid,
  p_combo_id uuid,
  p_qty integer,
  p_auth_unit_ref numeric,
  p_auth_unit numeric,
  p_auth_line_total numeric,
  p_auth_markup_pct numeric
)
returns void
language plpgsql
immutable
set search_path = public
as $$
declare
  v_elem jsonb;
  v_raw text;
  v_val numeric;
  v_key text;
  v_line_qty integer;
  v_expected_elem_total numeric;
begin
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' then
    return;
  end if;

  for v_elem in select value from jsonb_array_elements(p_lines) loop
    if (v_elem ->> 'product_id')::uuid is distinct from p_product_id then
      continue;
    end if;
    if nullif(btrim(coalesce(v_elem ->> 'combo_campaign_id', '')), '')::uuid is distinct from p_combo_id then
      continue;
    end if;

    v_line_qty := greatest(1, coalesce((v_elem ->> 'cantidad')::integer, p_qty, 1));

    -- Validate client-sent REF unit expectation (sent by Flutter cart / checkout)
    if v_elem ? 'expected_unit_ref_usd' and v_elem -> 'expected_unit_ref_usd' is not null
       and jsonb_typeof(v_elem -> 'expected_unit_ref_usd') <> 'null' then
      v_raw := btrim(coalesce(v_elem ->> 'expected_unit_ref_usd', ''));
      begin
        v_val := v_raw::numeric;
      exception when others then
        raise exception 'El precio del producto no es válido. Actualiza tu carrito e intenta de nuevo.'
          using errcode = '22023', hint = 'PRICE_MISMATCH';
      end;
      if v_val is null or v_val = 'NaN'::numeric or v_val < 0
         or abs(v_val - coalesce(p_auth_unit_ref, 0)) > 0.02 then
        raise exception 'El precio del producto cambió o no coincide con el importe autorizado. Actualiza tu carrito e intenta de nuevo.'
          using errcode = '22023', hint = 'PRICE_MISMATCH';
      end if;
    end if;

    -- Validate any client-sent unit price fields (must match authorized payable unit)
    foreach v_key in array array[
      'expected_unit_usd',
      'unit_price_usd',
      'precio_unitario_aliado',
      'precio_unitario',
      'price_usd'
    ] loop
      if v_elem ? v_key and v_elem -> v_key is not null
         and jsonb_typeof(v_elem -> v_key) <> 'null' then
        v_raw := btrim(coalesce(v_elem ->> v_key, ''));
        begin
          v_val := v_raw::numeric;
        exception when others then
          raise exception 'El precio unitario enviado no es válido. Actualiza tu carrito e intenta de nuevo.'
            using errcode = '22023', hint = 'PRICE_MISMATCH';
        end;
        if v_val is null or v_val = 'NaN'::numeric or v_val < 0
           or abs(v_val - coalesce(p_auth_unit, 0)) > 0.02 then
          raise exception 'El precio del producto cambió o no coincide con el importe autorizado. Actualiza tu carrito e intenta de nuevo.'
            using errcode = '22023', hint = 'PRICE_MISMATCH';
        end if;
      end if;
    end loop;

    -- Validate any client-sent line total fields
    v_expected_elem_total := case
      when v_line_qty = p_qty then coalesce(p_auth_line_total, 0)
      else round((coalesce(p_auth_unit, 0) * v_line_qty)::numeric, 4)
    end;
    foreach v_key in array array[
      'expected_line_total_usd',
      'line_total_usd',
      'precio_total_usd',
      'total_usd'
    ] loop
      if v_elem ? v_key and v_elem -> v_key is not null
         and jsonb_typeof(v_elem -> v_key) <> 'null' then
        v_raw := btrim(coalesce(v_elem ->> v_key, ''));
        begin
          v_val := v_raw::numeric;
        exception when others then
          raise exception 'El importe total enviado no es válido. Actualiza tu carrito e intenta de nuevo.'
            using errcode = '22023', hint = 'PRICE_MISMATCH';
        end;
        if v_val is null or v_val = 'NaN'::numeric or v_val < 0
           or abs(v_val - v_expected_elem_total) > greatest(0.02, 0.01 * v_line_qty) then
          raise exception 'El importe del pedido no coincide con el precio autorizado por el servidor. Actualiza tu carrito e intenta de nuevo.'
            using errcode = '22023', hint = 'PRICE_MISMATCH';
        end if;
      end if;
    end loop;

    -- Reject any client attempt to inject a forged markup percentage
    foreach v_key in array array[
      'markup_pct',
      'publish_markup_pct',
      'platform_catalog_markup_pct'
    ] loop
      if v_elem ? v_key and v_elem -> v_key is not null
         and jsonb_typeof(v_elem -> v_key) <> 'null' then
        v_raw := btrim(coalesce(v_elem ->> v_key, ''));
        begin
          v_val := v_raw::numeric;
        exception when others then
          raise exception 'El porcentaje de publicación enviado no es válido.'
            using errcode = '22023', hint = 'PRICE_MISMATCH';
        end;
        if v_val is null or v_val = 'NaN'::numeric or v_val < 0
           or abs(v_val - coalesce(p_auth_markup_pct, 0)) > 0.01 then
          raise exception 'El porcentaje de publicación no coincide con la configuración autorizada.'
            using errcode = '22023', hint = 'PRICE_MISMATCH';
        end if;
      end if;
    end loop;
  end loop;
end;
$$;

revoke all on function public._mc_validate_checkout_line_client_price (jsonb, uuid, uuid, integer, numeric, numeric, numeric, numeric) from public, anon, authenticated;

-- 5. Update aliado_checkout_proveedores_v1 (core RPC behind aliado_checkout_confirmar_v2)
create or replace function public.aliado_checkout_proveedores_v1 (
  p_lines jsonb,
  p_destino_entrega_usa_perfil boolean,
  p_destino_entrega_texto text default null::text,
  p_destino_entrega_maps_url text default null::text,
  p_promo_by_importador jsonb default '{}'::jsonb,
  p_carriers_by_importador jsonb default '{}'::jsonb,
  p_apply_credit_by_importador jsonb default '{}'::jsonb,
  p_moneda text default 'BOLIVARES'::text,
  p_moneda_by_importador jsonb default '{}'::jsonb
)
returns text
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_rif text;
  v_estado text;
  v_ciudad text;
  v_direccion text;
  v_fiscal_maps text;
  v_lat numeric;
  v_lng numeric;
  v_kyc text;
  v_psm boolean;
  v_dest_estado text;
  v_dest_ciudad text;
  v_dest_lat numeric;
  v_dest_lng numeric;
  rec record;
  v_owner uuid;
  v_price numeric;
  v_sale numeric;
  v_markup_pct numeric;
  v_published_price numeric;
  v_published_sale numeric;
  v_stock integer;
  v_active boolean;
  v_unit numeric;
  v_line_total numeric;
  v_discount jsonb;
  v_discount_snap jsonb;
  v_comm_rate numeric;
  v_promo_id uuid;
  v_combo public.promo_campaigns%rowtype;
  v_promo_pct numeric;
  v_promo_raw text;
  v_preferred uuid;
  v_vol_pct numeric;
  v_group_id uuid := gen_random_uuid ();
  v_carrier_raw jsonb;
  v_carrier_id uuid;
  v_driver_id uuid;
  v_carrier_rec record;
  v_dist numeric;
  v_eta numeric;
  v_fee numeric;
  v_importers uuid[];
  v_moneda text := upper(trim(coalesce(p_moneda, '')));
  v_tasa numeric;
  v_unit_ref numeric;
  v_unit_usd numeric;
  v_owner_only boolean;
  v_min_record record;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  if jsonb_typeof(coalesce(p_moneda_by_importador, 'null'::jsonb)) <> 'object'
     or p_moneda_by_importador = '{}'::jsonb then
    raise exception 'Indique la moneda para cada proveedor.' using errcode='22023';
  end if;
  if exists (select 1 from jsonb_each(p_moneda_by_importador) e
    where jsonb_typeof(e.value) <> 'string'
      or (e.value #>> '{}') not in ('DIVISAS','BOLIVARES')) then
    raise exception 'Moneda de proveedor inválida.' using errcode='22023';
  end if;
  if not exists (select 1 from public.profiles p where p.id=v_uid
    and p.role='aliado' and p.account_access_status='active' and p.deactivated_at is null
    and p.kyc_status='aprobado') then
    raise exception 'Acceso reservado a tiendas habilitadas.' using errcode='42501';
  end if;
  if v_moneda not in ('DIVISAS', 'BOLIVARES') then
    raise exception 'Moneda de pago inválida.';
  end if;
  select value_numeric into v_tasa from public.app_global_config where key='tasa_bcv';
  if exists (select 1 from jsonb_each_text(p_moneda_by_importador) c where c.value='BOLIVARES') and coalesce(v_tasa,0)<=0 then
    raise exception 'No hay tasa BCV vigente para pago en bolívares.';
  end if;

  if p_lines is null or jsonb_typeof (p_lines) <> 'array' or jsonb_array_length (p_lines) = 0 then
    raise exception 'El carrito está vacío';
  end if;

  select
    p.role,
    nullif(trim(p.rif), ''),
    nullif(trim(p.estado), ''),
    nullif(trim(p.ciudad), ''),
    nullif(trim(p.direccion), ''),
    nullif(trim(p.fiscal_maps_url), ''),
    p.latitude,
    p.longitude,
    nullif(lower(trim(p.kyc_status)), ''),
    coalesce(p.pedidos_suspendidos_morosidad, false)
  into
    v_role, v_rif, v_estado, v_ciudad, v_direccion, v_fiscal_maps,
    v_lat, v_lng, v_kyc, v_psm
  from public.profiles p
  where p.id = v_uid;

  if v_role is null then
    raise exception 'Perfil no encontrado';
  end if;
  if v_role <> 'aliado' then
    raise exception 'Solo los aliados pueden confirmar el carrito';
  end if;
  if v_psm then
    raise exception
      'MotoLink suspendió temporalmente la creación de nuevos pedidos en su cuenta por morosidad.';
  end if;
  if v_kyc is not null and v_kyc = 'rechazado' then
    raise exception
      'Su documentación fue rechazada. Actualice los datos en su perfil antes de solicitar pedidos.';
  end if;
  if v_rif is null then
    raise exception 'Registre su RIF comercial en Mi perfil para solicitar pedidos.';
  end if;
  if v_estado is null or v_ciudad is null or v_direccion is null then
    raise exception
      'Registre estado, ciudad y dirección fiscal en Mi perfil para poder solicitar pedidos.';
  end if;

  if p_destino_entrega_usa_perfil then
    if v_fiscal_maps is null then
      raise exception
        'Registre en Mi perfil el enlace «Compartir» de Google Maps de su domicilio fiscal.';
    end if;
    v_dest_estado := v_estado;
    v_dest_ciudad := v_ciudad;
    v_dest_lat := v_lat;
    v_dest_lng := v_lng;
  else
    if p_destino_entrega_texto is null
       or length(trim(p_destino_entrega_texto)) = 0 then
      raise exception 'Indique la dirección de entrega cuando el destino no es el del perfil.';
    end if;
    if p_destino_entrega_maps_url is null
       or p_destino_entrega_maps_url !~* '^https?://' then
      raise exception
        'Indique un enlace válido de Google Maps (http o https) para la entrega alterna.';
    end if;
    v_dest_estado := null;
    v_dest_ciudad := null;
    v_dest_lat := null;
    v_dest_lng := null;
  end if;

  select array_agg(distinct pr.owner_id)
    into v_importers
  from jsonb_array_elements (p_lines) as t (elem)
  join public.products pr on pr.id = (elem ->> 'product_id')::uuid;

  if exists (select 1 from jsonb_each_text(p_moneda_by_importador) c
      where not exists (select 1 from unnest(v_importers) i where i::text=c.key))
    or exists (select 1 from unnest(v_importers) i where not (p_moneda_by_importador ? i::text)) then
    raise exception 'La moneda debe corresponder a los proveedores del pedido.' using errcode='22023';
  end if;
  if exists (select 1 from jsonb_array_elements(p_lines) line
      where coalesce((line->>'cantidad')::integer, 0) < 1) then
    raise exception 'Cantidad inválida en el carrito.' using errcode = '22023';
  end if;
  perform b2b_private.validate_fixed_promo_combos(p_lines, p_moneda_by_importador);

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
    select * from agg order by product_id
  loop
    if rec.cantidad is null or rec.cantidad < 1 then
      raise exception 'Cantidad inválida en el carrito';
    end if;

    select
      pr.owner_id,
      pr.price_usd,
      pr.sale_price_usd,
      pr.stock - coalesce(pr.stock_reserved,0),
      pr.is_active
    into v_owner, v_price, v_sale, v_stock, v_active
    from public.products pr
    where pr.id = rec.product_id
    for update;

    if v_owner is null then
      raise exception
        'Producto no encontrado o sin importador asignado (id: %).',
        rec.product_id;
    end if;
    if not public._importer_store_is_public(v_owner) then
      raise exception 'Este proveedor no tiene una tienda publicada.';
    end if;
    -- Validado por tr_enforce_min_order_qty al insertar.
    if not v_active then
      raise exception
        'El producto % no está disponible en el catálogo.',
        rec.product_id;
    end if;
    if v_stock < rec.cantidad then
      raise exception
        'Stock insuficiente: hay %s unidad(es) disponible(s) para una línea del carrito.',
        v_stock;
    end if;
  end loop;

  for rec in
    select (elem->>'product_id')::uuid product_id,
      (elem->>'combo_campaign_id')::uuid combo_id,
      sum((elem->>'cantidad')::integer)::integer cantidad
    from jsonb_array_elements(p_lines) t(elem)
    group by 1, 2
    order by 1, 2 nulls first
  loop
    select
      pr.owner_id,
      pr.price_usd,
      pr.sale_price_usd,
      pr.stock - coalesce(pr.stock_reserved,0),
      pr.discount_rules
    into v_owner, v_price, v_sale, v_stock, v_discount
    from public.products pr
    where pr.id = rec.product_id
    for update;

    if v_owner is null then
      raise exception
        'Producto no encontrado o sin importador asignado (id: %).',
        rec.product_id;
    end if;

    v_moneda := p_moneda_by_importador ->> v_owner::text;
    v_markup_pct := public.effective_catalog_markup_pct(v_owner);
    v_published_price := public.catalog_published_price_usd(v_price, v_markup_pct);
    v_published_sale := case
      when v_sale is not null and v_sale > 0
        then public.catalog_published_price_usd(v_sale, v_markup_pct)
      else null
    end;

    if rec.combo_id is not null then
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
        'catalog_markup_pct', v_markup_pct,
        'base_unit_usd', round(v_price::numeric, 6),
        'published_list_unit_usd', v_published_price,
        'promo_combo_price_usd', v_combo.combo_price_usd,
        'checkout_combo_line_usd', v_line_total);
    else
      v_preferred := null;
      if p_promo_by_importador is not null
         and jsonb_typeof (p_promo_by_importador) = 'object' then
        v_promo_raw := p_promo_by_importador ->> v_owner::text;
        if v_promo_raw is not null and btrim(v_promo_raw) <> '' then
          v_preferred := v_promo_raw::uuid;
        end if;
      end if;

      select r.campaign_id, r.discount_percent
        into v_promo_id, v_promo_pct
      from public.promo_resolve_discount_for_product (
        rec.product_id,
        v_owner,
        v_preferred
      ) r
      limit 1;

      -- Si hay atribución válida sin descuento (solo creativo), conservar id.
      if v_promo_id is null and v_preferred is not null then
        select c.id
          into v_promo_id
        from public.promo_campaigns c
        where c.id = v_preferred
          and c.importador_id = v_owner
          and c.is_active = true
          and c.starts_at <= now()
          and c.ends_at >= now()
          and c.action_type <> 'open_combo';
      end if;

      v_vol_pct := public.motoconecta_product_volume_discount_pct (
        v_discount,
        rec.cantidad
      );

      -- Volumen O promo sobre precio publicado efectivo (base + % Admin, sin apilar).
      v_unit_ref := public.mc_checkout_ref_unit_v1(
        v_published_price, v_discount, rec.cantidad,
        case when v_vol_pct > 0 then null else v_promo_pct end);
      select coalesce(pago_solo_divisas,false) into v_owner_only
        from public.profiles where id=v_owner;
      if v_moneda='BOLIVARES' and coalesce(v_owner_only,false) then
        raise exception 'Este proveedor solo acepta pagos en divisas.';
      end if;
      v_unit_usd := public.mc_checkout_usd_unit_v1(
        v_unit_ref, v_published_sale, v_discount, coalesce(v_owner_only,false));
      v_unit := case when v_moneda='DIVISAS' then v_unit_usd else v_unit_ref end;
      v_line_total := round((v_unit * rec.cantidad)::numeric, 4);
      v_discount_snap := public.motoconecta_enrich_discount_rules_snapshot (
        v_discount,
        rec.cantidad
      );
      -- Solo registrar % de valla si se aplicó (camino sin volumen).
      if v_vol_pct <= 0 and v_promo_pct is not null and v_promo_pct > 0 then
        v_discount_snap := coalesce(v_discount_snap, '{}'::jsonb)
          || jsonb_build_object(
            'promo_campaign_discount_percent',
            round(v_promo_pct::numeric, 2)
          );
      end if;
      v_discount_snap := (coalesce(v_discount_snap,'{}'::jsonb)
          - 'usd_payment_discount_pct' - 'applied_usd_payment_discount_pct')
        || jsonb_build_object(
          'checkout_pricing_version',1,
          'checkout_payment_currency',v_moneda,
          'checkout_ref_unit',v_unit_ref,
          'checkout_usd_unit',v_unit_usd,
          'catalog_markup_pct',v_markup_pct,
          'base_unit_usd',round(v_price::numeric,6),
          'published_list_unit_usd',v_published_price);
    end if;

    -- Validate client-supplied price/amount expectations (reject tampering or stale cart)
    perform public._mc_validate_checkout_line_client_price(
      p_lines,
      rec.product_id,
      rec.combo_id,
      rec.cantidad,
      v_unit_ref,
      v_unit,
      v_line_total,
      v_markup_pct
    );

    v_comm_rate := public.motoconecta_commission_rate_for_importador (v_owner);

    v_carrier_id := null;
    v_driver_id := null;
    v_dist := null;
    v_eta := null;
    v_fee := null;

    if p_carriers_by_importador is not null
       and jsonb_typeof (p_carriers_by_importador) = 'object' then
      v_carrier_raw := p_carriers_by_importador -> v_owner::text;
      if v_carrier_raw is not null and jsonb_typeof (v_carrier_raw) = 'object' then
        v_carrier_id := nullif(v_carrier_raw ->> 'carrier_id', '')::uuid;
        v_driver_id := nullif(v_carrier_raw ->> 'driver_id', '')::uuid;

        if v_carrier_id is not null then
          select *
            into v_carrier_rec
          from public.importer_carriers c
          where c.id = v_carrier_id
            and c.importador_id = v_owner
            and c.is_active = true;

          if found then
            v_dist := public.motoconecta_haversine_km (
              v_carrier_rec.base_latitude,
              v_carrier_rec.base_longitude,
              v_dest_lat,
              v_dest_lng
            );
            v_eta := public.motoconecta_carrier_eta_hours (
              v_carrier_rec.eta_base_hours,
              v_carrier_rec.eta_hours_per_km,
              v_dist
            );
            v_fee := public.motoconecta_carrier_fee_usd (
              v_carrier_rec.flat_fee_usd,
              v_carrier_rec.price_per_km_usd,
              v_dist
            );
          end if;
        end if;
      end if;
    end if;

    insert into public.transaction_requests (
      aliado_id,
      importador_id,
      product_id,
      status,
      cantidad,
      precio_total_usd,
      precio_base_aliado_total,
      precio_unitario_proveedor,
      precio_unitario_aliado,
      catalog_markup_pct_snapshot,
      precio_publicado_unitario,
      destino_entrega_usa_perfil,
      destino_entrega_texto,
      destino_entrega_maps_url,
      checkout_group_id,
      discount_rules,
      commission_rate_snapshot,
      promo_campaign_id,
      promo_combo_id,
      importer_carrier_id,
      importer_carrier_driver_id,
      carrier_eta_hours_snapshot,
      carrier_distance_km_snapshot,
      carrier_fee_usd_snapshot,
      metodo_pago_moneda,
      tasa_bcv_aplicada,
      total_ref,
      total_bs
    )
    values (
      v_uid,
      v_owner,
      rec.product_id,
      'pendiente',
      rec.cantidad,
      v_line_total,
      v_line_total,
      round(v_price::numeric, 6),
      round(v_unit::numeric, 6),
      v_markup_pct,
      v_published_price,
      p_destino_entrega_usa_perfil,
      nullif(trim(p_destino_entrega_texto), ''),
      nullif(trim(p_destino_entrega_maps_url), ''),
      v_group_id,
      v_discount_snap,
      v_comm_rate,
      v_promo_id,
      rec.combo_id,
      v_carrier_id,
      v_driver_id,
      v_eta,
      v_dist,
      v_fee,
      v_moneda,
      case when v_tasa>0 then v_tasa else null end,
      case when rec.combo_id is not null then v_line_total else round(v_unit_ref*rec.cantidad,2) end,
      case when v_tasa>0 then round((case when rec.combo_id is not null then v_line_total else v_unit_ref*rec.cantidad end)*v_tasa,2) else null end
    );

    -- Inventory debit is atomic with INSERT: tr_checkout_stock_lifecycle.
  end loop;

  -- Enforce supplier minimums on REF (computed from published REF totals).
  for v_min_record in
    select tr.importador_id as id, max(coalesce(p.min_order_amount_ref,0)) as minimum,
      sum(coalesce((tr.discount_rules->>'checkout_combo_line_usd')::numeric, (tr.discount_rules->>'checkout_ref_unit')::numeric*tr.cantidad)) as subtotal,
      max(p.business_name) as name
    from public.transaction_requests tr join public.profiles p on p.id=tr.importador_id
    where tr.checkout_group_id=v_group_id and tr.aliado_id=v_uid
    group by tr.importador_id
  loop
    if v_min_record.subtotal < v_min_record.minimum then
      raise exception 'min_order_amount:%:%:%:%', v_min_record.id,
        v_min_record.minimum,v_min_record.subtotal,v_min_record.name;
    end if;
  end loop;
  perform public.mc_apply_checkout_importer_credits(
    v_group_id, coalesce(p_apply_credit_by_importador,'{}'::jsonb));
  update public.transaction_requests tr set
    total_ref=round(greatest(coalesce((tr.discount_rules->>'checkout_combo_line_usd')::numeric, (tr.discount_rules->>'checkout_ref_unit')::numeric*tr.cantidad)-coalesce(tr.credito_aplicado_monto,0),0),2),
    total_bs=case when v_tasa>0 then round(greatest(coalesce((tr.discount_rules->>'checkout_combo_line_usd')::numeric, (tr.discount_rules->>'checkout_ref_unit')::numeric*tr.cantidad)-coalesce(tr.credito_aplicado_monto,0),0)*v_tasa,2) else null end
  where tr.checkout_group_id=v_group_id and tr.aliado_id=v_uid;
  return v_group_id::text;
end;
$function$;

-- 6. Update aliado_checkout_multi_importador_moneda (legacy single-currency path)
create or replace function public.aliado_checkout_multi_importador_moneda (
  p_lines jsonb,
  p_destino_entrega_usa_perfil boolean,
  p_destino_entrega_texto text default null::text,
  p_destino_entrega_maps_url text default null::text,
  p_promo_by_importador jsonb default '{}'::jsonb,
  p_carriers_by_importador jsonb default '{}'::jsonb,
  p_apply_credit_by_importador jsonb default '{}'::jsonb,
  p_moneda text default 'BOLIVARES'::text
)
returns text
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_rif text;
  v_estado text;
  v_ciudad text;
  v_direccion text;
  v_fiscal_maps text;
  v_lat numeric;
  v_lng numeric;
  v_kyc text;
  v_psm boolean;
  v_dest_estado text;
  v_dest_ciudad text;
  v_dest_lat numeric;
  v_dest_lng numeric;
  rec record;
  v_owner uuid;
  v_price numeric;
  v_sale numeric;
  v_markup_pct numeric;
  v_published_price numeric;
  v_published_sale numeric;
  v_stock integer;
  v_active boolean;
  v_unit numeric;
  v_line_total numeric;
  v_discount jsonb;
  v_discount_snap jsonb;
  v_comm_rate numeric;
  v_promo_id uuid;
  v_promo_pct numeric;
  v_promo_raw text;
  v_preferred uuid;
  v_vol_pct numeric;
  v_group_id uuid := gen_random_uuid ();
  v_carrier_raw jsonb;
  v_carrier_id uuid;
  v_driver_id uuid;
  v_carrier_rec record;
  v_dist numeric;
  v_eta numeric;
  v_fee numeric;
  v_importers uuid[];
  v_moneda text := upper(trim(coalesce(p_moneda, '')));
  v_tasa numeric;
  v_unit_ref numeric;
  v_unit_usd numeric;
  v_owner_only boolean;
  v_min_record record;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  if v_moneda not in ('DIVISAS', 'BOLIVARES') then
    raise exception 'Moneda de pago inválida.';
  end if;
  select value_numeric into v_tasa from public.app_global_config where key='tasa_bcv';
  if v_moneda='BOLIVARES' and coalesce(v_tasa,0)<=0 then
    raise exception 'No hay tasa BCV vigente para pago en bolívares.';
  end if;

  if p_lines is null or jsonb_typeof (p_lines) <> 'array' or jsonb_array_length (p_lines) = 0 then
    raise exception 'El carrito está vacío';
  end if;

  select
    p.role,
    nullif(trim(p.rif), ''),
    nullif(trim(p.estado), ''),
    nullif(trim(p.ciudad), ''),
    nullif(trim(p.direccion), ''),
    nullif(trim(p.fiscal_maps_url), ''),
    p.latitude,
    p.longitude,
    nullif(lower(trim(p.kyc_status)), ''),
    coalesce(p.pedidos_suspendidos_morosidad, false)
  into
    v_role, v_rif, v_estado, v_ciudad, v_direccion, v_fiscal_maps,
    v_lat, v_lng, v_kyc, v_psm
  from public.profiles p
  where p.id = v_uid;

  if v_role is null then
    raise exception 'Perfil no encontrado';
  end if;
  if v_role <> 'aliado' then
    raise exception 'Solo los aliados pueden confirmar el carrito';
  end if;
  if v_psm then
    raise exception
      'MotoLink suspendió temporalmente la creación de nuevos pedidos en su cuenta por morosidad.';
  end if;
  if v_kyc is not null and v_kyc = 'rechazado' then
    raise exception
      'Su documentación fue rechazada. Actualice los datos en su perfil antes de solicitar pedidos.';
  end if;
  if v_rif is null then
    raise exception 'Registre su RIF comercial en Mi perfil para solicitar pedidos.';
  end if;
  if v_estado is null or v_ciudad is null or v_direccion is null then
    raise exception
      'Registre estado, ciudad y dirección fiscal en Mi perfil para poder solicitar pedidos.';
  end if;

  if p_destino_entrega_usa_perfil then
    if v_fiscal_maps is null then
      raise exception
        'Registre en Mi perfil el enlace «Compartir» de Google Maps de su domicilio fiscal.';
    end if;
    v_dest_estado := v_estado;
    v_dest_ciudad := v_ciudad;
    v_dest_lat := v_lat;
    v_dest_lng := v_lng;
  else
    if p_destino_entrega_texto is null
       or length(trim(p_destino_entrega_texto)) = 0 then
      raise exception 'Indique la dirección de entrega cuando el destino no es el del perfil.';
    end if;
    if p_destino_entrega_maps_url is null
       or p_destino_entrega_maps_url !~* '^https?://' then
      raise exception
        'Indique un enlace válido de Google Maps (http o https) para la entrega alterna.';
    end if;
    v_dest_estado := null;
    v_dest_ciudad := null;
    v_dest_lat := null;
    v_dest_lng := null;
  end if;

  select array_agg(distinct pr.owner_id)
    into v_importers
  from jsonb_array_elements (p_lines) as t (elem)
  join public.products pr on pr.id = (elem ->> 'product_id')::uuid;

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
    select * from agg order by product_id
  loop
    if rec.cantidad is null or rec.cantidad < 1 then
      raise exception 'Cantidad inválida en el carrito';
    end if;

    select
      pr.owner_id,
      pr.price_usd,
      pr.sale_price_usd,
      pr.stock - coalesce(pr.stock_reserved,0),
      pr.is_active
    into v_owner, v_price, v_sale, v_stock, v_active
    from public.products pr
    where pr.id = rec.product_id
    for update;

    if v_owner is null then
      raise exception
        'Producto no encontrado o sin importador asignado (id: %).',
        rec.product_id;
    end if;
    if not v_active then
      raise exception
        'El producto % no está disponible en el catálogo.',
        rec.product_id;
    end if;
    if v_stock < rec.cantidad then
      raise exception
        'Stock insuficiente: hay %s unidad(es) disponible(s) para una línea del carrito.',
        v_stock;
    end if;
  end loop;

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
    select * from agg order by product_id
  loop
    select
      pr.owner_id,
      pr.price_usd,
      pr.sale_price_usd,
      pr.stock - coalesce(pr.stock_reserved,0),
      pr.discount_rules
    into v_owner, v_price, v_sale, v_stock, v_discount
    from public.products pr
    where pr.id = rec.product_id
    for update;

    if v_owner is null then
      raise exception
        'Producto no encontrado o sin importador asignado (id: %).',
        rec.product_id;
    end if;

    v_markup_pct := public.effective_catalog_markup_pct(v_owner);
    v_published_price := public.catalog_published_price_usd(v_price, v_markup_pct);
    v_published_sale := case
      when v_sale is not null and v_sale > 0
        then public.catalog_published_price_usd(v_sale, v_markup_pct)
      else null
    end;

    v_preferred := null;
    if p_promo_by_importador is not null
       and jsonb_typeof (p_promo_by_importador) = 'object' then
      v_promo_raw := p_promo_by_importador ->> v_owner::text;
      if v_promo_raw is not null and btrim(v_promo_raw) <> '' then
        v_preferred := v_promo_raw::uuid;
      end if;
    end if;

    select r.campaign_id, r.discount_percent
      into v_promo_id, v_promo_pct
    from public.promo_resolve_discount_for_product (
      rec.product_id,
      v_owner,
      v_preferred
    ) r
    limit 1;

    if v_promo_id is null and v_preferred is not null then
      select c.id
        into v_promo_id
      from public.promo_campaigns c
      where c.id = v_preferred
        and c.importador_id = v_owner
        and c.is_active = true
        and c.starts_at <= now()
        and c.ends_at >= now();
    end if;

    v_vol_pct := public.motoconecta_product_volume_discount_pct (
      v_discount,
      rec.cantidad
    );

    v_unit_ref := public.mc_checkout_ref_unit_v1(
      v_published_price, v_discount, rec.cantidad,
      case when v_vol_pct > 0 then null else v_promo_pct end);
    select coalesce(pago_solo_divisas,false) into v_owner_only
      from public.profiles where id=v_owner;
    if v_moneda='BOLIVARES' and coalesce(v_owner_only,false) then
      raise exception 'Este proveedor solo acepta pagos en divisas.';
    end if;
    v_unit_usd := public.mc_checkout_usd_unit_v1(
      v_unit_ref, v_published_sale, v_discount, coalesce(v_owner_only,false));
    v_unit := case when v_moneda='DIVISAS' then v_unit_usd else v_unit_ref end;
    v_line_total := round((v_unit * rec.cantidad)::numeric, 4);

    perform public._mc_validate_checkout_line_client_price(
      p_lines,
      rec.product_id,
      null,
      rec.cantidad,
      v_unit_ref,
      v_unit,
      v_line_total,
      v_markup_pct
    );

    v_discount_snap := public.motoconecta_enrich_discount_rules_snapshot (
      v_discount,
      rec.cantidad
    );
    if v_vol_pct <= 0 and v_promo_pct is not null and v_promo_pct > 0 then
      v_discount_snap := coalesce(v_discount_snap, '{}'::jsonb)
        || jsonb_build_object(
          'promo_campaign_discount_percent',
          round(v_promo_pct::numeric, 2)
        );
    end if;
    v_discount_snap := (coalesce(v_discount_snap,'{}'::jsonb)
        - 'usd_payment_discount_pct' - 'applied_usd_payment_discount_pct')
      || jsonb_build_object(
        'checkout_pricing_version',1,
        'checkout_payment_currency',v_moneda,
        'checkout_ref_unit',v_unit_ref,
        'checkout_usd_unit',v_unit_usd,
        'catalog_markup_pct',v_markup_pct,
        'base_unit_usd',round(v_price::numeric,6),
        'published_list_unit_usd',v_published_price);
    v_comm_rate := public.motoconecta_commission_rate_for_importador (v_owner);

    v_carrier_id := null;
    v_driver_id := null;
    v_dist := null;
    v_eta := null;
    v_fee := null;

    if p_carriers_by_importador is not null
       and jsonb_typeof (p_carriers_by_importador) = 'object' then
      v_carrier_raw := p_carriers_by_importador -> v_owner::text;
      if v_carrier_raw is not null and jsonb_typeof (v_carrier_raw) = 'object' then
        v_carrier_id := nullif(v_carrier_raw ->> 'carrier_id', '')::uuid;
        v_driver_id := nullif(v_carrier_raw ->> 'driver_id', '')::uuid;

        if v_carrier_id is not null then
          select *
            into v_carrier_rec
          from public.importer_carriers c
          where c.id = v_carrier_id
            and c.importador_id = v_owner
            and c.is_active = true;

          if found then
            v_dist := public.motoconecta_haversine_km (
              v_carrier_rec.base_latitude,
              v_carrier_rec.base_longitude,
              v_dest_lat,
              v_dest_lng
            );
            v_eta := public.motoconecta_carrier_eta_hours (
              v_carrier_rec.eta_base_hours,
              v_carrier_rec.eta_hours_per_km,
              v_dist
            );
            v_fee := public.motoconecta_carrier_fee_usd (
              v_carrier_rec.flat_fee_usd,
              v_carrier_rec.price_per_km_usd,
              v_dist
            );
          end if;
        end if;
      end if;
    end if;

    insert into public.transaction_requests (
      aliado_id,
      importador_id,
      product_id,
      status,
      cantidad,
      precio_total_usd,
      precio_base_aliado_total,
      precio_unitario_proveedor,
      precio_unitario_aliado,
      catalog_markup_pct_snapshot,
      precio_publicado_unitario,
      destino_entrega_usa_perfil,
      destino_entrega_texto,
      destino_entrega_maps_url,
      checkout_group_id,
      discount_rules,
      commission_rate_snapshot,
      promo_campaign_id,
      importer_carrier_id,
      importer_carrier_driver_id,
      carrier_eta_hours_snapshot,
      carrier_distance_km_snapshot,
      carrier_fee_usd_snapshot,
      metodo_pago_moneda,
      tasa_bcv_aplicada,
      total_ref,
      total_bs
    )
    values (
      v_uid,
      v_owner,
      rec.product_id,
      'pendiente',
      rec.cantidad,
      v_line_total,
      v_line_total,
      round(v_price::numeric, 6),
      round(v_unit::numeric, 6),
      v_markup_pct,
      v_published_price,
      p_destino_entrega_usa_perfil,
      nullif(trim(p_destino_entrega_texto), ''),
      nullif(trim(p_destino_entrega_maps_url), ''),
      v_group_id,
      v_discount_snap,
      v_comm_rate,
      v_promo_id,
      v_carrier_id,
      v_driver_id,
      v_eta,
      v_dist,
      v_fee,
      v_moneda,
      case when v_tasa>0 then v_tasa else null end,
      round(v_unit_ref*rec.cantidad,2),
      case when v_tasa>0 then round(v_unit_ref*rec.cantidad*v_tasa,2) else null end
    );
  end loop;

  for v_min_record in
    select tr.importador_id as id, max(coalesce(p.min_order_amount_ref,0)) as minimum,
      sum((tr.discount_rules->>'checkout_ref_unit')::numeric*tr.cantidad) as subtotal,
      max(p.business_name) as name
    from public.transaction_requests tr join public.profiles p on p.id=tr.importador_id
    where tr.checkout_group_id=v_group_id and tr.aliado_id=v_uid
    group by tr.importador_id
  loop
    if v_min_record.subtotal < v_min_record.minimum then
      raise exception 'min_order_amount:%:%:%:%', v_min_record.id,
        v_min_record.minimum,v_min_record.subtotal,v_min_record.name;
    end if;
  end loop;
  perform public.mc_apply_checkout_importer_credits(
    v_group_id, coalesce(p_apply_credit_by_importador,'{}'::jsonb));
  update public.transaction_requests tr set
    total_ref=round(greatest((tr.discount_rules->>'checkout_ref_unit')::numeric*tr.cantidad-coalesce(tr.credito_aplicado_monto,0),0),2),
    total_bs=case when v_tasa>0 then round(greatest((tr.discount_rules->>'checkout_ref_unit')::numeric*tr.cantidad-coalesce(tr.credito_aplicado_monto,0),0)*v_tasa,2) else null end
  where tr.checkout_group_id=v_group_id and tr.aliado_id=v_uid;
  return v_group_id::text;
end;
$function$;

-- 7. Update cart minimum order validation to use published price
create or replace function public.mc_assert_cart_min_order_amounts (
  p_lines jsonb
)
returns void
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  r record;
begin
  if p_lines is null
     or jsonb_typeof (p_lines) <> 'array'
     or jsonb_array_length (p_lines) = 0 then
    return;
  end if;

  for r in
    with parsed as (
      select
        (elem ->> 'product_id')::uuid as product_id,
        greatest (1, coalesce((elem ->> 'cantidad')::integer, 1)) as cantidad
      from jsonb_array_elements (p_lines) as t (elem)
    ),
    agg as (
      select product_id, sum(cantidad)::integer as cantidad
      from parsed
      group by product_id
    ),
    priced as (
      select
        pr.owner_id,
        coalesce(pf.min_order_amount_ref, 0)::numeric as min_ref,
        coalesce(nullif(trim(pf.business_name), ''), 'Importador') as importer_name,
        round(
          (
            public.motoconecta_aliado_unit_price_usd (
              public.published_price_usd(pr),
              public.published_sale_price_usd(pr),
              pr.discount_rules,
              a.cantidad,
              false
            ) * a.cantidad
          )::numeric,
          4
        ) as line_total
      from agg a
      join public.products pr on pr.id = a.product_id
      join public.profiles pf on pf.id = pr.owner_id
    )
    select
      owner_id,
      min_ref,
      importer_name,
      sum(line_total) as subtotal
    from priced
    group by owner_id, min_ref, importer_name
  loop
    if r.min_ref > 0 and r.subtotal < r.min_ref then
      raise exception
        'min_order_amount:%:%:%:%',
        r.owner_id::text,
        r.min_ref::text,
        r.subtotal::text,
        r.importer_name
        using errcode = 'P0001';
    end if;
  end loop;
end;
$function$;

-- 8. Update order_proposal_quote & aliado_respond_catalog_adjustment so new/substitute
--    catalog additions use Admin published price while existing lines keep frozen snapshots
create or replace function public.order_proposal_quote (
  p_request_id uuid,
  p_quantities jsonb,
  p_additions jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_is_admin boolean := false;
  a public.transaction_requests%rowtype;
  l public.transaction_requests%rowtype;
  p public.products%rowtype;
  supplier public.profiles%rowtype;
  v_markup_pct numeric;
  v_published_price numeric;
  v_published_sale numeric;
  ref numeric;
  usd numeric;
  unit numeric;
  promo record;
  pct numeric;
  entry record;
  q integer;
  item jsonb;
  items jsonb := '[]';
  groups jsonb := '{}';
  variant_families jsonb := '{}';
  v_parent text;
  v_fam_count integer;
  v_fam_min integer;
  v_fam_stock bigint;
  v_fam_name text;
  subtotal numeric := 0;
  ref_total numeric := 0;
  units integer := 0;
  issues text[] := '{}';
  min_issues text[] := '{}';
begin
  select exists (
    select 1 from public.profiles where id = v_uid and role = 'administrador'
  ) into v_is_admin;

  select * into strict a
  from transaction_requests
  where id = p_request_id
    and (v_is_admin or v_uid in (importador_id, aliado_id));

  select * into strict supplier from profiles where id = a.importador_id;

  for entry in
    select tr.product_id as pid, tr.id as lid,
      coalesce((p_quantities ->> tr.id::text)::integer, tr.cantidad) as qty,
      null::uuid as replaces
    from transaction_requests tr
    where (tr.id = a.id or tr.checkout_group_id = a.checkout_group_id)
      and tr.aliado_id = a.aliado_id
      and tr.importador_id = a.importador_id
      and tr.status = 'pendiente'
    union all
    select e.key::uuid, null::uuid,
      case when jsonb_typeof(e.value) = 'object' then (e.value ->> 'qty')::integer
           else (e.value #>> '{}')::integer end,
      case when jsonb_typeof(e.value) = 'object' then nullif(e.value ->> 'replaces', '')::uuid
           else null::uuid end
    from jsonb_each(coalesce(p_additions, '{}'::jsonb)) e
    order by pid, lid
  loop
    q := entry.qty;
    select * into strict p from products where id = entry.pid and owner_id = a.importador_id;
    if q < 0 or q is null then
      raise exception 'Cantidad inválida.';
    end if;

    if entry.lid is null then
      if q = 0 or exists (
        select 1 from transaction_requests t
        where (t.id = a.id or t.checkout_group_id = a.checkout_group_id)
          and t.importador_id = a.importador_id
          and t.product_id = p.id
          and t.status = 'pendiente'
      ) then
        raise exception 'Elija un repuesto distinto a los del pedido.';
      end if;
      if entry.replaces is not null and not exists (
        select 1 from transaction_requests t
        where t.id = entry.replaces
          and t.aliado_id = a.aliado_id
          and t.importador_id = a.importador_id
          and (t.id = a.id or t.checkout_group_id = a.checkout_group_id)
      ) then
        issues := array_append(issues, 'La alternativa no corresponde a una línea de este pedido.');
      elsif entry.replaces is not null and coalesce(
        (p_quantities ->> entry.replaces::text)::integer,
        (select cantidad from transaction_requests where id = entry.replaces)
      ) <> 0 then
        issues := array_append(issues, 'Marque agotada la línea original antes de sustituirla.');
      end if;
      if not p.is_active or q > p.stock - coalesce(p.stock_reserved, 0) then
        issues := array_append(issues, format('Stock insuficiente para %s.', p.name));
      end if;
      select campaign_id, discount_percent into promo
      from public.promo_resolve_discount_for_product(p.id, p.owner_id, null)
      limit 1;
      pct := case
        when public.motoconecta_product_volume_discount_pct(p.discount_rules, q) > 0 then null
        else promo.discount_percent
      end;
      v_markup_pct := public.effective_catalog_markup_pct(p.owner_id);
      v_published_price := public.catalog_published_price_usd(p.price_usd, v_markup_pct);
      v_published_sale := case
        when p.sale_price_usd is not null and p.sale_price_usd > 0
          then public.catalog_published_price_usd(p.sale_price_usd, v_markup_pct)
        else null
      end;
      ref := public.mc_checkout_ref_unit_v1(v_published_price, p.discount_rules, q, pct);
      usd := public.mc_checkout_usd_unit_v1(ref, v_published_sale, p.discount_rules, coalesce(supplier.pago_solo_divisas, false));
      unit := case when a.metodo_pago_moneda = 'DIVISAS' then usd else ref end;
      item := jsonb_build_object(
        'id', p.id, 'name', p.name, 'sku', p.sku, 'image', p.image_url,
        'qty', q, 'unit', unit, 'ref', ref, 'usd', usd,
        'campaign_id', promo.campaign_id, 'base', p.price_usd,
        'markup_pct', v_markup_pct, 'published', v_published_price
      );
      if entry.replaces is not null then
        item := item || jsonb_build_object('kind', 'substitute', 'replaces', entry.replaces);
      end if;
      items := items || jsonb_build_array(item);
    else
      select * into strict l from transaction_requests where id = entry.lid;
      ref := coalesce((l.discount_rules ->> 'checkout_ref_unit')::numeric, l.total_ref / l.cantidad, l.precio_total_usd / l.cantidad);
      unit := case
        when a.metodo_pago_moneda = 'DIVISAS' then l.precio_total_usd / l.cantidad
        else ref
      end;
    end if;

    if q > 0 then
      if p.minimum_group_id is not null then
        groups := groups || jsonb_build_object(
          p.minimum_group_id::text,
          coalesce((groups ->> p.minimum_group_id::text)::integer, 0) + q
        );
      else
        v_parent := nullif(lower(btrim(coalesce(p.parent_sku, ''))), '');
        v_fam_count := 0;
        if v_parent is not null then
          select count(*)::integer into v_fam_count
          from public.products p2
          where p2.owner_id = a.importador_id
            and p2.minimum_group_id is null
            and p2.is_active = true
            and lower(btrim(coalesce(p2.parent_sku, ''))) = v_parent;
        end if;

        if v_fam_count >= 2 then
          variant_families := variant_families || jsonb_build_object(
            v_parent,
            coalesce((variant_families ->> v_parent)::integer, 0) + q
          );
        elsif coalesce(supplier.min_order_units, 0) < 1
              and q < coalesce(p.min_order_qty, 1) then
          min_issues := array_append(
            min_issues,
            format('%s requiere %s unidades (propuestas: %s).', p.name, p.min_order_qty, q)
          );
        end if;
      end if;
    end if;

    subtotal := subtotal + q * unit;
    ref_total := ref_total + q * ref;
    units := units + q;
  end loop;

  for entry in
    select g.name, g.minimum_units - e.value::integer as missing
    from jsonb_each_text(groups) e
    join product_minimum_groups g on g.id = e.key::uuid
    where e.value::integer < g.minimum_units
  loop
    min_issues := array_append(
      min_issues,
      case when entry.missing = 1
        then format('Falta 1 unidad para el mínimo combinado de «%s».', entry.name)
        else format('Faltan %s unidades para el mínimo combinado de «%s».', entry.missing, entry.name)
      end
    );
  end loop;

  if coalesce(supplier.min_order_units, 0) < 1 then
    for entry in select key as parent_key, value::integer as fam_units from jsonb_each_text(variant_families) loop
      select
        max(greatest(coalesce(p2.min_order_qty, 1), 1))::integer,
        min(p2.name),
        coalesce(sum(greatest(p2.stock - coalesce(p2.stock_reserved, 0), 0)), 0)
      into v_fam_min, v_fam_name, v_fam_stock
      from public.products p2
      where p2.owner_id = a.importador_id
        and p2.minimum_group_id is null
        and p2.is_active = true
        and lower(btrim(coalesce(p2.parent_sku, ''))) = entry.parent_key;

      if v_fam_min > 1 and entry.fam_units < v_fam_min then
        min_issues := array_append(
          min_issues,
          case when (v_fam_min - entry.fam_units) = 1
            then format('Falta 1 unidad para el mínimo combinado de variantes «%s» (mínimo %s, propuestas %s).',
              coalesce(v_fam_name, entry.parent_key), v_fam_min, entry.fam_units)
            else format('Faltan %s unidades para el mínimo combinado de variantes «%s» (mínimo %s, propuestas %s).',
              v_fam_min - entry.fam_units, coalesce(v_fam_name, entry.parent_key), v_fam_min, entry.fam_units)
          end
        );
      end if;
    end loop;
  end if;

  if units = 0 then
    issues := array_append(issues, 'Conserve al menos un producto en el pedido.');
  else
    if coalesce(supplier.min_order_units, 0) > 0 and units < supplier.min_order_units then
      min_issues := array_append(
        min_issues,
        format('El proveedor requiere %s unidades mínimas (propuestas: %s; faltan %s).',
          supplier.min_order_units, units, supplier.min_order_units - units)
      );
    end if;
    if coalesce(supplier.min_order_amount_ref, 0) > 0 and ref_total < supplier.min_order_amount_ref then
      min_issues := array_append(
        min_issues,
        format('El pedido queda por debajo del mínimo comercial de %s REF (faltan %s REF).',
          round(supplier.min_order_amount_ref, 2),
          round(supplier.min_order_amount_ref - ref_total, 2))
      );
    end if;
  end if;

  return jsonb_build_object(
    'items', items,
    'subtotal', round(subtotal, 2),
    'units', units,
    'issues', to_jsonb(issues),
    'minimum_issues', to_jsonb(min_issues)
  );
end;
$function$;

create or replace function public.aliado_respond_catalog_adjustment (
  p_proposal_id uuid,
  p_accept boolean,
  p_expected jsonb
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_user uuid := auth.uid();
  v_prop public.order_proposal_catalog%rowtype;
  v_line public.transaction_requests%rowtype;
  v_anchor public.transaction_requests%rowtype;
  v_inserted_id uuid;
  v_first_inserted_id uuid;
  saved jsonb;
  v_live jsonb;
  quantities jsonb;
  additions jsonb;
  item jsonb;
  group_id uuid;
  v_ratio numeric;
begin
  if p_accept is null or not exists (
    select 1 from public.profiles where id = v_user and role = 'aliado'
  ) then
    raise exception 'Respuesta inválida.';
  end if;

  select * into v_prop
  from public.order_proposal_catalog
  where proposal_id = p_proposal_id and buyer_id = v_user
  for update;

  if not found then
    raise exception 'Propuesta no disponible.';
  end if;

  if (p_accept and v_prop.status = 'aceptado')
     or (not p_accept and v_prop.status = 'rechazado_aliado') then
    return;
  end if;

  if v_prop.status <> 'pendiente_aliado' then
    raise exception 'Esta propuesta ya no está vigente para responder (estado: %).', v_prop.status;
  end if;

  saved := v_prop.items;
  if saved is null or saved is distinct from p_expected then
    raise exception 'Actualice el detalle de la propuesta.';
  end if;

  if p_accept then
    select * into strict v_anchor
    from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id
      and aliado_id = v_user
    order by id limit 1 for update;

    select jsonb_object_agg(id::text, qty_adjustment_offered)
      into quantities
    from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id;

    select coalesce(jsonb_object_agg(
      x ->> 'id',
      case when x ? 'replaces'
        then jsonb_build_object('qty', x -> 'qty', 'replaces', x -> 'replaces')
        else x -> 'qty' end
    ), '{}') into additions
    from jsonb_array_elements(saved -> 'items') x;

    perform id from public.products where id in (
      select key::uuid from jsonb_each(additions)
    ) order by id for update;

    v_live := public.order_proposal_quote(v_anchor.id, quantities, additions);
    if v_live is distinct from saved or (v_live -> 'issues') <> '[]'::jsonb then
      raise exception 'El stock, el precio o las condiciones cambiaron. Rechace esta propuesta para que B2B la actualice.';
    end if;

    group_id := coalesce(v_anchor.checkout_group_id, v_anchor.id);
    perform set_config('b2b.applying_approved_qty_adjustment', 'true', true);
    perform set_config(
      'b2b.checkout_delivery_v2',
      jsonb_build_object(
        'user_id', v_user,
        'suppliers', jsonb_build_object(
          v_anchor.importador_id::text,
          jsonb_build_object(
            'mode', v_anchor.customer_delivery_mode,
            'location_id', v_anchor.customer_pickup_location_id,
            'snapshot', v_anchor.customer_delivery_snapshot
          )
        )
      )::text,
      true
    );

    for item in select value from jsonb_array_elements(saved -> 'items') loop
      insert into public.transaction_requests (
        aliado_id, importador_id, product_id, status, cantidad,
        precio_total_usd, precio_base_aliado_total, precio_unitario_proveedor, precio_unitario_aliado,
        catalog_markup_pct_snapshot, precio_publicado_unitario,
        destino_entrega_usa_perfil, destino_entrega_texto, destino_entrega_maps_url, checkout_group_id,
        discount_rules, commission_rate_snapshot, promo_campaign_id,
        importer_carrier_id, importer_carrier_driver_id,
        carrier_decision, carrier_decision_at, carrier_selected_at,
        carrier_company_name_snapshot, carrier_fee_usd_snapshot,
        carrier_flete_pago_modo_snapshot, carrier_eta_hours_snapshot,
        carrier_distance_km_snapshot, carrier_accepted_pago_metodos_snapshot,
        carrier_pago_instrucciones_snapshot,
        transporte_asignacion_nota, transporte_asignacion_at, transporte_asignacion_por,
        admin_ruta_maps_url,
        metodo_pago_moneda, tasa_bcv_aplicada, total_ref, total_bs,
        customer_delivery_mode, customer_pickup_location_id, customer_delivery_snapshot,
        pickup_location_id, pickup_location_mode, pickup_carrier_id,
        pickup_label, pickup_direccion, pickup_ciudad, pickup_estado, pickup_maps_url,
        minorista_pago_condicion, proveedor_pago_condicion
      )
      select
        v_user, v_anchor.importador_id, (item ->> 'id')::uuid, 'pendiente', q,
        round(u * q, 4),
        round(u * q, 4),
        (item ->> 'base')::numeric,
        u,
        coalesce((item ->> 'markup_pct')::numeric, 0),
        coalesce((item ->> 'published')::numeric, r),
        v_anchor.destino_entrega_usa_perfil, v_anchor.destino_entrega_texto,
        v_anchor.destino_entrega_maps_url, group_id,
        jsonb_build_object(
          'checkout_pricing_version', 1,
          'checkout_payment_currency', v_anchor.metodo_pago_moneda,
          'checkout_ref_unit', r,
          'checkout_usd_unit', (item ->> 'usd')::numeric,
          'catalog_markup_pct', coalesce((item ->> 'markup_pct')::numeric, 0),
          'base_unit_usd', (item ->> 'base')::numeric,
          'published_list_unit_usd', coalesce((item ->> 'published')::numeric, r)
        ),
        v_anchor.commission_rate_snapshot, (item ->> 'campaign_id')::uuid,
        v_anchor.importer_carrier_id, v_anchor.importer_carrier_driver_id,
        v_anchor.carrier_decision, v_anchor.carrier_decision_at, v_anchor.carrier_selected_at,
        v_anchor.carrier_company_name_snapshot, v_anchor.carrier_fee_usd_snapshot,
        v_anchor.carrier_flete_pago_modo_snapshot, v_anchor.carrier_eta_hours_snapshot,
        v_anchor.carrier_distance_km_snapshot, v_anchor.carrier_accepted_pago_metodos_snapshot,
        v_anchor.carrier_pago_instrucciones_snapshot,
        v_anchor.transporte_asignacion_nota, v_anchor.transporte_asignacion_at, v_anchor.transporte_asignacion_por,
        v_anchor.admin_ruta_maps_url,
        v_anchor.metodo_pago_moneda, v_anchor.tasa_bcv_aplicada,
        round(r * q, 2),
        case when v_anchor.tasa_bcv_aplicada is not null
          then round(r * q * v_anchor.tasa_bcv_aplicada, 2)
          else null end,
        v_anchor.customer_delivery_mode, v_anchor.customer_pickup_location_id, v_anchor.customer_delivery_snapshot,
        v_anchor.pickup_location_id, v_anchor.pickup_location_mode, v_anchor.pickup_carrier_id,
        v_anchor.pickup_label, v_anchor.pickup_direccion, v_anchor.pickup_ciudad, v_anchor.pickup_estado, v_anchor.pickup_maps_url,
        v_anchor.minorista_pago_condicion, v_anchor.proveedor_pago_condicion
      from (
        select (item ->> 'qty')::integer q,
               (item ->> 'ref')::numeric r,
               coalesce((item ->> 'unit')::numeric, (item ->> 'usd')::numeric) u
      ) prices
      returning id into v_inserted_id;

      if v_first_inserted_id is null then
        v_first_inserted_id := v_inserted_id;
      end if;
    end loop;
  end if;

  for v_line in
    select * from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id
      and aliado_id = v_user
    order by id for update
  loop
    if v_anchor.id is null or v_anchor.qty_adjustment_offered = 0 then
      v_anchor := v_line;
    end if;
    if v_line.status <> 'pendiente'
       or v_line.qty_adjustment_status is distinct from 'pendiente_aliado'
       or v_line.qty_adjustment_solicitada_snapshot is distinct from v_line.cantidad
       or v_line.qty_adjustment_offered is null then
      raise exception 'El pedido cambió. Actualice la ficha.';
    end if;

    if not p_accept then
      update public.transaction_requests
      set qty_adjustment_status = 'rechazado_aliado',
          updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = v_line.cantidad then
      update public.transaction_requests
      set checkout_group_id = case when additions <> '{}'::jsonb then group_id else checkout_group_id end,
          proposal_catalog_summary = null,
          qty_adjustment_proposal_id = null,
          qty_adjustment_status = null,
          qty_adjustment_offered = null,
          qty_adjustment_note = null,
          qty_adjustment_solicitada_snapshot = null,
          updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = 0 then
      update public.transaction_requests
      set proposal_catalog_summary = null,
          qty_adjustment_proposal_id = null,
          qty_adjustment_status = 'aceptado',
          status = 'rechazado',
          at_rechazado = now(),
          importador_cancelacion_motivo = 'Producto sin disponibilidad en el ajuste aceptado.',
          original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id, group_id),
          checkout_group_id = null,
          updated_at = now()
      where id = v_line.id;
    else
      v_ratio := v_line.qty_adjustment_offered::numeric / v_line.cantidad;
      update public.transaction_requests
      set checkout_group_id = case when additions <> '{}'::jsonb then group_id else checkout_group_id end,
          proposal_catalog_summary = null,
          qty_adjustment_proposal_id = null,
          qty_adjustment_status = 'aceptado',
          cantidad = v_line.qty_adjustment_offered,
          precio_total_usd = round(v_line.precio_total_usd * v_ratio, 4),
          precio_base_aliado_total = round(coalesce(v_line.precio_base_aliado_total, v_line.precio_total_usd) * v_ratio, 4),
          -- Preserve original supplier unit cost & frozen markup snapshots.
          precio_unitario_proveedor = v_line.precio_unitario_proveedor,
          precio_unitario_aliado = coalesce(
            v_line.precio_unitario_aliado,
            round(coalesce(v_line.precio_base_aliado_total, v_line.precio_total_usd) / v_line.cantidad, 6)
          ),
          total_ref = case when v_line.total_ref is not null then round(v_line.total_ref * v_ratio, 2) else null end,
          total_bs = case when v_line.total_bs is not null then round(v_line.total_bs * v_ratio, 2) else null end,
          updated_at = now()
      where id = v_line.id;
    end if;
  end loop;

  if v_anchor.id is null then
    raise exception 'La propuesta ya no está pendiente.';
  end if;

  if p_accept and v_anchor.qty_adjustment_offered = 0 and v_first_inserted_id is not null then
    select * into v_anchor from public.transaction_requests where id = v_first_inserted_id;
  end if;

  if p_accept then
    update public.order_reservation_proposals p
    set status = 'superseded'
    where p.importador_id = v_anchor.importador_id
      and p.status in ('pendiente', 'aceptada')
      and (
        (group_id is not null and p.checkout_group_id = group_id)
        or (group_id is null and p.anchor_request_id = v_anchor.id)
      );

    update public.transaction_requests tr
    set
      reserva_confirmada_at = null,
      reserva_vence_at = null,
      reserva_confirmada_por = null,
      reserva_nota = null,
      reserva_propuesta_id = null,
      reserva_propuesta_estado = null,
      reserva_propuesta_vence_at = null,
      reserva_propuesta_respondida_at = null,
      reserva_propuesta_rechazo_nota = null,
      updated_at = now()
    where tr.importador_id = v_anchor.importador_id
      and (
        tr.id = v_anchor.id
        or (
          group_id is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = group_id
        )
      )
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.reserva_propuesta_id is not null
        or tr.reserva_propuesta_estado is not null
        or tr.reserva_vence_at is not null
        or tr.reserva_confirmada_at is not null
      );
  end if;

  update public.order_proposal_catalog
  set status = case when p_accept then 'aceptado' else 'rechazado_aliado' end,
      responded_by = v_user,
      responded_at = now()
  where proposal_id = p_proposal_id;

  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, body, audience
  ) values (
    v_anchor.id, v_user, 'aliado',
    case when p_accept
      then 'La tienda aceptó el ajuste de cantidad. Las partidas fueron actualizadas.'
      else 'La tienda rechazó el ajuste de cantidad. Se conservan las cantidades originales para revisión de B2B Conecta.'
    end,
    'admin_aliado'
  );

  insert into public.notifications (
    user_id, title, body, type, related_id, channel_audience, dedup_key
  )
  select
    p.id,
    case when p_accept then 'Ajuste de cantidad aceptado' else 'Ajuste de cantidad rechazado' end,
    case when p_accept
      then 'El aliado aceptó el ajuste de cantidad. Las partidas quedaron actualizadas.'
      else 'El aliado rechazó el ajuste de cantidad. Las cantidades originales se conservan; decide cómo continuar.'
    end,
    'envio',
    v_anchor.id::text,
    'admin_aliado',
    'qty_adj_resp:' || p_proposal_id::text || ':' || p.id::text
  from public.profiles p
  where p.role = 'administrador';

  if p_accept then
    insert into public.notifications (
      user_id, title, body, type, related_id, channel_audience, dedup_key
    ) values (
      v_anchor.importador_id,
      'Ajuste de cantidad confirmado por B2B',
      'B2B Conecta confirmó las cantidades ajustadas del pedido.',
      'envio',
      v_anchor.id::text,
      'admin_importador',
      'qty_adj_imp_ok:' || p_proposal_id::text
    );
  end if;
end;
$function$;

-- 9. Defense-in-depth trigger on public.products to ensure custom_fields / discount_rules
--    can never persist synthetic published/markup override keys via bulk import or direct updates.
create or replace function public._products_strip_synthetic_pricing_keys ()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.custom_fields is not null and jsonb_typeof(new.custom_fields) = 'object' then
    new.custom_fields := new.custom_fields
      - 'publish_markup_pct'
      - 'platform_catalog_markup_pct'
      - 'porcentaje_publicacion'
      - 'markup_pct'
      - 'catalog_markup_pct'
      - 'published_price_usd'
      - 'published_sale_price_usd';
  end if;
  if new.discount_rules is not null and jsonb_typeof(new.discount_rules) = 'object' then
    new.discount_rules := new.discount_rules
      - 'catalog_markup_pct'
      - 'publish_markup_pct'
      - 'platform_catalog_markup_pct'
      - 'published_price_usd'
      - 'published_sale_price_usd'
      - 'published_list_unit_usd'
      - 'base_unit_usd'
      - 'checkout_ref_unit'
      - 'checkout_usd_unit';
  end if;
  return new;
end;
$$;

drop trigger if exists tr_products_strip_synthetic_pricing_keys on public.products;
create trigger tr_products_strip_synthetic_pricing_keys
  before insert or update of custom_fields, discount_rules
  on public.products
  for each row
  execute function public._products_strip_synthetic_pricing_keys ();
