-- Blinda alta/actualización de profiles frente a auto-rol admin y auto-aprobación.
-- - INSERT sin privilegio: solo aliado|importador; acceso draft; KYC no aprobado.
-- - UPDATE sin privilegio: bloquea cambios de kyc_status / account_access_status / nota.
-- - RPCs legítimos de envío a revisión y aprobación admin llaman _allow_profile_privilege.

create or replace function public._profiles_privilege_guard ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_is_seed_owner boolean := false;
  v_email text;
  v_privilege_ok boolean := false;
  v_kyc text;
begin
  v_privilege_ok :=
    coalesce(current_setting('b2b.profile_privilege_ok', true), '') = '1';

  if tg_op = 'INSERT' then
    select lower(coalesce(u.email, ''))
      into v_email
    from auth.users u
    where u.id = new.id;

    if v_email is null or v_email = '' then
      v_email := lower(coalesce(auth.jwt () ->> 'email', ''));
    end if;

    v_is_seed_owner :=
      v_email in ('gimenopueyo@gmail.com', 'owner@motoconecta.seed')
      and not exists (
        select 1
        from public.profiles p
        where p.is_owner
      );

    if v_is_seed_owner then
      new.is_owner := true;
      new.role := 'administrador';
      if new.account_access_status is null
         or new.account_access_status in ('draft', 'pending_review') then
        new.account_access_status := 'active';
      end if;
      new.deactivated_at := null;
      new.deactivated_by := null;
    elsif v_privilege_ok then
      -- RPCs (owner_create_account, complete_entrepreneur_registration, etc.)
      null;
    else
      new.is_owner := false;
      new.deactivated_at := null;
      new.deactivated_by := null;

      if coalesce(new.role, '') not in ('aliado', 'importador') then
        raise exception 'Rol de perfil no permitido en el alta'
          using errcode = '42501';
      end if;

      -- Impide auto-aprobación / auto-activación en el INSERT del cliente.
      new.account_access_status := 'draft';
      new.account_review_note := null;
      v_kyc := lower(coalesce(nullif(btrim(new.kyc_status), ''), 'pendiente'));
      if v_kyc in ('aprobado', 'en_revision') then
        new.kyc_status := 'pendiente';
      elsif new.kyc_status is null or btrim(new.kyc_status) = '' then
        new.kyc_status := 'pendiente';
      end if;
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if not v_privilege_ok then
      if new.is_owner is distinct from old.is_owner
         or new.role is distinct from old.role
         or new.deactivated_at is distinct from old.deactivated_at
         or new.deactivated_by is distinct from old.deactivated_by then
        raise exception 'No autorizado a cambiar rol o privilegios de cuenta'
          using errcode = '42501';
      end if;

      if new.account_access_status is distinct from old.account_access_status
         or new.kyc_status is distinct from old.kyc_status
         or new.account_review_note is distinct from old.account_review_note then
        raise exception
          'No autorizado a cambiar el estado de aprobación de la cuenta'
          using errcode = '42501';
      end if;
    end if;
  end if;

  return new;
end;
$$;

revoke all on function public._profiles_privilege_guard () from public;
grant execute on function public._profiles_privilege_guard () to postgres, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- RPCs de revisión / aprobación: deben pasar el guard con privilegio explícito.
-- ---------------------------------------------------------------------------

create or replace function public.profile_submit_kyc_for_review ()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_role text;
  v_name text;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;

  select p.role, nullif(trim(p.business_name), '')
    into v_role, v_name
  from public.profiles p
  where p.id = v_uid;

  if v_role is null then
    raise exception 'Perfil no encontrado';
  end if;

  if v_role <> 'aliado'::text then
    raise exception 'Solo los aliados pueden enviar documentación KYC.';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = v_uid
      and p.terms_accepted_at is not null
      and nullif(trim(p.terms_version), '') is not null
  ) then
    raise exception 'Debe aceptar los términos y condiciones antes de enviar a revisión.';
  end if;

  if not public.profile_aliado_kyc_profile_complete (v_uid) then
    raise exception
      'Complete RIF, dirección fiscal (estado, ciudad, domicilio) y enlace de Google Maps en Mi perfil.';
  end if;

  if not public.profile_aliado_has_required_documents (v_uid) then
    raise exception
      'Suba foto de la tienda, cédula del propietario y registro mercantil antes de enviar a revisión.';
  end if;

  perform public._allow_profile_privilege ();

  update public.profiles
  set
    kyc_status = 'en_revision'::text,
    account_access_status = 'pending_review'::text,
    account_review_note = null
  where id = v_uid;

  update public.profile_documents
  set
    review_status = 'en_revision'::text,
    review_note = null,
    reviewed_at = null,
    reviewed_by = null
  where profile_id = v_uid
    and is_current = true
    and coalesce(review_status, 'pendiente') in ('pendiente'::text, 'rechazado'::text);

  perform public._notify_admins_kyc_review (v_uid, v_name, v_role);

  perform public.mc_insert_notification (
    v_uid,
    'Solicitud enviada a revisión',
    'MotoLink revisará su documentación. Le avisaremos en la app cuando haya novedades.',
    'kyc',
    v_uid::text
  );
