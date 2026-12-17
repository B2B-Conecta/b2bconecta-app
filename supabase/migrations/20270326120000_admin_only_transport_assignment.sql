-- Transporte intermediado: solo Administración asigna envío.
-- La tienda elige destino (o retiro); no elige transportista en checkout ni post-pedido.

-- Checkout: ignora carriers enviados por el cliente.
create or replace function public.aliado_checkout_confirmar_v2(
  p_request_id uuid,
  p_lines jsonb,
  p_destino_entrega_usa_perfil boolean,
  p_destino_entrega_texto text default null,
  p_destino_entrega_maps_url text default null,
  p_promo_by_importador jsonb default '{}',
  p_carriers_by_importador jsonb default '{}',
  p_apply_credit_by_importador jsonb default '{}',
  p_moneda_by_importador jsonb default '{}',
  p_delivery_by_importador jsonb default '{}',
  p_saved_address_id uuid default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_hash text;
  v_attempt b2b_private.checkout_attempts%rowtype;
  v_group text;
  v_owner uuid;
  v_choice jsonb;
  v_location public.importer_pickup_locations%rowtype;
  v_saved public.retailer_delivery_addresses%rowtype;
  v_snapshot jsonb;
  v_choices jsonb := '{}';
  v_use_profile boolean := p_destino_entrega_usa_perfil;
  v_text text := p_destino_entrega_texto;
  v_maps text := p_destino_entrega_maps_url;
  -- Admin asigna transporte después; checkout no fija carrier.
  v_carriers jsonb := '{}'::jsonb;
  v_previous_context text := current_setting('b2b.checkout_delivery_v2', true);
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;
  if p_request_id is null then
    raise exception 'Falta la referencia de confirmación.' using errcode = '22023';
  end if;

  v_hash := md5(
    jsonb_build_object(
      'lines', p_lines,
      'profile', p_destino_entrega_usa_perfil,
      'text', p_destino_entrega_texto,
      'maps', p_destino_entrega_maps_url,
      'promos', p_promo_by_importador,
      'carriers', '{}'::jsonb,
      'credit', p_apply_credit_by_importador,
      'currency', p_moneda_by_importador,
      'delivery', p_delivery_by_importador,
      'address', p_saved_address_id
    )::text
  );

  perform pg_advisory_xact_lock(
    hashtextextended(v_uid::text || ':' || p_request_id::text, 0)
  );

  insert into b2b_private.checkout_attempts (aliado_id, request_id, payload_hash, state)
  values (v_uid, p_request_id, v_hash, 'pending')
  on conflict (aliado_id, request_id) do nothing;

  select * into v_attempt
  from b2b_private.checkout_attempts
  where aliado_id = v_uid
    and request_id = p_request_id
  for update;

  if v_attempt.state = 'cancelled' then
    raise exception
      'Esta confirmación fue cancelada. Revisa el pedido antes de enviarlo nuevamente.'
      using errcode = '22023';
  end if;
  if v_attempt.payload_hash <> v_hash then
    raise exception 'La confirmación anterior tiene otros datos.'
      using errcode = '22023';
  end if;
  if v_attempt.state = 'completed' then
    return v_attempt.checkout_group_id::text;
  end if;

  if p_lines is null
     or jsonb_typeof (p_lines) <> 'array'
     or jsonb_array_length (p_lines) = 0
     or jsonb_typeof (p_delivery_by_importador) <> 'object'
  then
    raise exception 'Revisa los productos y la modalidad de entrega.'
      using errcode = '22023';
  end if;

  if p_saved_address_id is not null then
    select * into v_saved
    from public.retailer_delivery_addresses
    where id = p_saved_address_id
      and user_id = v_uid
    for share;
    if not found then
      raise exception 'La dirección guardada ya no está disponible.'
        using errcode = '22023';
    end if;
    v_use_profile := false;
    v_text := 'Estado: ' || v_saved.estado
      || E'\nCiudad: ' || v_saved.ciudad
      || E'\nDomicilio: ' || v_saved.direccion;
    v_maps := v_saved.maps_url;
    v_snapshot := jsonb_build_object(
      'label', v_saved.label,
      'estado', v_saved.estado,
      'ciudad', v_saved.ciudad,
      'direccion', v_saved.direccion,
      'maps_url', v_maps
    );
  elsif v_use_profile then
    select jsonb_build_object(
      'label', 'Mi tienda',
      'estado', p.estado,
      'ciudad', p.ciudad,
      'direccion', p.direccion,
      'maps_url', p.fiscal_maps_url
    )
      into v_snapshot
    from public.profiles p
    where p.id = v_uid;
  else
    v_snapshot := jsonb_build_object(
      'label', 'Otra dirección',
      'direccion', v_text,
      'maps_url', v_maps
    );
  end if;

  if exists (
    select 1
    from jsonb_object_keys (p_delivery_by_importador) k
    where not exists (
      select 1
      from jsonb_array_elements (p_lines) x
      join public.products pr on pr.id = (x ->> 'product_id')::uuid
      where pr.owner_id::text = k
    )
  ) then
    raise exception 'La modalidad contiene un proveedor ajeno al pedido.'
      using errcode = '22023';
  end if;

  for v_owner in
    select distinct pr.owner_id
    from jsonb_array_elements (p_lines) x
    join public.products pr on pr.id = (x ->> 'product_id')::uuid
    order by pr.owner_id
  loop
    v_choice := coalesce (
      p_delivery_by_importador -> v_owner::text,
      '{"mode":"DELIVERY"}'::jsonb
    );
    if v_choice ->> 'mode' = 'PICKUP' then
      select * into v_location
      from public.importer_pickup_locations
      where id = (v_choice ->> 'location_id')::uuid
        and importador_id = v_owner
        and is_active
        and customer_pickup_enabled
      for share;
      if not found then
        raise exception
          'El punto de retiro ya no está disponible. Revisa la entrega.'
          using errcode = '22023';
      end if;
      v_choices := v_choices || jsonb_build_object (
        v_owner::text,
        jsonb_build_object (
          'mode', 'PICKUP',
          'location_id', v_location.id,
          'snapshot', jsonb_build_object (
            'label', v_location.label,
            'estado', v_location.estado,
            'ciudad', v_location.ciudad,
            'direccion', v_location.direccion,
            'maps_url', v_location.maps_url,
            'instructions', v_location.customer_pickup_instructions
          )
        )
      );
    elsif v_choice ->> 'mode' = 'DELIVERY' then
      v_choices := v_choices || jsonb_build_object (
        v_owner::text,
        jsonb_build_object ('mode', 'DELIVERY', 'snapshot', v_snapshot)
      );
    else
      raise exception 'Modalidad de entrega inválida.' using errcode = '22023';
    end if;
  end loop;

  perform set_config (
    'b2b.checkout_delivery_v2',
    jsonb_build_object ('user_id', v_uid, 'suppliers', v_choices)::text,
    true
  );

  v_group := public.aliado_checkout_proveedores_v1 (
    p_lines,
    v_use_profile,
    v_text,
    v_maps,
    p_promo_by_importador,
    v_carriers,
    p_apply_credit_by_importador,
    'BOLIVARES',
    p_moneda_by_importador
  );

  perform set_config (
    'b2b.checkout_delivery_v2',
    coalesce (v_previous_context, ''),
    true
  );

  update b2b_private.checkout_attempts
  set
    state = 'completed',
    checkout_group_id = v_group::uuid
  where aliado_id = v_uid
    and request_id = p_request_id;

  return v_group;
end;
$$;

comment on function public.aliado_checkout_confirmar_v2 (
  uuid, jsonb, boolean, text, text, jsonb, jsonb, jsonb, jsonb, jsonb, uuid
) is
  'Confirma checkout; transporte lo asigna Administración (carriers ignorados).';

-- Bloqueo duro: la tienda no elige ni omite transportista.
create or replace function public.aliado_select_carrier_for_pedido (
  p_request_id uuid,
  p_carrier_id uuid,
  p_driver_id uuid default null,
  p_flete_pago_modo text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  raise exception
    'B2B Conecta asigna el transporte de este pedido. La tienda no elige transportista.';
end;
$$;

create or replace function public.aliado_skip_carrier_for_pedido (
  p_request_id uuid
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  raise exception
    'B2B Conecta gestiona el despacho. La tienda no omite ni elige transporte.';
end;
$$;

comment on function public.aliado_select_carrier_for_pedido (uuid, uuid, uuid, text) is
  'Deshabilitado en flujo intermediado: solo Admin asigna transporte.';
comment on function public.aliado_skip_carrier_for_pedido (uuid) is
  'Deshabilitado en flujo intermediado: solo Admin registra despacho.';

notify pgrst, 'reload schema';
