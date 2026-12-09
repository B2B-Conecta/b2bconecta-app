-- Evita 42P17: políticas de profiles no deben reentrar profiles/TR con RLS activo.
-- Helpers SECURITY DEFINER con row_security=off; contraparte usa el helper, no EXISTS inline.

create or replace function public._profiles_caller_is_admin ()
returns boolean
language sql
stable
security definer
set search_path = public
set row_security = off
as $$
  select exists (
    select 1
    from public.profiles me
    where me.id = auth.uid ()
      and me.role = 'administrador'
      and me.deactivated_at is null
      and coalesce(me.account_access_status, 'active') is distinct from 'rejected'
  );
$$;

create or replace function public._profiles_has_trade_relation (p_profile_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
set row_security = off
as $$
  select
    p_profile_id is not null
    and auth.uid () is not null
    and (
      exists (
        select 1
        from public.transaction_requests tr
        where (tr.aliado_id = auth.uid () and tr.importador_id = p_profile_id)
           or (tr.importador_id = auth.uid () and tr.aliado_id = p_profile_id)
      )
      or exists (
        select 1
        from public.store_supplier_threads t
        where (t.aliado_id = auth.uid () and t.importador_id = p_profile_id)
           or (t.importador_id = auth.uid () and t.aliado_id = p_profile_id)
      )
    );
$$;

drop policy if exists profiles_select_admin on public.profiles;
create policy profiles_select_admin
  on public.profiles
  for select
  to authenticated
  using ((select public._profiles_caller_is_admin ()));

drop policy if exists profiles_select_order_counterparty on public.profiles;
create policy profiles_select_order_counterparty
  on public.profiles
  for select
  to authenticated
  using ((select public._profiles_has_trade_relation (id)));

drop policy if exists profiles_select_chat_counterparty on public.profiles;
-- Cubierto por _profiles_has_trade_relation (pedidos + hilos). Evita doble evaluación.
-- (política eliminada a propósito)

-- get_my_profile / contact también sin RLS interno
create or replace function public.get_my_profile ()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
set row_security = off
as $$
declare
  v_uid uuid := auth.uid ();
  v_row jsonb;
begin
  if v_uid is null then
    return null;
  end if;
  select to_jsonb (p) into v_row
  from public.profiles p
  where p.id = v_uid;
  return v_row;
end;
$$;

create or replace function public.get_profiles_contact (p_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = public
set row_security = off
as $$
declare
  v_uid uuid := auth.uid ();
  v_admin boolean := public._profiles_caller_is_admin ();
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;
  if p_ids is null or coalesce(cardinality(p_ids), 0) = 0 then
    return '[]'::jsonb;
  end if;

  return coalesce(
    (
      select jsonb_agg (
        jsonb_build_object(
          'id', p.id,
          'rif', p.rif,
          'phone', p.phone,
          'direccion', p.direccion,
          'fiscal_maps_url', p.fiscal_maps_url,
          'latitude', p.latitude,
          'longitude', p.longitude,
          'legal_contact_name', p.legal_contact_name,
          'legal_contact_email', p.legal_contact_email,
          'legal_contact_phone', p.legal_contact_phone,
          'cedula', p.cedula,
          'pago_metodo_instrucciones', p.pago_metodo_instrucciones,
          'platform_catalog_markup_pct', p.platform_catalog_markup_pct
        )
        order by p.id
      )
      from public.profiles p
      where p.id = any (p_ids)
        and (
          p.id = v_uid
          or v_admin
          or public._profiles_has_trade_relation (p.id)
        )
    ),
    '[]'::jsonb
  );
end;
$$;

create or replace function public.admin_select_profiles ()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
set row_security = off
as $$
begin
  perform public._assert_administrador ();
  return coalesce(
    (select jsonb_agg (to_jsonb (p) order by p.created_at desc nulls last) from public.profiles p),
    '[]'::jsonb
  );
end;
$$;

notify pgrst, 'reload schema';
