-- Tasa BCV global: metadatos de fuente/método y validación de rango en admin_set_tasa_bcv.
-- Idempotente. No altera snapshots ni totales de pedidos históricos (transaction_requests).

alter table public.app_global_config
  add column if not exists update_source text;

comment on column public.app_global_config.update_source is
  'Origen o método de la última actualización (ej. manual, sync_bcv, cron_bcv).';

-- Reemplaza firma de 1 argumento por firma compatible con valores por defecto
-- para guardar fuente y fecha valor atómicamente desde la RPC autorizada.
drop function if exists public.admin_set_tasa_bcv (numeric);

create or replace function public.admin_set_tasa_bcv (
  p_tasa numeric,
  p_source text default 'manual',
  p_effective_date text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_source text;
  v_fecha text;
begin
  perform public._assert_administrador ();

  if p_tasa is null
     or p_tasa = 'NaN'::numeric
     or p_tasa <= 0
     or p_tasa > 10000000 then
    raise exception 'La tasa BCV debe ser un número positivo dentro de un rango válido (mayor a 0 y hasta 10.000.000).';
  end if;

  v_source := lower(btrim(coalesce(p_source, 'manual')));
  if v_source = '' then
    v_source := 'manual';
  end if;
  if v_source not in ('manual', 'sync_bcv') then
    raise exception 'Fuente de actualización de tasa BCV inválida.';
  end if;

  if v_source = 'manual' then
    v_fecha := null;
  else
    v_fecha := nullif(btrim(coalesce(p_effective_date, '')), '');
  end if;

  insert into public.app_global_config (
    key,
    value_numeric,
    value_text,
    update_source,
    updated_at,
    updated_by
  )
  values (
    'tasa_bcv',
    p_tasa,
    v_fecha,
    v_source,
    now (),
    auth.uid ()
  )
  on conflict (key) do update
  set
    value_numeric = excluded.value_numeric,
    value_text = excluded.value_text,
    update_source = excluded.update_source,
    updated_at = excluded.updated_at,
    updated_by = excluded.updated_by;
end;
$$;

comment on function public.admin_set_tasa_bcv (numeric, text, text) is
  'Admin: actualiza tasa_bcv global con validación de rol/rango y fuente (manual o sync_bcv). No altera pedidos históricos.';

revoke all on function public.admin_set_tasa_bcv (numeric, text, text) from public;
revoke all on function public.admin_set_tasa_bcv (numeric, text, text) from anon;
grant execute on function public.admin_set_tasa_bcv (numeric, text, text) to authenticated;

-- Mantener service_upsert_tasa_bcv coherente registrando update_source = 'cron_bcv'.
create or replace function public.service_upsert_tasa_bcv (
  p_tasa numeric,
  p_effective_date text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_prev numeric;
  v_fecha text;
begin
  if coalesce(auth.jwt () ->> 'role', '') is distinct from 'service_role'
     and coalesce(
       current_setting('request.jwt.claim.role', true),
       ''
     ) is distinct from 'service_role' then
    raise exception 'solo service_role puede sincronizar la tasa BCV automáticamente';
  end if;

  if p_tasa is null
     or p_tasa = 'NaN'::numeric
     or p_tasa <= 0
     or p_tasa > 10000000 then
    raise exception 'La tasa BCV debe ser un número mayor que cero.';
  end if;

  select c.value_numeric
    into v_prev
  from public.app_global_config c
  where c.key = 'tasa_bcv';

  v_fecha := nullif(btrim(coalesce(p_effective_date, '')), '');

  insert into public.app_global_config (
    key,
    value_numeric,
    value_text,
    update_source,
    updated_at,
    updated_by
  )
  values (
    'tasa_bcv',
    p_tasa,
    v_fecha,
    'cron_bcv',
    now (),
    null
  )
  on conflict (key) do update
  set
    value_numeric = excluded.value_numeric,
    value_text = coalesce(excluded.value_text, public.app_global_config.value_text),
    update_source = excluded.update_source,
    updated_at = excluded.updated_at,
    updated_by = null;

  return jsonb_build_object(
    'previous', v_prev,
    'tasa', p_tasa,
    'effective_date', v_fecha,
    'changed',
      v_prev is null
      or abs(v_prev - p_tasa) > 0.00005
  );
end;
$$;

comment on function public.service_upsert_tasa_bcv (numeric, text) is
  'service_role: actualiza tasa_bcv desde el boletín BCV (cron) sin disparar la notificación diaria.';

revoke all on function public.service_upsert_tasa_bcv (numeric, text) from public;
revoke all on function public.service_upsert_tasa_bcv (numeric, text) from anon;
revoke all on function public.service_upsert_tasa_bcv (numeric, text) from authenticated;
grant execute on function public.service_upsert_tasa_bcv (numeric, text) to service_role;