end;
$$;

create or replace function public.admin_set_profile_kyc_status (
  p_profile_id uuid,
  p_status text,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_st text;
  v_note text := nullif(trim(p_note), '');
begin
  perform public._assert_administrador ();

  v_st := lower(trim(p_status));
  if v_st is null or v_st = '' then
    raise exception 'Estado KYC requerido';
  end if;

  if v_st not in ('pendiente', 'en_revision', 'aprobado', 'rechazado') then
    raise exception 'Estado KYC no válido';
  end if;

  select p.role into v_role
  from public.profiles p
  where p.id = p_profile_id;

  if v_role is null then
    raise exception 'Perfil no encontrado';
  end if;

  if v_role <> 'aliado'::text then
    raise exception 'KYC documental solo aplica a perfiles aliado';
  end if;

  perform public._allow_profile_privilege ();

  if v_st = 'aprobado' then
    update public.profiles
    set
      kyc_status = v_st,
      account_access_status = 'active'::text,
      account_review_note = null
    where id = p_profile_id;

    perform public.mc_insert_notification (
      p_profile_id,
      'Perfil validado',
      'Su acceso a MotoLink está habilitado. Ya puede operar en la plataforma.',
      'kyc',
      p_profile_id::text
    );
  elsif v_st = 'rechazado' then
    update public.profiles
    set
      kyc_status = v_st,
      account_access_status = 'rejected'::text,
      account_review_note = v_note
    where id = p_profile_id;

    perform public.mc_insert_notification (
      p_profile_id,
      'Documentación rechazada',
      coalesce(
        v_note,
        'Revise su expediente en Perfil y vuelva a enviar a revisión.'
      ),
      'kyc',
      p_profile_id::text
    );
  else
    update public.profiles
    set kyc_status = v_st
    where id = p_profile_id;
  end if;
end;
$$;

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

create or replace function public.admin_set_importador_account_access (
  p_profile_id uuid,
  p_status text,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
  v_st text;
  v_note text := nullif(trim(p_note), '');
begin
  perform public._assert_administrador ();

  v_st := lower(trim(p_status));
  if v_st is null or v_st = '' then
    raise exception 'Estado de acceso requerido';
  end if;

  if v_st in ('aprobado'::text, 'active'::text) then
    v_st := 'active';
  elsif v_st in ('rechazado'::text, 'rejected'::text) then
    v_st := 'rejected';
  else
    raise exception 'Estado no válido. Use aprobado o rechazado.';
  end if;

  select p.role into v_role
  from public.profiles p
  where p.id = p_profile_id;

  if v_role is null then
    raise exception 'Perfil no encontrado';
  end if;

  if v_role <> 'importador'::text then
    raise exception 'Esta acción solo aplica a perfiles importador (mayorista).';
  end if;

  perform public._allow_profile_privilege ();

  if v_st = 'active' then
    update public.profiles
    set
      account_access_status = 'active'::text,
      account_review_note = null
    where id = p_profile_id;

    perform public.mc_insert_notification (
      p_profile_id,
      'Perfil validado',
      'Su acceso a B2B Conecta está habilitado. Ya puede operar en la plataforma.',
      'kyc',
      p_profile_id::text
    );
  else
    if v_note is null then
      raise exception 'Indique el motivo del rechazo.';
    end if;

    update public.profiles
    set
      account_access_status = 'rejected'::text,
      account_review_note = v_note
    where id = p_profile_id;

    perform public.mc_insert_notification (
      p_profile_id,
      'Solicitud rechazada',
      v_note,
      'kyc',
      p_profile_id::text
    );
  end if;
end;
$$;

grant execute on function public.admin_set_importador_account_access (uuid, text, text) to authenticated;
