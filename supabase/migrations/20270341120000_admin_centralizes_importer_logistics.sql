-- Centraliza configuración de envíos/retiros en Administración.
-- Motivo: el Importador ya no configura transportistas, puntos de retiro ni
-- política de envío; B2B Conecta lo gestiona. Impacto: Checkout/Pedidos siguen
-- usando snapshots y asignaciones Admin por pedido; históricos se conservan.
-- Las RPC antiguas del Importador quedan bloqueadas; Admin usa admin_* con
-- p_importador_id.

create or replace function public._assert_admin_importador_target (
  p_importador_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._assert_administrador ();
  if p_importador_id is null then
    raise exception 'Indique el proveedor.'
      using errcode = '22023';
  end if;
  if not exists (
    select 1
    from public.profiles p
    where p.id = p_importador_id
      and p.role = 'importador'
  ) then
    raise exception 'El proveedor indicado no existe o no es importador.'
      using errcode = '22023';
  end if;
  return p_importador_id;
end;
$$;

revoke all on function public._assert_admin_importador_target (uuid) from public;
grant execute on function public._assert_admin_importador_target (uuid)
  to authenticated, service_role;

create or replace function public._raise_importer_logistics_centralized ()
returns void
language plpgsql
immutable
as $$
begin
  raise exception
    'La configuración de envíos y retiro la gestiona B2B Conecta.'
    using errcode = '42501';
end;
$$;

-- ---------------------------------------------------------------------------
-- Bloquear escrituras del Importador (mismas firmas; cuerpo denegado)
-- ---------------------------------------------------------------------------
create or replace function public.create_importer_carrier (
  p_company_name text,
  p_contact_phone text,
  p_contact_name text default null,
  p_contact_email text default null,
  p_contact_whatsapp text default null,
  p_coverage_estados text[] default '{}'::text[],
  p_coverage_ciudades text[] default '{}'::text[],
  p_coverage_notes text default null,
  p_base_estado text default null,
  p_base_ciudad text default null,
  p_base_latitude numeric default null,
  p_base_longitude numeric default null,
  p_base_maps_url text default null,
  p_accepted_pago_metodos text[] default '{}'::text[],
  p_pago_metodo_instrucciones jsonb default '{}'::jsonb,
  p_flete_pago_modo text default 'incluido_factura',
  p_eta_base_hours numeric default 24,
  p_eta_hours_per_km numeric default 0.15,
  p_max_coverage_km numeric default null,
  p_flat_fee_usd numeric default null,
  p_price_per_km_usd numeric default null,
  p_notes text default null,
  p_sort_order integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
  return null;
end;
$$;

create or replace function public.update_importer_carrier (
  p_carrier_id uuid,
  p_company_name text,
  p_contact_phone text,
  p_contact_name text default null,
  p_contact_email text default null,
  p_contact_whatsapp text default null,
  p_coverage_estados text[] default '{}'::text[],
  p_coverage_ciudades text[] default '{}'::text[],
  p_coverage_notes text default null,
  p_base_estado text default null,
  p_base_ciudad text default null,
  p_base_latitude numeric default null,
  p_base_longitude numeric default null,
  p_base_maps_url text default null,
  p_accepted_pago_metodos text[] default '{}'::text[],
  p_pago_metodo_instrucciones jsonb default '{}'::jsonb,
  p_flete_pago_modo text default 'incluido_factura',
  p_eta_base_hours numeric default 24,
  p_eta_hours_per_km numeric default 0.15,
  p_max_coverage_km numeric default null,
  p_flat_fee_usd numeric default null,
  p_price_per_km_usd numeric default null,
  p_notes text default null,
  p_is_active boolean default true,
  p_sort_order integer default 0
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
end;
$$;

create or replace function public.delete_importer_carrier (p_carrier_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
end;
$$;

create or replace function public.create_importer_carrier_driver (
  p_carrier_id uuid,
  p_driver_name text,
  p_contact_phone text default null,
  p_license_id text default null,
  p_notes text default null,
  p_sort_order integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
  return null;
end;
$$;

create or replace function public.update_importer_carrier_driver (
  p_driver_id uuid,
  p_driver_name text,
  p_contact_phone text default null,
  p_license_id text default null,
  p_notes text default null,
  p_is_active boolean default true,
  p_sort_order integer default 0
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
end;
$$;

create or replace function public.delete_importer_carrier_driver (p_driver_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
end;
$$;

create or replace function public.upsert_importer_pickup_location (
  p_id uuid default null,
  p_label text default null,
  p_estado text default null,
  p_ciudad text default null,
  p_direccion text default null,
  p_latitude numeric default null,
  p_longitude numeric default null,
  p_maps_url text default null,
  p_contact_name text default null,
  p_contact_phone text default null,
  p_is_active boolean default true,
  p_is_default boolean default false,
  p_sort_order integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
  return null;
end;
$$;

create or replace function public.set_importer_default_pickup_preferences (
  p_mode text,
  p_pickup_location_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
end;
$$;

create or replace function public.set_customer_pickup_offer (
  p_location_id uuid,
  p_enabled boolean,
  p_instructions text default ''
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
end;
$$;

create or replace function public.importador_set_envio_politica_web (
  p_tipo text,
  p_monto_minimo numeric,
  p_gratis_todos boolean,
  p_gratis_estados text[]
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
end;
$$;

create or replace function public.importador_set_envio_politica (
  p_tipo text,
  p_monto_minimo numeric,
  p_transportistas text[]
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._raise_importer_logistics_centralized ();
end;
$$;

-- ---------------------------------------------------------------------------
-- Admin: listados y mutaciones por proveedor
-- ---------------------------------------------------------------------------
create or replace function public.admin_list_importer_carriers (
  p_importador_id uuid
)
returns setof public.importer_carriers
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);
  return query
  select c.*
  from public.importer_carriers c
  where c.importador_id = v_imp
  order by c.sort_order, c.company_name;
end;
$$;

grant execute on function public.admin_list_importer_carriers (uuid) to authenticated;

create or replace function public.admin_create_importer_carrier (
  p_importador_id uuid,
  p_company_name text,
  p_contact_phone text,
  p_contact_name text default null,
  p_contact_email text default null,
  p_contact_whatsapp text default null,
  p_coverage_estados text[] default '{}'::text[],
  p_coverage_ciudades text[] default '{}'::text[],
  p_coverage_notes text default null,
  p_base_estado text default null,
  p_base_ciudad text default null,
  p_base_latitude numeric default null,
  p_base_longitude numeric default null,
  p_base_maps_url text default null,
  p_accepted_pago_metodos text[] default '{}'::text[],
  p_pago_metodo_instrucciones jsonb default '{}'::jsonb,
  p_flete_pago_modo text default 'incluido_factura',
  p_eta_base_hours numeric default 24,
  p_eta_hours_per_km numeric default 0.15,
  p_max_coverage_km numeric default null,
  p_flat_fee_usd numeric default null,
  p_price_per_km_usd numeric default null,
  p_notes text default null,
  p_sort_order integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
  v_id uuid;
  v_metodos text[];
  v_instr jsonb;
  v_flete text;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);

  if char_length(trim(coalesce(p_company_name, ''))) < 2 then
    raise exception 'Indique el nombre de la empresa de transporte.';
  end if;
  if char_length(trim(coalesce(p_contact_phone, ''))) < 6 then
    raise exception 'Indique un teléfono de contacto válido.';
  end if;

  v_metodos := public.motoconecta_sanitize_pago_metodos (p_accepted_pago_metodos);
  v_instr := public.motoconecta_sanitize_carrier_pago_instrucciones (
    p_pago_metodo_instrucciones,
    v_metodos
  );
  v_flete := coalesce(nullif(trim(p_flete_pago_modo), ''), 'incluido_factura');
  if v_flete not in ('incluido_factura', 'pago_separado') then
    raise exception 'Modo de pago del flete no válido.';
  end if;

  insert into public.importer_carriers (
    importador_id, company_name, contact_name, contact_phone, contact_email,
    contact_whatsapp, coverage_estados, coverage_ciudades, coverage_notes,
    base_estado, base_ciudad, base_latitude, base_longitude, base_maps_url,
    accepted_pago_metodos, pago_metodo_instrucciones, flete_pago_modo,
    eta_base_hours, eta_hours_per_km, max_coverage_km, flat_fee_usd,
    price_per_km_usd, notes, sort_order
  ) values (
    v_imp, trim(p_company_name),
    nullif(trim(coalesce(p_contact_name, '')), ''),
    trim(p_contact_phone),
    nullif(trim(coalesce(p_contact_email, '')), ''),
    nullif(trim(coalesce(p_contact_whatsapp, '')), ''),
    coalesce(p_coverage_estados, '{}'::text[]),
    coalesce(p_coverage_ciudades, '{}'::text[]),
    nullif(trim(coalesce(p_coverage_notes, '')), ''),
    nullif(trim(coalesce(p_base_estado, '')), ''),
    nullif(trim(coalesce(p_base_ciudad, '')), ''),
    p_base_latitude, p_base_longitude,
    nullif(trim(coalesce(p_base_maps_url, '')), ''),
    v_metodos, v_instr, v_flete,
    coalesce(p_eta_base_hours, 24), coalesce(p_eta_hours_per_km, 0.15),
    p_max_coverage_km, p_flat_fee_usd, p_price_per_km_usd,
    nullif(trim(coalesce(p_notes, '')), ''),
    coalesce(p_sort_order, 0)
  )
  returning id into v_id;

  return v_id;
end;
$$;

grant execute on function public.admin_create_importer_carrier (
  uuid, text, text, text, text, text, text[], text[], text, text, text,
  numeric, numeric, text, text[], jsonb, text, numeric, numeric, numeric,
  numeric, numeric, text, integer
) to authenticated;

create or replace function public.admin_update_importer_carrier (
  p_importador_id uuid,
  p_carrier_id uuid,
  p_company_name text,
  p_contact_phone text,
  p_contact_name text default null,
  p_contact_email text default null,
  p_contact_whatsapp text default null,
  p_coverage_estados text[] default '{}'::text[],
  p_coverage_ciudades text[] default '{}'::text[],
  p_coverage_notes text default null,
  p_base_estado text default null,
  p_base_ciudad text default null,
  p_base_latitude numeric default null,
  p_base_longitude numeric default null,
  p_base_maps_url text default null,
  p_accepted_pago_metodos text[] default '{}'::text[],
  p_pago_metodo_instrucciones jsonb default '{}'::jsonb,
  p_flete_pago_modo text default 'incluido_factura',
  p_eta_base_hours numeric default 24,
  p_eta_hours_per_km numeric default 0.15,
  p_max_coverage_km numeric default null,
  p_flat_fee_usd numeric default null,
  p_price_per_km_usd numeric default null,
  p_notes text default null,
  p_is_active boolean default true,
  p_sort_order integer default 0
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
  v_metodos text[];
  v_instr jsonb;
  v_flete text;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);

  if char_length(trim(coalesce(p_company_name, ''))) < 2 then
    raise exception 'Indique el nombre de la empresa de transporte.';
  end if;
  if char_length(trim(coalesce(p_contact_phone, ''))) < 6 then
    raise exception 'Indique un teléfono de contacto válido.';
  end if;

  v_metodos := public.motoconecta_sanitize_pago_metodos (p_accepted_pago_metodos);
  v_instr := public.motoconecta_sanitize_carrier_pago_instrucciones (
    p_pago_metodo_instrucciones,
    v_metodos
  );
  v_flete := coalesce(nullif(trim(p_flete_pago_modo), ''), 'incluido_factura');
  if v_flete not in ('incluido_factura', 'pago_separado') then
    raise exception 'Modo de pago del flete no válido.';
  end if;

  update public.importer_carriers c
  set
    company_name = trim(p_company_name),
    contact_name = nullif(trim(coalesce(p_contact_name, '')), ''),
    contact_phone = trim(p_contact_phone),
    contact_email = nullif(trim(coalesce(p_contact_email, '')), ''),
    contact_whatsapp = nullif(trim(coalesce(p_contact_whatsapp, '')), ''),
    coverage_estados = coalesce(p_coverage_estados, '{}'::text[]),
    coverage_ciudades = coalesce(p_coverage_ciudades, '{}'::text[]),
    coverage_notes = nullif(trim(coalesce(p_coverage_notes, '')), ''),
    base_estado = nullif(trim(coalesce(p_base_estado, '')), ''),
    base_ciudad = nullif(trim(coalesce(p_base_ciudad, '')), ''),
    base_latitude = p_base_latitude,
    base_longitude = p_base_longitude,
    base_maps_url = nullif(trim(coalesce(p_base_maps_url, '')), ''),
    accepted_pago_metodos = v_metodos,
    pago_metodo_instrucciones = v_instr,
    flete_pago_modo = v_flete,
    eta_base_hours = coalesce(p_eta_base_hours, 24),
    eta_hours_per_km = coalesce(p_eta_hours_per_km, 0.15),
    max_coverage_km = p_max_coverage_km,
    flat_fee_usd = p_flat_fee_usd,
    price_per_km_usd = p_price_per_km_usd,
    notes = nullif(trim(coalesce(p_notes, '')), ''),
    is_active = coalesce(p_is_active, true),
    sort_order = coalesce(p_sort_order, 0)
  where c.id = p_carrier_id
    and c.importador_id = v_imp;

  if not found then
    raise exception 'Transportista no encontrado o sin permiso.';
  end if;
end;
$$;

grant execute on function public.admin_update_importer_carrier (
  uuid, uuid, text, text, text, text, text, text[], text[], text, text, text,
  numeric, numeric, text, text[], jsonb, text, numeric, numeric, numeric,
  numeric, numeric, text, boolean, integer
) to authenticated;

create or replace function public.admin_delete_importer_carrier (
  p_importador_id uuid,
  p_carrier_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);
  update public.importer_carriers c
  set is_active = false
  where c.id = p_carrier_id
    and c.importador_id = v_imp;
  if not found then
    raise exception 'Transportista no encontrado o sin permiso.';
  end if;
end;
$$;

grant execute on function public.admin_delete_importer_carrier (uuid, uuid)
  to authenticated;

create or replace function public.admin_list_importer_carrier_drivers (
  p_importador_id uuid,
  p_carrier_id uuid
)
returns setof public.importer_carrier_drivers
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);
  if not exists (
    select 1 from public.importer_carriers c
    where c.id = p_carrier_id and c.importador_id = v_imp
  ) then
    raise exception 'Transportista no encontrado o sin permiso.';
  end if;
  return query
  select d.*
  from public.importer_carrier_drivers d
  where d.carrier_id = p_carrier_id
  order by d.sort_order, d.driver_name;
end;
$$;

grant execute on function public.admin_list_importer_carrier_drivers (uuid, uuid)
  to authenticated;

create or replace function public.admin_create_importer_carrier_driver (
  p_importador_id uuid,
  p_carrier_id uuid,
  p_driver_name text,
  p_contact_phone text default null,
  p_license_id text default null,
  p_notes text default null,
  p_sort_order integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
  v_id uuid;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);
  if not exists (
    select 1 from public.importer_carriers c
    where c.id = p_carrier_id and c.importador_id = v_imp
  ) then
    raise exception 'Transportista no encontrado o sin permiso.';
  end if;
  if char_length(trim(coalesce(p_driver_name, ''))) < 2 then
    raise exception 'Indique el nombre del conductor.';
  end if;
  insert into public.importer_carrier_drivers (
    carrier_id, driver_name, contact_phone, license_id, notes, sort_order
  ) values (
    p_carrier_id,
    trim(p_driver_name),
    nullif(trim(coalesce(p_contact_phone, '')), ''),
    nullif(trim(coalesce(p_license_id, '')), ''),
    nullif(trim(coalesce(p_notes, '')), ''),
    coalesce(p_sort_order, 0)
  )
  returning id into v_id;
  return v_id;
end;
$$;

grant execute on function public.admin_create_importer_carrier_driver (
  uuid, uuid, text, text, text, text, integer
) to authenticated;

create or replace function public.admin_update_importer_carrier_driver (
  p_importador_id uuid,
  p_driver_id uuid,
  p_driver_name text,
  p_contact_phone text default null,
  p_license_id text default null,
  p_notes text default null,
  p_is_active boolean default true,
  p_sort_order integer default 0
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);
  if char_length(trim(coalesce(p_driver_name, ''))) < 2 then
    raise exception 'Indique el nombre del conductor.';
  end if;
  update public.importer_carrier_drivers d
  set
    driver_name = trim(p_driver_name),
    contact_phone = nullif(trim(coalesce(p_contact_phone, '')), ''),
    license_id = nullif(trim(coalesce(p_license_id, '')), ''),
    notes = nullif(trim(coalesce(p_notes, '')), ''),
    is_active = coalesce(p_is_active, true),
    sort_order = coalesce(p_sort_order, 0)
  from public.importer_carriers c
  where d.id = p_driver_id
    and d.carrier_id = c.id
    and c.importador_id = v_imp;
  if not found then
    raise exception 'Conductor no encontrado o sin permiso.';
  end if;
end;
$$;

grant execute on function public.admin_update_importer_carrier_driver (
  uuid, uuid, text, text, text, text, boolean, integer
) to authenticated;

create or replace function public.admin_delete_importer_carrier_driver (
  p_importador_id uuid,
  p_driver_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);
  update public.importer_carrier_drivers d
  set is_active = false
  from public.importer_carriers c
  where d.id = p_driver_id
    and d.carrier_id = c.id
    and c.importador_id = v_imp;
  if not found then
    raise exception 'Conductor no encontrado o sin permiso.';
  end if;
end;
$$;

grant execute on function public.admin_delete_importer_carrier_driver (uuid, uuid)
  to authenticated;

create or replace function public.admin_list_importer_pickup_locations (
  p_importador_id uuid
)
returns setof public.importer_pickup_locations
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);
  return query
  select l.*
  from public.importer_pickup_locations l
  where l.importador_id = v_imp
  order by l.sort_order, l.label;
end;
$$;

grant execute on function public.admin_list_importer_pickup_locations (uuid)
  to authenticated;

create or replace function public.admin_upsert_importer_pickup_location (
  p_importador_id uuid,
  p_id uuid default null,
  p_label text default null,
  p_estado text default null,
  p_ciudad text default null,
  p_direccion text default null,
  p_latitude numeric default null,
  p_longitude numeric default null,
  p_maps_url text default null,
  p_contact_name text default null,
  p_contact_phone text default null,
  p_is_active boolean default true,
  p_is_default boolean default false,
  p_sort_order integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
  v_id uuid;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);

  if char_length(trim(coalesce(p_label, ''))) < 2 then
    raise exception 'Indique un nombre para la ubicación.';
  end if;
  if char_length(trim(coalesce(p_direccion, ''))) < 5 then
    raise exception 'Indique la dirección de la ubicación.';
  end if;

  if p_is_default then
    update public.importer_pickup_locations
    set is_default = false, updated_at = now()
    where importador_id = v_imp;
  end if;

  if p_id is not null then
    update public.importer_pickup_locations l
    set
      label = trim(p_label),
      estado = nullif(trim(coalesce(p_estado, '')), ''),
      ciudad = nullif(trim(coalesce(p_ciudad, '')), ''),
      direccion = trim(p_direccion),
      latitude = p_latitude,
      longitude = p_longitude,
      maps_url = nullif(trim(coalesce(p_maps_url, '')), ''),
      contact_name = nullif(trim(coalesce(p_contact_name, '')), ''),
      contact_phone = nullif(trim(coalesce(p_contact_phone, '')), ''),
      is_active = coalesce(p_is_active, true),
      is_default = coalesce(p_is_default, false),
      sort_order = coalesce(p_sort_order, 0),
      updated_at = now()
    where l.id = p_id
      and l.importador_id = v_imp
    returning l.id into v_id;
    if v_id is null then
      raise exception 'Ubicación no encontrada.';
    end if;
  else
    insert into public.importer_pickup_locations (
      importador_id, label, estado, ciudad, direccion, latitude, longitude,
      maps_url, contact_name, contact_phone, is_active, is_default, sort_order
    ) values (
      v_imp, trim(p_label),
      nullif(trim(coalesce(p_estado, '')), ''),
      nullif(trim(coalesce(p_ciudad, '')), ''),
      trim(p_direccion), p_latitude, p_longitude,
      nullif(trim(coalesce(p_maps_url, '')), ''),
      nullif(trim(coalesce(p_contact_name, '')), ''),
      nullif(trim(coalesce(p_contact_phone, '')), ''),
      coalesce(p_is_active, true), coalesce(p_is_default, false),
      coalesce(p_sort_order, 0)
    )
    returning id into v_id;
  end if;
  return v_id;
end;
$$;

grant execute on function public.admin_upsert_importer_pickup_location (
  uuid, uuid, text, text, text, text, numeric, numeric, text, text, text,
  boolean, boolean, integer
) to authenticated;

create or replace function public.admin_set_importer_default_pickup_preferences (
  p_importador_id uuid,
  p_mode text,
  p_pickup_location_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
  v_mode text;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);
  v_mode := coalesce(nullif(trim(p_mode), ''), 'warehouse');
  if v_mode not in ('warehouse', 'alternate') then
    raise exception 'Modo de recolección por defecto no válido.';
  end if;
  if v_mode = 'alternate' then
    if p_pickup_location_id is null then
      raise exception 'Seleccione una ubicación alterna por defecto.';
    end if;
    if not exists (
      select 1 from public.importer_pickup_locations l
      where l.id = p_pickup_location_id
        and l.importador_id = v_imp
        and l.is_active
    ) then
      raise exception 'Ubicación no válida para este proveedor.';
    end if;
  end if;
  update public.profiles
  set
    default_pickup_location_mode = v_mode,
    default_pickup_location_id =
      case when v_mode = 'alternate' then p_pickup_location_id else null end
  where id = v_imp;
end;
$$;

grant execute on function public.admin_set_importer_default_pickup_preferences (
  uuid, text, uuid
) to authenticated;

create or replace function public.admin_set_customer_pickup_offer (
  p_importador_id uuid,
  p_location_id uuid,
  p_enabled boolean,
  p_instructions text default ''
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);
  update public.importer_pickup_locations l
  set
    customer_pickup_enabled = coalesce(p_enabled, false),
    customer_pickup_instructions = nullif(trim(coalesce(p_instructions, '')), ''),
    updated_at = now()
  where l.id = p_location_id
    and l.importador_id = v_imp;
  if not found then
    raise exception 'Ubicación no encontrada.';
  end if;
end;
$$;

grant execute on function public.admin_set_customer_pickup_offer (
  uuid, uuid, boolean, text
) to authenticated;

create or replace function public.admin_set_envio_politica_web (
  p_importador_id uuid,
  p_tipo text,
  p_monto_minimo numeric,
  p_gratis_todos boolean,
  p_gratis_estados text[]
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp uuid;
  v_tipo text := upper(trim(coalesce(p_tipo, 'NO_DEFINIDO')));
  v_monto numeric;
  v_todos boolean := coalesce(p_gratis_todos, false);
  v_estados text[] := '{}';
  v_item text;
begin
  v_imp := public._assert_admin_importador_target (p_importador_id);

  if v_tipo not in ('INCLUIDO', 'APARTE', 'A_CONVENIR', 'NO_DEFINIDO') then
    raise exception 'Política de envío no válida';
  end if;

  if p_monto_minimo is null or p_monto_minimo <= 0 or v_tipo = 'NO_DEFINIDO' then
    v_monto := null;
    v_todos := false;
  else
    v_monto := round(p_monto_minimo, 2);
  end if;

  if v_tipo = 'NO_DEFINIDO' or v_monto is null or v_todos then
    v_estados := '{}';
  else
    for v_item in
      select distinct left(btrim(value), 40)
      from unnest(coalesce(p_gratis_estados, '{}')) as t(value)
      where length(btrim(value)) > 0
      limit 24
    loop
      v_estados := array_append(v_estados, v_item);
    end loop;
  end if;

  update public.profiles
  set envio_tipo = v_tipo,
      monto_minimo_envio_gratis = v_monto,
      envio_gratis_todos = v_todos and v_monto is not null,
      envio_gratis_estados = v_estados
  where id = v_imp;
end;
$$;

grant execute on function public.admin_set_envio_politica_web (
  uuid, text, numeric, boolean, text[]
) to authenticated;

-- RLS: el Importador ya no escribe puntos de retiro por tabla directa.
do $$
begin
  if exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'importer_pickup_locations'
      and policyname = 'importer_pickup_locations_insert_owner'
  ) then
    drop policy importer_pickup_locations_insert_owner
      on public.importer_pickup_locations;
  end if;
  if exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'importer_pickup_locations'
      and policyname = 'importer_pickup_locations_update_owner'
  ) then
    drop policy importer_pickup_locations_update_owner
      on public.importer_pickup_locations;
  end if;
  if exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'importer_pickup_locations'
      and policyname = 'importer_pickup_locations_delete_owner'
  ) then
    drop policy importer_pickup_locations_delete_owner
      on public.importer_pickup_locations;
  end if;
end $$;
