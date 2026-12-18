-- Admin puede planificar transporte desde pendiente / aprobado_admin (sin cambiar status).
-- Envío de comprobante B2B→importador exige factura del importador registrada.
-- Carga de factura del importador exige reserva aceptada (o reserva legacy vigente).

-- ─── Listar transportistas ───────────────────────────────────────────────────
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

  if v_status not in (
    'pendiente',
    'aprobado_admin',
    'en_preparacion',
    'pedido_listo'
  ) then
    raise exception
      'Asigne transporte mientras el pedido esté pendiente, en preparación o listo para despacho.';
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

-- ─── Asignar transportista ───────────────────────────────────────────────────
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

  if v_status not in (
    'pendiente',
    'aprobado_admin',
    'en_preparacion',
    'pedido_listo'
  ) then
    raise exception
      'Solo puede asignar transportista mientras el pedido esté pendiente, en preparación o listo para despacho.';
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

  -- Conserva el status logístico; solo actualiza columnas de transporte.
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
    and tr.status in (
      'pendiente',
      'aprobado_admin',
      'en_preparacion',
      'pedido_listo'
    )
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

comment on function public.admin_select_carrier_for_pedido (uuid, uuid, uuid, text, text) is
  'Admin asigna transportista desde pendiente/aprobado_admin/preparación/pedido_listo sin cambiar el status logístico.';

-- ─── Despacho sin catálogo ───────────────────────────────────────────────────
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

  if v_status not in (
    'pendiente',
    'aprobado_admin',
    'en_preparacion',
    'pedido_listo'
  ) then
    raise exception
      'Solo puede registrar el transporte mientras el pedido esté pendiente, en preparación o listo para despacho.';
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
    and tr.status in (
      'pendiente',
      'aprobado_admin',
      'en_preparacion',
      'pedido_listo'
    )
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

comment on function public.admin_skip_carrier_for_pedido (uuid, text) is
  'Admin registra despacho propio / sin catálogo desde pendiente hasta pedido_listo sin cambiar status.';

-- ─── Comprobante B2B → importador: exige factura del importador ───────────────
-- Misma lógica que 20270336120000 + gate de factura; sin exigir condición de retiro.
create or replace function public.admin_confirma_pago_proveedor (
  p_request_id uuid,
  p_nota text default null,
  p_referencia text default null,
  p_comprobante_path text default null,
  p_comprobante_file_name text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_anchor uuid;
  v_updated integer;
  v_path text := nullif (btrim (coalesce (p_comprobante_path, '')), '');
  v_file text := nullif (btrim (coalesce (p_comprobante_file_name, '')), '');
  v_ref text := nullif (btrim (coalesce (p_referencia, '')), '');
  v_existing public.order_supplier_payment_submissions%rowtype;
  v_sub_id uuid;
  v_folio text;
  v_has_factura boolean;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.status in ('rechazado', 'cancelado') then
    raise exception 'No se puede enviar comprobante en un pedido cancelado.';
  end if;

  if v_tr.proveedor_pago_revision_estado = 'recibido' then
    raise exception
      'El importador ya confirmó la recepción del pago. El comprobante está bloqueado en solo lectura.'
      using errcode = 'P0001';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;
  v_anchor := public._mc_provider_group_anchor_id (p_request_id);

  select exists (
    select 1
    from public.transaction_requests tr
    where tr.importador_id = v_imp
      and tr.status not in ('rechazado', 'cancelado')
      and (
        (v_group is not null
          and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group)
        or tr.id = p_request_id
      )
      and nullif (btrim (coalesce (tr.proveedor_factura_storage_path, '')), '') is not null
  ) into v_has_factura;

  if not coalesce (v_has_factura, false) then
    raise exception
      'Registre primero la factura del importador a B2B antes de enviar el comprobante de pago.'
      using errcode = 'P0001';
  end if;

  if v_path is null then
    v_path := nullif (btrim (coalesce (v_tr.proveedor_pago_comprobante_storage_path, '')), '');
    v_file := coalesce (v_file, nullif (btrim (coalesce (v_tr.proveedor_pago_comprobante_file_name, '')), ''));
  end if;

  if v_path is null then
    raise exception 'Adjunte el comprobante de pago B2B → importador antes de enviar.'
      using errcode = 'P0001';
  end if;

  if v_path not like 'admin_proveedor_pago/%' then
    raise exception 'Ruta de comprobante inválida.';
  end if;

  select * into v_existing
  from public.order_supplier_payment_submissions s
  where s.importador_id = v_imp
    and s.status = 'pendiente'
    and (
      (v_group is not null and s.checkout_group_id = v_group)
      or (v_group is null and s.anchor_request_id = v_anchor)
    )
  order by s.submitted_at desc
  limit 1;

  if found and v_existing.storage_path = v_path then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'submission_id', v_existing.id,
      'confirmado', true,
      'tiene_comprobante', true,
      'revision_estado', 'pendiente'
    );
  end if;

  if v_tr.proveedor_pago_revision_estado in ('rechazado', 'diferencia')
     and v_tr.proveedor_pago_comprobante_storage_path = v_path then
    raise exception
      'Adjunte un nuevo comprobante para reenviar tras el rechazo del importador.'
      using errcode = 'P0001';
  end if;

  update public.order_supplier_payment_submissions s
  set status = 'superseded'
  where s.importador_id = v_imp
    and s.status = 'pendiente'
    and (
      (v_group is not null and s.checkout_group_id = v_group)
      or (v_group is null and s.anchor_request_id = v_anchor)
    );

  insert into public.order_supplier_payment_submissions (
    anchor_request_id,
    checkout_group_id,
    importador_id,
    storage_path,
    file_name,
    submitted_by,
    status
  )
  values (
    v_anchor,
    v_group,
    v_imp,
    v_path,
    v_file,
    v_uid,
    'pendiente'
  )
  returning id into v_sub_id;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_strip_nulls (
      jsonb_build_object(
        'pago_confirmado_at', now ()::text,
        'pago_confirmado_por', v_uid::text,
        'pago_confirmado_nota', coalesce (p_nota, ''),
        'pago_referencia', coalesce (v_ref, ''),
        'pago_comprobante_path', v_path,
        'pago_comprobante_file', v_file,
        'submission_id', v_sub_id::text,
        'revision_estado', 'pendiente'
      )
    )
  );

  v_folio := public.mc_tr_notif_folio (coalesce (v_group, v_anchor));
  perform public.mc_insert_notification_dedup (
    v_imp,
    'Comprobante de pago de B2B Conecta',
    format (
      'B2B Conecta envió un comprobante de pago del pedido #%s. Confirme la recepción o rechace el comprobante en Pedidos.',
      v_folio
    ),
    'pago_proveedor_revision',
    v_anchor::text,
    'admin_importador',
    'pago_prov_sub:' || v_sub_id::text
  );

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'updated', v_updated,
    'submission_id', v_sub_id,
    'confirmado', true,
    'tiene_comprobante', true,
    'tiene_referencia', v_ref is not null,
    'revision_estado', 'pendiente'
  );
end;
$$;

revoke all on function public.admin_confirma_pago_proveedor (uuid, text, text, text, text) from public;
grant execute on function public.admin_confirma_pago_proveedor (uuid, text, text, text, text) to authenticated;

comment on function public.admin_confirma_pago_proveedor (uuid, text, text, text, text) is
  'Admin envía comprobante B2B→importador tras factura del importador registrada. No exige condición de retiro.';

notify pgrst, 'reload schema';
