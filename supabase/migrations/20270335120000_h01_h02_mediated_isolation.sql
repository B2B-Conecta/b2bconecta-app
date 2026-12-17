-- H-01 y H-02: Aislamiento documental y de identidad en pedidos intermediados.
--
-- 1. Distingue pedidos intermediados de registros históricos pre-mediación
--    (cerrados con factura_b2b_liberada_at backfilled sin factura_b2b_storage_path
--    ni columnas de mediación, según 20270329 y 20270330).
-- 2. Storage (order-payment-proofs): el comprobante Aliado → B2B en pedidos
--    intermediados queda limitado a Admin autorizado y al Aliado titular.
--    Se conserva order_payproof_select_commission_settlement intacta.
-- 3. Storage (order-invoices): conserva la separación estricta de facturas y
--    comprobante B2B → Proveedor, usando _profiles_caller_is_admin() para
--    exigir Admin autorizado (activo y no rechazado).
-- 4. Profiles y get_profiles_contact: retira del Importador el acceso directo
--    al perfil comercial y datos fiscales/dirección del Aliado.
-- 5. RPCs de lectura enmascarada por rol (aliado_transaction_request_row e
--    importador_transaction_request_row) para defensa en profundidad.

-- ---------------------------------------------------------------------------
-- 1) Clasificador canónico: registro histórico pre-mediación vs intermediado
-- ---------------------------------------------------------------------------
create or replace function public._tr_is_historical_pre_mediation (
  p_tr public.transaction_requests
)
returns boolean
language sql
immutable
as $$
  select
    p_tr.status in ('entregado', 'rechazado')
    and p_tr.factura_b2b_liberada_at is not null
    and nullif(btrim(coalesce(p_tr.factura_b2b_storage_path, '')), '') is null
    and nullif(btrim(coalesce(p_tr.proveedor_pago_condicion, '')), '') is null
    and nullif(btrim(coalesce(p_tr.proveedor_pago_comprobante_storage_path, '')), '') is null
    and p_tr.reserva_confirmada_at is null
    and p_tr.transporte_asignacion_at is null;
$$;

comment on function public._tr_is_historical_pre_mediation (public.transaction_requests) is
  'True únicamente para pedidos históricos cerrados pre-mediación (sin archivo factura_b2b propio ni hitos intermediados).';

