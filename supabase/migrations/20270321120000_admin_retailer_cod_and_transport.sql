-- Flujo intermediado: cobro al minorista contra entrega + asignación de transporte por Admin.
-- Condición minorista: anticipado | contra_entrega (default anticipado si null).
-- Transporte: Admin puede listar/elegir/omitir transportistas del proveedor o registrar nota operativa.

alter table public.transaction_requests
  add column if not exists minorista_pago_condicion text,
  add column if not exists minorista_pago_condicion_nota text,
  add column if not exists minorista_pago_condicion_at timestamptz,
  add column if not exists minorista_pago_condicion_por uuid references public.profiles (id),
  add column if not exists transporte_asignacion_nota text,
  add column if not exists transporte_asignacion_at timestamptz,
  add column if not exists transporte_asignacion_por uuid references public.profiles (id);

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conname = 'tr_minorista_pago_condicion_check'
  ) then
    alter table public.transaction_requests
      add constraint tr_minorista_pago_condicion_check
      check (
        minorista_pago_condicion is null
        or minorista_pago_condicion in ('anticipado', 'contra_entrega')
      );
  end if;
end
$$;

comment on column public.transaction_requests.minorista_pago_condicion is
  'Condición de cobro a la tienda: anticipado | contra_entrega. Visible al minorista; no expone liquidación con el proveedor.';
comment on column public.transaction_requests.minorista_pago_condicion_nota is
  'Instrucción o nota operativa de cobro al minorista (Admin).';
comment on column public.transaction_requests.transporte_asignacion_nota is
  'Nota de transporte/despacho registrada por Administración (cuando no usa catálogo de transportistas o como complemento).';

-- Helper: aplica columnas a todas las líneas del mismo proveedor en el carrito.
create or replace function public._admin_apply_minorista_pago_scope (
  p_request_id uuid,
  p_set jsonb
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_updated integer := 0;
begin
  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  update public.transaction_requests tr
  set
    minorista_pago_condicion = coalesce (
      p_set ->> 'condicion',
      tr.minorista_pago_condicion
    ),
    minorista_pago_condicion_nota = case
      when p_set ? 'condicion_nota' then nullif (btrim (p_set ->> 'condicion_nota'), '')
      else tr.minorista_pago_condicion_nota
    end,
    minorista_pago_condicion_at = coalesce (
      (p_set ->> 'condicion_at')::timestamptz,
      tr.minorista_pago_condicion_at
    ),
    minorista_pago_condicion_por = coalesce (
      (p_set ->> 'condicion_por')::uuid,
      tr.minorista_pago_condicion_por
    ),
    updated_at = now ()
  where tr.importador_id = v_imp
    and tr.status not in ('rechazado')
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );

  get diagnostics v_updated = row_count;
  return v_updated;
end;
$$;

revoke all on function public._admin_apply_minorista_pago_scope (uuid, jsonb) from public;

