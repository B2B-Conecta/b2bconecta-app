-- Promociones de productos con cantidades fijas configuradas por administración.
alter table public.promo_campaigns
  add column if not exists product_quantities jsonb not null default '{}'::jsonb;

create or replace function public.promo_product_quantities_ok(p jsonb)
returns boolean
language sql
immutable
as $$
  select jsonb_typeof(p) = 'object'
    and not exists (
      select 1
      from jsonb_each(p) e
      where e.key !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
         or jsonb_typeof(e.value) <> 'number'
         or (e.value #>> '{}')::numeric < 1
         or trunc((e.value #>> '{}')::numeric) <> (e.value #>> '{}')::numeric
    );
$$;

alter table public.promo_campaigns
  drop constraint if exists promo_campaigns_product_quantities_chk,
  drop constraint if exists promo_campaigns_action_type_chk,
  drop constraint if exists promo_campaigns_sponsor_rules_chk,
  drop constraint if exists promo_campaigns_destination_chk;

alter table public.promo_campaigns
  add constraint promo_campaigns_product_quantities_chk
    check (public.promo_product_quantities_ok(product_quantities)),
  add constraint promo_campaigns_action_type_chk
    check (action_type = any (array[
      'none'::text, 'filter_importer'::text, 'external_url'::text,
      'open_store'::text, 'open_product'::text, 'open_combo'::text
    ])),
  add constraint promo_campaigns_sponsor_rules_chk
    check (
      (sponsor_type = 'importador' and importador_id is not null
        and audience = 'aliado'
        and action_type = any (array[
          'none'::text, 'filter_importer'::text, 'open_store'::text,
          'open_product'::text, 'open_combo'::text
        ]))
      or (sponsor_type = 'tercero' and importador_id is null
        and audience = any (array['aliado'::text, 'importador'::text, 'ambos'::text])
        and action_type = any (array['none'::text, 'external_url'::text]))
    ),
  add constraint promo_campaigns_destination_chk
    check (
      (action_type = 'open_store' and importador_id is not null and product_id is null)
      or (action_type = 'open_product' and importador_id is not null and product_id is not null
        and product_quantities = '{}'::jsonb)
      or (action_type = 'open_combo' and importador_id is not null and product_id is not null
        and cardinality(coalesce(product_ids, '{}'::uuid[])) > 0
        and product_quantities <> '{}'::jsonb)
      or (action_type = any (array['none'::text, 'filter_importer'::text, 'external_url'::text])
        and product_id is null and product_quantities = '{}'::jsonb)
    );

create or replace function public.promo_campaigns_validate_destination()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_owner uuid;
  v_active boolean;
begin
  if new.action_type not in ('open_product', 'open_combo') then
    return new;
  end if;

  if new.action_type = 'open_product' then
    select p.owner_id, p.is_active into v_owner, v_active
    from public.products p where p.id = new.product_id;
    if v_owner is distinct from new.importador_id or v_active is not true then
      raise exception 'El producto debe estar publicado y pertenecer al proveedor'
        using errcode = '23514';
    end if;
    return new;
  end if;

  if exists (
    select 1
    from unnest(coalesce(new.product_ids, '{}'::uuid[])) as selected(id)
    left join public.products p on p.id = selected.id
    where p.id is null or p.owner_id is distinct from new.importador_id or p.is_active is not true
  ) then
    raise exception 'Todos los productos del combo deben estar publicados por el proveedor'
      using errcode = '23514';
  end if;
  if exists (
    select 1 from jsonb_object_keys(new.product_quantities) q(id)
    where not (q.id::uuid = any(coalesce(new.product_ids, '{}'::uuid[])))
  ) or exists (
    select 1 from unnest(coalesce(new.product_ids, '{}'::uuid[])) selected(id)
    where not (new.product_quantities ? selected.id::text)
  ) then
    raise exception 'Cada producto del combo debe tener una cantidad fija'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists promo_campaigns_validate_destination on public.promo_campaigns;
create trigger promo_campaigns_validate_destination
  before insert or update of action_type, importador_id, product_id, product_ids, product_quantities
  on public.promo_campaigns
  for each row execute function public.promo_campaigns_validate_destination();

create or replace function public.get_active_promo_campaigns_for_aliado()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', c.id,
        'display_title', c.display_title,
        'campaign_type', c.campaign_type,
        'image_public_url', coalesce(nullif(btrim(c.image_public_url), ''), nullif(btrim(c.mobile_image_public_url), '')),
        'mobile_image_public_url', c.mobile_image_public_url,
        'importador_id', c.importador_id,
        'product_id', c.product_id,
        'product_ids', to_jsonb(coalesce(c.product_ids, '{}'::uuid[])),
        'discount_percent', c.discount_percent,
        'product_discount_percents', coalesce(c.product_discount_percents, '{}'::jsonb),
        'product_quantities', coalesce(c.product_quantities, '{}'::jsonb),
        'starts_at', c.starts_at,
        'ends_at', c.ends_at,
        'action_type', c.action_type,
        'priority', c.priority,
        'sponsor_type', c.sponsor_type,
        'audience', c.audience,
        'advertiser_name', c.advertiser_name,
        'external_url', c.external_url
      ) order by c.priority desc, c.created_at desc
    ), '[]'::jsonb
  )
  from public.promo_campaigns c
  where c.is_active = true
    and public.promo_campaign_is_live(c.starts_at, c.ends_at)
    and public.promo_campaign_has_creative(c.image_public_url, c.mobile_image_public_url)
    and c.audience in ('aliado', 'ambos');
$$;

comment on column public.promo_campaigns.product_quantities is
  'Mapa product_id → unidades fijas de una campaña action_type=open_combo.';