-- ---------------------------------------------------------------------------
-- 2) Storage RLS: order-payment-proofs (H-01)
--    - Comprobante Aliado → B2B en pedidos intermediados: SOLO Admin autorizado
--      y Aliado titular.
--    - En históricos pre-mediación se preserva la compatibilidad de lectura.
--    - commission-settlements/* sigue gobernado por
--      order_payproof_select_commission_settlement (sin cambios).
-- ---------------------------------------------------------------------------
drop policy if exists "order_payproof_select_participants" on storage.objects;
create policy "order_payproof_select_participants"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'order-payment-proofs'
  and (storage.foldername (name))[1] <> 'commission-settlements'
  and (
    public._profiles_caller_is_admin ()
    or exists (
      select 1
      from public.transaction_requests tr
      where tr.id::text = (storage.foldername (name))[1]
        and (
          tr.aliado_id = auth.uid ()
          or (
            tr.importador_id = auth.uid ()
            and public._tr_is_historical_pre_mediation (tr)
          )
        )
    )
  )
);

-- ---------------------------------------------------------------------------
-- 3) Storage RLS: order-invoices (H-01 — Admin autorizado + separación exacta)
--    - Factura del proveedor ({request_id}/* y bundle_{checkout_group_id}/*):
--      Admin autorizado + Importador dueño del pedido. Nunca Aliado.
--    - Factura B2B → Aliado (factura_b2b/{request_id}/*):
--      Admin autorizado siempre; Aliado titular SOLO si liberada y coincide ruta.
--      Nunca Importador.
--    - Comprobante B2B → Proveedor (admin_proveedor_pago/{request_id}/*):
--      Admin autorizado + Importador dueño del pedido. Nunca Aliado.
-- ---------------------------------------------------------------------------
drop policy if exists "order_inv_select_participants" on storage.objects;
create policy "order_inv_select_participants"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'order-invoices'
  and (
    public._profiles_caller_is_admin ()
    or (
      (storage.foldername (name))[1] not in ('factura_b2b', 'admin_proveedor_pago')
      and (
        exists (
          select 1
          from public.transaction_requests tr
          where tr.id::text = (storage.foldername (name))[1]
            and tr.importador_id = auth.uid ()
        )
        or (
          (storage.foldername (name))[1] like 'bundle_%'
          and exists (
            select 1
            from public.transaction_requests tr
            where tr.checkout_group_id is not null
              and ('bundle_' || tr.checkout_group_id::text)
                    = (storage.foldername (name))[1]
              and tr.importador_id = auth.uid ()
          )
        )
      )
    )
    or (
      (storage.foldername (name))[1] = 'factura_b2b'
      and exists (
        select 1
        from public.transaction_requests tr
        where tr.id::text = (storage.foldername (name))[2]
          and tr.aliado_id = auth.uid ()
          and tr.factura_b2b_liberada_at is not null
          and nullif (btrim (tr.factura_b2b_storage_path), '') is not null
          and tr.factura_b2b_storage_path = name
      )
    )
  )
);

drop policy if exists "order_inv_select_admin_proveedor_pago" on storage.objects;
create policy "order_inv_select_admin_proveedor_pago"
on storage.objects
for select
to authenticated
using (
  bucket_id = 'order-invoices'
  and (storage.foldername (name))[1] = 'admin_proveedor_pago'
  and (
    public._profiles_caller_is_admin ()
    or exists (
      select 1
      from public.transaction_requests tr
      where tr.id::text = (storage.foldername (name))[2]
        and tr.importador_id = auth.uid ()
    )
  )
);

-- ---------------------------------------------------------------------------
-- 4) Privacidad de perfiles y contacto (H-02)
--    El Importador no puede leer el perfil comercial ni dirección/RIF/teléfono
--    del Aliado vía profiles ni vía get_profiles_contact.
-- ---------------------------------------------------------------------------
create or replace function public._profiles_has_trade_relation (
  p_profile_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = public
set row_security = off
as $$
  -- Solo permite al Aliado resolver el estado/ubicación mínima de un Importador
  -- con el que ya operó (incluso si el importador se desactivó después).
  -- Nunca concede al Importador lectura sobre perfiles de tiendas minoristas.
  select
    p_profile_id is not null
    and auth.uid () is not null
    and exists (
      select 1
      from public.profiles target
      where target.id = p_profile_id
        and target.role = 'importador'
    )
    and (
      exists (
        select 1
        from public.transaction_requests tr
        where tr.aliado_id = auth.uid ()
          and tr.importador_id = p_profile_id
      )
      or exists (
        select 1
        from public.store_supplier_threads t
        where t.aliado_id = auth.uid ()
          and t.importador_id = p_profile_id
      )
    );
$$;

revoke all on function public._profiles_has_trade_relation (uuid)
  from public, anon, authenticated;
grant execute on function public._profiles_has_trade_relation (uuid)
  to authenticated, service_role;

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
        )
    ),
    '[]'::jsonb
  );
end;
$$;

revoke all on function public.get_profiles_contact (uuid[]) from public, anon;
grant execute on function public.get_profiles_contact (uuid[]) to authenticated;

comment on function public.get_profiles_contact (uuid[]) is
  'Contacto/ubicación fiscal: propio usuario o Admin autorizado (sin exposición PII entre Aliado e Importador).';

-- ---------------------------------------------------------------------------
-- 5) RPCs de lectura enmascarada por rol sobre transaction_requests
-- ---------------------------------------------------------------------------
create or replace function public.aliado_transaction_request_row (p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_row public.transaction_requests%rowtype;
  v_json jsonb;
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  select * into v_row
  from public.transaction_requests tr
  where tr.id = p_id
    and tr.aliado_id = v_uid;

  if not found then
    return null;
  end if;

  v_json := to_jsonb (v_row);
  -- Enmascara siempre documentos/condiciones de compra al mayorista.
  v_json := v_json
    - 'factura_url'
    - 'proveedor_factura_storage_path'
    - 'proveedor_factura_file_name'
    - 'proveedor_factura_submitted_at'
    - 'proveedor_pago_condicion'
    - 'proveedor_pago_condicion_nota'
    - 'proveedor_pago_condicion_at'
    - 'proveedor_pago_condicion_por'
    - 'proveedor_pago_hito'
    - 'proveedor_pago_hito_fecha'
    - 'proveedor_pago_confirmado_at'
    - 'proveedor_pago_confirmado_por'
    - 'proveedor_pago_confirmado_nota'
    - 'proveedor_pago_referencia'
    - 'proveedor_pago_comprobante_storage_path'
    - 'proveedor_pago_comprobante_file_name'
    - 'proveedor_pago_revision_estado'
    - 'proveedor_pago_revision_at'
    - 'proveedor_pago_revision_por'
    - 'proveedor_pago_revision_nota'
    - 'proveedor_pago_comprobante_prev_storage_path'
    - 'proveedor_pago_comprobante_prev_file_name';

  -- Si la factura B2B aún no está liberada, tampoco expone ruta ni metadatos.
  if v_row.factura_b2b_liberada_at is null then
    v_json := v_json
      - 'factura_b2b_storage_path'
      - 'factura_b2b_file_name'
      - 'factura_b2b_uploaded_at';
  end if;

  return v_json;
end;
$$;

revoke all on function public.aliado_transaction_request_row (uuid) from public, anon;
grant execute on function public.aliado_transaction_request_row (uuid)
  to authenticated;

create or replace function public.importador_transaction_request_row (p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_row public.transaction_requests%rowtype;
  v_json jsonb;
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  select * into v_row
  from public.transaction_requests tr
  where tr.id = p_id
    and tr.importador_id = v_uid;

  if not found then
    return null;
  end if;

  v_json := to_jsonb (v_row);

  -- En pedidos intermediados, retira documentos B2B↔Aliado y dirección final del Aliado.
  if not public._tr_is_historical_pre_mediation (v_row) then
    v_json := v_json
      - 'factura_b2b_storage_path'
      - 'factura_b2b_file_name'
      - 'factura_b2b_uploaded_at'
      - 'factura_b2b_liberada_at'
      - 'factura_b2b_liberada_por'
      - 'factura_b2b_liberada_nota'
      - 'pago_metodo'
      - 'pago_declaracion'
      - 'comprobante_pago_storage_path'
      - 'comprobante_pago_file_name'
      - 'comprobante_pago_submitted_at'
      - 'pago_estado_revision'
      - 'pago_comprobante_rechazo_nota'
      - 'pago_aprobado_at'
      - 'efectivo_respaldo_storage_path'
      - 'efectivo_respaldo_file_name'
      - 'efectivo_respaldo_submitted_at'
      - 'minorista_pago_condicion'
      - 'minorista_pago_condicion_nota'
      - 'minorista_pago_condicion_at'
      - 'minorista_pago_condicion_por'
      - 'flete_comprobante_pago_storage_path'
      - 'flete_comprobante_pago_file_name'
      - 'flete_comprobante_submitted_at'
      - 'flete_pago_estado_revision'
      - 'flete_comprobante_rechazo_nota'
      - 'flete_pago_aprobado_at'
      - 'destino_entrega_usa_perfil'
      - 'destino_entrega_texto'
      - 'destino_entrega_maps_url'
      - 'customer_delivery_mode'
      - 'customer_pickup_location_id'
      - 'customer_delivery_snapshot';
  end if;

  return v_json;
end;
$$;

revoke all on function public.importador_transaction_request_row (uuid) from public, anon;
grant execute on function public.importador_transaction_request_row (uuid)
  to authenticated;

comment on function public.importador_transaction_request_row (uuid) is
  'Lectura de pedido para el Importador sin documentos Aliado↔B2B ni dirección final del Aliado en pedidos intermediados.';