create or replace function public.admin_set_minorista_pago_condicion (
  p_request_id uuid,
  p_condicion text,
  p_nota text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cond text;
  v_updated integer;
begin
  perform public._assert_administrador ();

  v_cond := nullif (btrim (coalesce (p_condicion, '')), '');
  if v_cond is null or v_cond not in ('anticipado', 'contra_entrega') then
    raise exception
      'Condición inválida. Use anticipado o contra_entrega.';
  end if;

  v_updated := public._admin_apply_minorista_pago_scope (
    p_request_id,
    jsonb_build_object (
      'condicion', v_cond,
      'condicion_nota', coalesce (p_nota, ''),
      'condicion_at', now ()::text,
      'condicion_por', auth.uid ()::text
    )
  );

  return jsonb_build_object (
    'ok', true,
    'updated', v_updated,
    'condicion', v_cond
  );
end;
$$;

revoke all on function public.admin_set_minorista_pago_condicion (uuid, text, text) from public;
grant execute on function public.admin_set_minorista_pago_condicion (uuid, text, text) to authenticated;

-- Admin confirma cobro al minorista (p. ej. contra entrega tras recepción).
create or replace function public.admin_confirma_cobro_minorista (
  p_request_id uuid,
  p_nota text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_updated integer := 0;
  v_nota text;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.status not in ('en_transito', 'enviado', 'entregado') then
    raise exception
      'Confirme el cobro cuando el pedido esté en tránsito o entregado.';
  end if;

  v_nota := nullif (btrim (coalesce (p_nota, '')), '');
  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  update public.transaction_requests tr
  set
    pago_metodo = coalesce (nullif (btrim (tr.pago_metodo), ''), 'efectivo'),
    pago_estado_revision = 'aprobado',
    pago_comprobante_rechazo_nota = null,
    pago_aprobado_at = coalesce (tr.pago_aprobado_at, now ()),
    confirmado_por = auth.uid (),
    minorista_pago_condicion_nota = case
      when v_nota is null then tr.minorista_pago_condicion_nota
      when tr.minorista_pago_condicion_nota is null
        or btrim (tr.minorista_pago_condicion_nota) = '' then v_nota
      else tr.minorista_pago_condicion_nota || E'\n' || v_nota
    end,
    updated_at = now ()
  where tr.importador_id = v_imp
    and tr.status in ('en_transito', 'enviado', 'entregado')
    and coalesce (tr.pago_estado_revision, '') is distinct from 'aprobado'
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );

  get diagnostics v_updated = row_count;

  return jsonb_build_object (
    'ok', true,
    'updated', v_updated
  );
end;
$$;

revoke all on function public.admin_confirma_cobro_minorista (uuid, text) from public;
grant execute on function public.admin_confirma_cobro_minorista (uuid, text) to authenticated;

-- Listado de transportistas del pedido para Administración.
create or replace function public.admin_list_importer_carriers_for_pedido (
  p_request_id uuid
)
returns table (
  id uuid,
  importador_id uuid,
  company_name text,
  contact_name text,
  contact_phone text,
  contact_email text,
  coverage_estados text[],
  coverage_ciudades text[],
  coverage_notes text,
  base_estado text,
  base_ciudad text,
  base_latitude numeric,
  base_longitude numeric,
  accepted_pago_metodos text[],
  pago_metodo_instrucciones jsonb,
  flete_pago_modo text,
  eta_base_hours numeric,
  eta_hours_per_km numeric,
  max_coverage_km numeric,
  flat_fee_usd numeric,
  price_per_km_usd numeric,
  notes text,
  distance_km numeric,
  eta_hours numeric,
  fee_usd numeric,
  covers_destination boolean,
  drivers jsonb
)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_importador uuid;
  v_status text;
  v_dest_estado text;
  v_dest_ciudad text;
  v_dest_lat numeric;
  v_dest_lng numeric;
  v_dest_structured boolean;
begin
  perform public._assert_administrador ();

  select tr.importador_id, tr.status
  into v_importador, v_status
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if v_importador is null then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_status is distinct from 'pedido_listo'
     and v_status is distinct from 'en_preparacion' then
    raise exception
      'Asigne transporte cuando el pedido esté en preparación o listo para despacho.';
  end if;

  if not public.motoconecta_importador_has_active_carriers (v_importador) then
    return;
  end if;

  perform public.motoconecta_ensure_carrier_decision_pending (p_request_id);

  select
    d.dest_estado,
    d.dest_ciudad,
    d.dest_lat,
    d.dest_lng,
    d.dest_structured
  into
    v_dest_estado,
    v_dest_ciudad,
    v_dest_lat,
    v_dest_lng,
    v_dest_structured
  from public.motoconecta_pedido_delivery_destination (p_request_id) as d;

  return query
  with base as (
    select c.*
    from public.importer_carriers c
    where c.importador_id = v_importador
      and c.is_active = true
  ),
  enriched as (
    select
      b.*,
      public.motoconecta_haversine_km (
        b.base_latitude,
        b.base_longitude,
        v_dest_lat,
        v_dest_lng
      ) as distance_km,
      case
        when coalesce (v_dest_structured, false) then
          public.motoconecta_carrier_covers_destination (
            b.coverage_estados,
            b.coverage_ciudades,
            v_dest_estado,
            v_dest_ciudad
          )
        else true
      end as covers_destination
    from base b
  )
  select
    e.id,
    e.importador_id,
    e.company_name,
    e.contact_name,
    e.contact_phone,
    e.contact_email,
    e.coverage_estados,
    e.coverage_ciudades,
    e.coverage_notes,
    e.base_estado,
    e.base_ciudad,
    e.base_latitude,
    e.base_longitude,
    e.accepted_pago_metodos,
    e.pago_metodo_instrucciones,
    e.flete_pago_modo,
    e.eta_base_hours,
    e.eta_hours_per_km,
    e.max_coverage_km,
    e.flat_fee_usd,
    e.price_per_km_usd,
    e.notes,
    e.distance_km,
    public.motoconecta_carrier_eta_hours (
      e.eta_base_hours,
      e.eta_hours_per_km,
      e.distance_km
    ) as eta_hours,
    public.motoconecta_carrier_fee_usd (
      e.flat_fee_usd,
      e.price_per_km_usd,
      e.distance_km
    ) as fee_usd,
    e.covers_destination,
    coalesce (
      (
        select jsonb_agg (
          jsonb_build_object (
            'id', d.id,
            'carrier_id', d.carrier_id,
            'importador_id', d.importador_id,
            'driver_name', d.driver_name,
            'contact_phone', d.contact_phone,
            'is_active', d.is_active
          )
          order by d.driver_name
        )
        from public.importer_carrier_drivers d
        where d.carrier_id = e.id
          and d.is_active = true
      ),
      '[]'::jsonb
    ) as drivers
  from enriched e
  order by e.covers_destination desc, e.company_name;
end;
$$;

revoke all on function public.admin_list_importer_carriers_for_pedido (uuid) from public;
grant execute on function public.admin_list_importer_carriers_for_pedido (uuid) to authenticated;

-- Admin elige transportista (mismas columnas que aliado_select_carrier_for_pedido).
create or replace function public.admin_select_carrier_for_pedido (
  p_request_id uuid,
  p_carrier_id uuid,
  p_driver_id uuid default null,
  p_flete_pago_modo text default null,
  p_nota text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_importador uuid;
  v_status text;
  v_decision text;
  v_group uuid;
  v_dest_estado text;
  v_dest_ciudad text;
  v_dest_lat numeric;
  v_dest_lng numeric;
  v_dest_structured boolean;
  v_carrier record;
  v_flete_modo text;
  v_dist numeric;
  v_eta numeric;
  v_fee numeric;
  v_nota text;
begin
  perform public._assert_administrador ();

  select
    tr.importador_id,
    tr.status,
    tr.carrier_decision,
    coalesce (tr.checkout_group_id, tr.original_checkout_group_id),
    d.dest_estado,
    d.dest_ciudad,
    d.dest_lat,
    d.dest_lng,
    d.dest_structured
  into
    v_importador,
    v_status,
    v_decision,
    v_group,
    v_dest_estado,
    v_dest_ciudad,
    v_dest_lat,
    v_dest_lng,
    v_dest_structured
  from public.transaction_requests tr
  cross join lateral public.motoconecta_pedido_delivery_destination (tr.id) as d
  where tr.id = p_request_id;

  if v_importador is null then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_status not in ('pedido_listo', 'en_preparacion') then
    raise exception
      'Solo puede asignar transportista en preparación o listo para despacho.';
  end if;

  if not public.motoconecta_importador_has_active_carriers (v_importador) then
    raise exception 'Este proveedor no tiene transportistas activos.';
  end if;

  if p_carrier_id is null then
    raise exception 'Seleccione un transportista.';
  end if;

  select * into v_carrier
  from public.importer_carriers c
  where c.id = p_carrier_id
    and c.importador_id = v_importador
    and c.is_active = true;

  if not found then
    raise exception 'Transportista no válido.';
  end if;

  v_flete_modo := coalesce (nullif (trim (p_flete_pago_modo), ''), v_carrier.flete_pago_modo);
  if v_flete_modo not in ('incluido_factura', 'pago_separado') then
    raise exception 'Modo de factura del flete no válido.';
  end if;

  if p_driver_id is not null and not exists (
    select 1
    from public.importer_carrier_drivers d
    where d.id = p_driver_id
      and d.carrier_id = p_carrier_id
      and d.is_active = true
  ) then
    raise exception 'Conductor no válido para el transportista.';
  end if;

  if coalesce (v_dest_structured, false) then
    if not public.motoconecta_carrier_covers_destination (
      v_carrier.coverage_estados,
      v_carrier.coverage_ciudades,
      v_dest_estado,
      v_dest_ciudad
    ) then
      raise exception 'El transportista no cubre el destino de entrega.';
    end if;

    v_dist := public.motoconecta_haversine_km (
      v_carrier.base_latitude,
      v_carrier.base_longitude,
      v_dest_lat,
      v_dest_lng
    );

    if v_carrier.max_coverage_km is not null
       and v_dist is not null
       and v_dist > v_carrier.max_coverage_km then
      raise exception 'El transportista no cubre la distancia hasta el destino.';
    end if;
  else
    v_dist := public.motoconecta_haversine_km (
      v_carrier.base_latitude,
      v_carrier.base_longitude,
      v_dest_lat,
      v_dest_lng
    );
  end if;

  v_eta := public.motoconecta_carrier_eta_hours (
    v_carrier.eta_base_hours,
    v_carrier.eta_hours_per_km,
    v_dist
  );
  v_fee := public.motoconecta_carrier_fee_usd (
    v_carrier.flat_fee_usd,
    v_carrier.price_per_km_usd,
    v_dist
  );
  v_nota := nullif (btrim (coalesce (p_nota, '')), '');

  update public.transaction_requests tr
  set
    importer_carrier_id = p_carrier_id,
    importer_carrier_driver_id = p_driver_id,
    carrier_eta_hours_snapshot = v_eta,
    carrier_distance_km_snapshot = v_dist,
    carrier_fee_usd_snapshot = v_fee,
    carrier_flete_pago_modo_snapshot = v_flete_modo,
    carrier_company_name_snapshot = v_carrier.company_name,
    carrier_accepted_pago_metodos_snapshot = v_carrier.accepted_pago_metodos,
    carrier_pago_instrucciones_snapshot = v_carrier.pago_metodo_instrucciones,
    carrier_selected_at = now (),
    carrier_decision = 'selected',
    carrier_decision_at = now (),
    transporte_asignacion_nota = coalesce (v_nota, tr.transporte_asignacion_nota),
    transporte_asignacion_at = now (),
    transporte_asignacion_por = auth.uid (),
    flete_factura_storage_path = case
      when v_flete_modo = 'pago_separado' then tr.flete_factura_storage_path
      else null
    end,
    flete_factura_file_name = case
      when v_flete_modo = 'pago_separado' then tr.flete_factura_file_name
      else null
    end,
    flete_factura_submitted_at = case
      when v_flete_modo = 'pago_separado' then tr.flete_factura_submitted_at
      else null
    end,
    updated_at = now ()
  where tr.importador_id = v_importador
    and tr.status in ('pedido_listo', 'en_preparacion')
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );
end;
$$;

revoke all on function public.admin_select_carrier_for_pedido (uuid, uuid, uuid, text, text) from public;
grant execute on function public.admin_select_carrier_for_pedido (uuid, uuid, uuid, text, text) to authenticated;

-- Admin omite catálogo / registra despacho propio.
create or replace function public.admin_skip_carrier_for_pedido (
  p_request_id uuid,
  p_nota text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_importador uuid;
  v_status text;
  v_group uuid;
  v_nota text;
begin
  perform public._assert_administrador ();

  select
    tr.importador_id,
    tr.status,
    coalesce (tr.checkout_group_id, tr.original_checkout_group_id)
  into v_importador, v_status, v_group
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if v_importador is null then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_status not in ('pedido_listo', 'en_preparacion') then
    raise exception
      'Solo puede registrar el transporte en preparación o listo para despacho.';
  end if;

  v_nota := nullif (btrim (coalesce (p_nota, '')), '');

  update public.transaction_requests tr
  set
    importer_carrier_id = null,
    importer_carrier_driver_id = null,
    carrier_eta_hours_snapshot = null,
    carrier_distance_km_snapshot = null,
    carrier_fee_usd_snapshot = null,
    carrier_flete_pago_modo_snapshot = null,
    carrier_company_name_snapshot = null,
    carrier_accepted_pago_metodos_snapshot = null,
    carrier_pago_instrucciones_snapshot = null,
    carrier_selected_at = null,
    carrier_decision = 'skipped',
    carrier_decision_at = now (),
    transporte_asignacion_nota = v_nota,
    transporte_asignacion_at = now (),
    transporte_asignacion_por = auth.uid (),
    flete_factura_storage_path = null,
    flete_factura_file_name = null,
    flete_factura_submitted_at = null,
    flete_pago_metodo = null,
    flete_comprobante_pago_storage_path = null,
    flete_comprobante_pago_file_name = null,
    flete_comprobante_submitted_at = null,
    flete_pago_estado_revision = null,
    flete_comprobante_rechazo_nota = null,
    flete_pago_aprobado_at = null,
    updated_at = now ()
  where tr.importador_id = v_importador
    and tr.status in ('pedido_listo', 'en_preparacion')
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );
end;
$$;

revoke all on function public.admin_skip_carrier_for_pedido (uuid, text) from public;
grant execute on function public.admin_skip_carrier_for_pedido (uuid, text) to authenticated;

notify pgrst, 'reload schema';
