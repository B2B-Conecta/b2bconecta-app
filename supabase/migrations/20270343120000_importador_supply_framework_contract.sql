-- Contrato Marco de Suministro B2B: aceptación formal del mayorista (importador).
-- Guarda la copia exacta (Storage), huella de datos, plantilla y timestamp de servidor.
-- La solicitud de ingreso exige una aceptación vigente alineada al negocio actual.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'supply-framework-contracts',
  'supply-framework-contracts',
  false,
  10485760,
  array['application/pdf']::text[]
)
on conflict (id) do update
set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create table if not exists public.importador_supply_contract_acceptances (
  id uuid primary key default gen_random_uuid (),
  profile_id uuid not null references public.profiles (id) on delete cascade,
  business_name text not null,
  rif text not null,
  acts_on_own_behalf boolean not null default false,
  representative_name text,
  representative_title text,
  template_version text not null,
  fingerprint text not null,
  storage_path text not null,
  presented_text text not null,
  accepted_at timestamptz not null default now (),
  accepted_by uuid not null references auth.users (id),
  superseded_at timestamptz
);

create unique index if not exists importador_supply_contract_active_fp_uidx
  on public.importador_supply_contract_acceptances (profile_id, fingerprint)
  where superseded_at is null;

create index if not exists importador_supply_contract_profile_idx
  on public.importador_supply_contract_acceptances (profile_id, accepted_at desc);

comment on table public.importador_supply_contract_acceptances is
  'Aceptaciones del Contrato Marco de Suministro. Conserva historial; '
  'una fila activa por (perfil, fingerprint).';

alter table public.importador_supply_contract_acceptances enable row level security;

drop policy if exists supply_contract_select_own_or_admin
  on public.importador_supply_contract_acceptances;
create policy supply_contract_select_own_or_admin
  on public.importador_supply_contract_acceptances
  for select
  to authenticated
  using (
    profile_id = auth.uid ()
    or exists (
      select 1
      from public.profiles p
      where p.id = auth.uid ()
        and p.role = 'administrador'
    )
  );

-- Storage: titular o admin.
drop policy if exists supply_framework_contracts_select on storage.objects;
create policy supply_framework_contracts_select
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'supply-framework-contracts'
    and (
      (storage.foldername (name))[1] = auth.uid ()::text
      or exists (
        select 1
        from public.profiles p
        where p.id = auth.uid ()
          and p.role = 'administrador'
      )
    )
  );

drop policy if exists supply_framework_contracts_insert on storage.objects;
create policy supply_framework_contracts_insert
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'supply-framework-contracts'
    and (storage.foldername (name))[1] = auth.uid ()::text
  );

create or replace function public.importador_has_valid_supply_contract (p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.importador_supply_contract_acceptances a
    join public.profiles p on p.id = a.profile_id
    where a.profile_id = p_uid
      and a.superseded_at is null
      and p.role = 'importador'
      and lower(trim(a.business_name)) = lower(trim(p.business_name))
      and upper(regexp_replace(trim(a.rif), '\s+', '', 'g'))
        = upper(regexp_replace(trim(p.rif), '\s+', '', 'g'))
  );
$$;

grant execute on function public.importador_has_valid_supply_contract (uuid)
  to authenticated;

