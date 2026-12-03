-- Precio promocional fijo del combo en divisas (USD).
-- Reemplaza la preferencia de visualización multi-moneda: el monto lo define admin.
alter table public.promo_campaigns
  add column if not exists combo_price_usd numeric(12, 2);

alter table public.promo_campaigns
  drop constraint if exists promo_campaigns_combo_price_usd_chk;

alter table public.promo_campaigns
  add constraint promo_campaigns_combo_price_usd_chk
  check (
    combo_price_usd is null
    or (combo_price_usd > 0 and combo_price_usd < 100000000)
  );

alter table public.promo_campaigns
  drop constraint if exists promo_campaigns_destination_chk;

alter table public.promo_campaigns
  add constraint promo_campaigns_destination_chk
  check (
    (action_type = 'open_store' and importador_id is not null and product_id is null
      and combo_price_usd is null)
    or (action_type = 'open_product' and importador_id is not null and product_id is not null
      and product_quantities = '{}'::jsonb and combo_price_usd is null)
    or (action_type = 'open_combo' and importador_id is not null and product_id is not null
      and cardinality(coalesce(product_ids, '{}'::uuid[])) > 0
      and product_quantities <> '{}'::jsonb
      and combo_price_usd is not null and combo_price_usd > 0)
    or (action_type = any (array['none'::text, 'filter_importer'::text, 'external_url'::text])
      and product_id is null and product_quantities = '{}'::jsonb
      and combo_price_usd is null)
  );

-- Combos existentes: moneda forzada a USD (divisas).
update public.promo_campaigns
set combo_currency_mode = 'usd'
where action_type = 'open_combo'
  and coalesce(combo_currency_mode, '') <> 'usd';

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
        'combo_currency_mode', 'usd',
        'combo_price_usd', c.combo_price_usd,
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

comment on column public.promo_campaigns.combo_price_usd is
  'Monto promocional fijo del combo en divisas (USD). Obligatorio si action_type=open_combo.';
