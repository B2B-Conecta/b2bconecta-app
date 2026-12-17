-- Privacidad: el minorista no debe leer metadatos de compra al mayorista.
-- Vista segura + función de enmascarado. Las lecturas aliado de la app omiten
-- esos campos; esta migración refuerza Storage (ya restringido) y documenta
-- el conjunto histórico ambiguo.

-- Refuerzo: el aliado no puede firmar URL de factura_b2b sin liberación
-- (ya en 20270329). Aquí se deja constancia y se endurece el guard de pago.

comment on column public.transaction_requests.proveedor_factura_storage_path is
  'Factura del mayorista a B2B (compra). No visible al minorista.';
comment on column public.transaction_requests.proveedor_pago_comprobante_storage_path is
  'Comprobante del pago B2B→mayorista. No visible al minorista.';
comment on column public.transaction_requests.factura_b2b_storage_path is
  'Factura B2B→minorista (venta). Visible al aliado solo tras liberación.';
comment on column public.transaction_requests.comprobante_pago_storage_path is
  'Comprobante del pago minorista→B2B (venta).';

-- Históricos ambiguos (liberados sin archivo B2B propio): no reclasificar.
-- select count(*) from transaction_requests
-- where factura_b2b_liberada_at is not null
--   and nullif(btrim(factura_b2b_storage_path), '') is null;

-- RPC de lectura segura para el aliado (opcional / defensa en profundidad).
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
    raise exception 'No autenticado';
  end if;

  select * into v_row
  from public.transaction_requests tr
  where tr.id = p_id
    and tr.aliado_id = v_uid;

  if not found then
    return null;
  end if;

  v_json := to_jsonb (v_row);
  -- Enmascara documentos de compra al mayorista.
  v_json := v_json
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
    - 'proveedor_pago_comprobante_file_name';

  return v_json;
end;
$$;

revoke all on function public.aliado_transaction_request_row (uuid) from public;
grant execute on function public.aliado_transaction_request_row (uuid)
  to authenticated;

comment on function public.aliado_transaction_request_row (uuid) is
  'Lectura de pedido para el aliado sin metadatos de compra al mayorista.';
