alter table public.promo_campaigns
  add column if not exists offer_code text
  check (offer_code is null or char_length(btrim(offer_code)) between 1 and 60);

comment on column public.promo_campaigns.offer_code is
  'Código opcional compartido por las piezas publicitarias de una misma oferta.';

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
        'offer_code', c.offer_code,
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