create or replace function public.accept_importador_supply_contract (
  p_business_name text,
  p_rif text,
  p_acts_on_own_behalf boolean,
  p_representative_name text,
  p_representative_title text,
  p_template_version text,
  p_fingerprint text,
  p_storage_path text,
  p_presented_text text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_id uuid;
  v_name text := nullif(trim(p_business_name), '');
  v_rif text := nullif(trim(p_rif), '');
  v_fp text := nullif(trim(p_fingerprint), '');
  v_path text := nullif(trim(p_storage_path), '');
  v_text text := nullif(trim(p_presented_text), '');
  v_ver text := nullif(trim(p_template_version), '');
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  select p.role into v_role from public.profiles p where p.id = v_uid;
  if v_role is distinct from 'importador' then
    raise exception 'Solo mayoristas pueden aceptar el Contrato Marco.';
  end if;

  if v_name is null or v_rif is null or v_fp is null or v_path is null
     or v_text is null or v_ver is null then
    raise exception 'Faltan datos del contrato.';
  end if;

  if not coalesce(p_acts_on_own_behalf, false)
     and nullif(trim(p_representative_name), '') is null then
    raise exception 'Indique el representante del proveedor o marque que actúa en nombre propio.';
  end if;

  if (storage.foldername (v_path))[1] is distinct from v_uid::text then
    raise exception 'Ruta de almacenamiento inválida.';
  end if;

  -- Evita duplicados por reintento: misma huella activa → devolver existente.
  select a.id into v_id
  from public.importador_supply_contract_acceptances a
  where a.profile_id = v_uid
    and a.fingerprint = v_fp
    and a.superseded_at is null
  limit 1;

  if v_id is not null then
    return v_id;
  end if;

  -- Invalida aceptaciones activas previas del mismo perfil (datos/plantilla distintos).
  update public.importador_supply_contract_acceptances
  set superseded_at = now ()
  where profile_id = v_uid
    and superseded_at is null;

  insert into public.importador_supply_contract_acceptances (
    profile_id,
    business_name,
    rif,
    acts_on_own_behalf,
    representative_name,
    representative_title,
    template_version,
    fingerprint,
    storage_path,
    presented_text,
    accepted_by
  )
  values (
    v_uid,
    v_name,
    v_rif,
    coalesce(p_acts_on_own_behalf, false),
    case
      when coalesce(p_acts_on_own_behalf, false) then null
      else nullif(trim(p_representative_name), '')
    end,
    case
      when coalesce(p_acts_on_own_behalf, false) then null
      else nullif(trim(p_representative_title), '')
    end,
    v_ver,
    v_fp,
    v_path,
    v_text,
    v_uid
  )
  returning id into v_id;

  return v_id;
end;
$$;

grant execute on function public.accept_importador_supply_contract (
  text, text, boolean, text, text, text, text, text, text
) to authenticated;

create or replace function public.get_importador_supply_contract_acceptance (
  p_profile_id uuid default null
)
returns table (
  id uuid,
  profile_id uuid,
  business_name text,
  rif text,
  acts_on_own_behalf boolean,
  representative_name text,
  representative_title text,
  template_version text,
  fingerprint text,
  storage_path text,
  accepted_at timestamptz,
  accepted_by uuid
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_target uuid := coalesce(p_profile_id, auth.uid ());
  v_is_admin boolean;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  select exists (
    select 1 from public.profiles p
    where p.id = v_uid and p.role = 'administrador'
  ) into v_is_admin;

  if v_target <> v_uid and not v_is_admin then
    raise exception 'No autorizado';
  end if;

  return query
  select
    a.id,
    a.profile_id,
    a.business_name,
    a.rif,
    a.acts_on_own_behalf,
    a.representative_name,
    a.representative_title,
    a.template_version,
    a.fingerprint,
    a.storage_path,
    a.accepted_at,
    a.accepted_by
  from public.importador_supply_contract_acceptances a
  where a.profile_id = v_target
    and a.superseded_at is null
  order by a.accepted_at desc
  limit 1;
end;
$$;

grant execute on function public.get_importador_supply_contract_acceptance (uuid)
  to authenticated;

create or replace function public.profile_submit_importador_for_review ()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_name text;
  v_access text;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  select p.role, nullif(trim(p.business_name), ''), p.account_access_status
    into v_role, v_name, v_access
  from public.profiles p
  where p.id = v_uid;

  if v_role is null then
    raise exception 'Perfil no encontrado';
  end if;

  if v_role <> 'importador'::text then
    raise exception 'Solo los mayoristas (importador) pueden enviar esta solicitud.';
  end if;

  if v_access is not null
     and v_access not in ('draft'::text, 'rejected'::text) then
    raise exception 'La solicitud ya fue enviada o el acceso ya está habilitado.';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = v_uid
      and p.terms_accepted_at is not null
      and nullif(trim(p.terms_version), '') is not null
  ) then
    raise exception
      'Debe aceptar los términos y condiciones antes de enviar a revisión.';
  end if;

  if not public.profile_importador_profile_complete (v_uid) then
    raise exception
      'Complete nombre comercial, RIF, dirección fiscal, Maps y referencia legal (nombre, correo y teléfono).';
  end if;

  if not public.importador_has_valid_supply_contract (v_uid) then
    raise exception
      'Debe generar y aceptar el Contrato Marco de Suministro B2B con los datos vigentes del negocio.';
  end if;

  perform public._allow_profile_privilege ();

  update public.profiles
  set
    account_access_status = 'pending_review'::text,
    account_review_note = null
  where id = v_uid;

  perform public._notify_admins_kyc_review (v_uid, v_name, v_role);

  perform public.mc_insert_notification (
    v_uid,
    'Solicitud enviada a revisión',
    'B2B Conecta revisará su registro de mayorista. Le avisaremos en la app cuando haya novedades.',
    'kyc',
    v_uid::text
  );
end;
$$;

grant execute on function public.profile_submit_importador_for_review () to authenticated;
