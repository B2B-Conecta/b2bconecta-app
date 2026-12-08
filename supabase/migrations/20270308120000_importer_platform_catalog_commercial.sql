-- Configuración comercial del importador bajo permisos de catálogo plataforma:
-- porcentaje de publicación global + atajo a envío incluido/aparte (reusa envio_tipo).

alter table public.profiles
  add column if not exists platform_catalog_markup_pct numeric not null default 0;

alter table public.profiles
  drop constraint if exists profiles_platform_catalog_markup_pct_chk;

alter table public.profiles
  add constraint profiles_platform_catalog_markup_pct_chk
  check (
    platform_catalog_markup_pct >= 0
    and platform_catalog_markup_pct <= 500
  );

comment on column public.profiles.platform_catalog_markup_pct is
  'Importador con permisos de catálogo plataforma: % sobre precio base publicado a tiendas.';

create or replace function public.importador_set_platform_catalog_commercial (
  p_markup_pct numeric,
  p_envio_tipo text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_markup numeric := coalesce(p_markup_pct, 0);
  v_tipo text := nullif(btrim(coalesce(p_envio_tipo, '')), '');
  v_publish boolean;
  v_segment boolean;
  v_min numeric;
  v_todos boolean;
  v_estados text[];
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  select
    coalesce(p.catalog_publish_as_platform, false),
    coalesce(p.source_supplier_segmentation, false),
    p.monto_minimo_envio_gratis,
    coalesce(p.envio_gratis_todos, false),
    coalesce(p.envio_gratis_estados, array[]::text[])
  into v_publish, v_segment, v_min, v_todos, v_estados
  from public.profiles p
  where p.id = v_uid
    and p.role = 'importador'
    and p.deactivated_at is null;

  if not found then
    raise exception 'Solo mayoristas activos' using errcode = '42501';
  end if;

  if not v_publish and not v_segment then
    raise exception 'Permisos de catálogo plataforma no habilitados'
      using errcode = '42501';
  end if;

  if v_markup < 0 or v_markup > 500 then
    raise exception 'Porcentaje fuera de rango (0–500)' using errcode = '22023';
  end if;

  if v_tipo is not null then
    v_tipo := upper(v_tipo);
    if v_tipo not in ('INCLUIDO', 'APARTE') then
      raise exception 'Condición de envío inválida' using errcode = '22023';
    end if;
  end if;

  update public.profiles
  set
    platform_catalog_markup_pct = round(v_markup, 2),
    envio_tipo = coalesce(v_tipo, envio_tipo)
  where id = v_uid;

  return jsonb_build_object(
    'platform_catalog_markup_pct', round(v_markup, 2),
    'envio_tipo', coalesce(v_tipo, (
      select envio_tipo from public.profiles where id = v_uid
    ))
  );
end;
$$;

comment on function public.importador_set_platform_catalog_commercial (numeric, text) is
  'Mayorista con permisos Admin: % de publicación global y/o envío incluido|aparte.';

revoke all on function public.importador_set_platform_catalog_commercial (numeric, text)
  from public;
grant execute on function public.importador_set_platform_catalog_commercial (numeric, text)
  to authenticated;
