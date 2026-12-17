-- Notificaciones intermediadas: destinatarios, copy, ancla UUID y sin duplicados
-- por línea. Corrige comprobante minorista→B2B (Admin) y avisos B2B↔proveedor.

-- ─── Ancla por UUID (RPC sin fila completa) ──────────────────────────────────
create or replace function public.mc_tr_notif_anchor_id (p_request_id uuid)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select coalesce (tr.checkout_group_id, tr.original_checkout_group_id, tr.id)
  from public.transaction_requests tr
  where tr.id = p_request_id;
$$;

revoke all on function public.mc_tr_notif_anchor_id (uuid) from public;
grant execute on function public.mc_tr_notif_anchor_id (uuid) to authenticated;

-- Folio corto para copy (sin PII).
create or replace function public.mc_tr_notif_folio (p_id uuid)
returns text
language sql
immutable
as $$
  select upper (left (replace (p_id::text, '-', ''), 8));
$$;

revoke all on function public.mc_tr_notif_folio (uuid) from public;
grant execute on function public.mc_tr_notif_folio (uuid) to authenticated;

-- ─── Nuevo pedido: Admin + proveedor sin nombre del minorista ────────────────
create or replace function public.mc_notify_tr_insert ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado_name text;
  v_imp_name text;
  v_product text;
  v_anchor text;
  v_qty integer;
  v_total numeric;
  v_folio text;
begin
  perform set_config ('row_security', 'off', true);

  -- Un aviso por proveedor del carrito (no por cada línea).
  if new.checkout_group_id is not null then
    if exists (
      select 1
      from public.transaction_requests tr
      where tr.checkout_group_id = new.checkout_group_id
        and tr.importador_id = new.importador_id
        and tr.id <> new.id
    ) then
      return new;
    end if;
  end if;

  select nullif (btrim (p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  select nullif (btrim (p.business_name), '')
    into v_imp_name
  from public.profiles p
  where p.id = new.importador_id;

  v_product := public.mc_tr_product_label (new);
  v_anchor := public.mc_tr_notif_anchor_id (new)::text;
  v_qty := coalesce (new.cantidad, 0);
  v_total := round (coalesce (new.precio_total_usd, 0)::numeric, 2);
  v_folio := public.mc_tr_notif_folio (
    coalesce (new.checkout_group_id, new.id)
  );

  -- 1) Administración.
  perform public.mc_notify_all_admins (
    'Nuevo pedido intermediado',
    format (
      'La tienda %s solicitó «%s» hacia %s — %s uds · %s REF. '
      'Gestione reserva, chat privado y avance en Pedidos.',
      coalesce (v_aliado_name, 'minorista'),
      v_product,
      coalesce (v_imp_name, 'proveedor'),
      v_qty,
      v_total
    ),
    'supervision',
    v_anchor
  );

  -- 2) Solo el proveedor correspondiente; sin nombre/contacto del minorista.
  perform public.mc_insert_notification (
    new.importador_id,
    'B2B Conecta solicita confirmar el pedido',
    format (
      'B2B Conecta solicita confirmar el pedido #%s — %s uds · %s REF. '
      'Conserve disponibilidad; Administración coordinará reserva, factura y retiro.',
      v_folio,
      v_qty,
      v_total
    ),
    'pedido',
    v_anchor
  );

  return new;
end;
$$;

comment on function public.mc_notify_tr_insert () is
  'Nuevo pedido intermediado: Admin + proveedor (copy B2B, sin PII minorista).';

-- ─── Pago/factura: comprobante minorista → Admin; liberación → tienda ───────
create or replace function public.mc_notify_tr_pago_y_factura ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado_name text;
  v_imp_name text;
  v_anchor text;
  v_product text;
  v_nota text;
  v_folio text;
begin
  perform set_config ('row_security', 'off', true);

  select nullif (btrim (p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  select coalesce (
    nullif (btrim (p.business_name), ''),
    'B2B Conecta'
  )
    into v_imp_name
  from public.profiles p
  where p.id = new.importador_id;

  -- Para la tienda, el revisor del cobro es B2B Conecta (no el almacén).
  v_imp_name := 'B2B Conecta';

  v_anchor := public.mc_tr_notif_anchor_id (new)::text;
  v_product := public.mc_tr_product_label (new);
  v_folio := public.mc_tr_notif_folio (
    coalesce (new.checkout_group_id, new.id)
  );

  -- Proveedor adjunta/actualiza factura → Admin (una por grupo/proveedor).
  if new.proveedor_factura_storage_path is not null
     and length (trim (new.proveedor_factura_storage_path)) > 0
     and (
       old.proveedor_factura_storage_path is null
       or length (trim (old.proveedor_factura_storage_path)) = 0
       or old.proveedor_factura_storage_path
            is distinct from new.proveedor_factura_storage_path
     )
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador')
  then
    perform public.mc_notify_all_admins (
      case
        when old.proveedor_factura_storage_path is not null
             and length (trim (old.proveedor_factura_storage_path)) > 0
          then 'Factura del proveedor actualizada'
        else 'Factura del proveedor lista'
      end,
      format (
        'El proveedor adjuntó factura de «%s» (pedido #%s · tienda %s). '
        'Revise y envíe la factura B2B a la tienda en Pedidos.',
        coalesce (v_product, 'pedido'),
        v_folio,
        coalesce (v_aliado_name, 'minorista')
      ),
      'pago',
      v_anchor
    );
  end if;

  -- Admin libera factura B2B → solo la tienda.
  if new.factura_b2b_liberada_at is not null
     and old.factura_b2b_liberada_at is null
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador')
  then
    perform public.mc_insert_notification (
      new.aliado_id,
      'Factura de B2B Conecta disponible',
      format (
        'B2B Conecta envió la factura del pedido #%s%s. Revise el monto en Pedidos.',
        v_folio,
        case
          when new.checkout_group_id is not null
            then ' (su bloque en este carrito)'
          else ''
        end
      ),
      'pago',
      v_anchor
    );
  end if;

  -- Comprobante / efectivo minorista → B2B: solo Admin (no el Mayorista).
  if new.pago_estado_revision = 'en_revision'
     and old.pago_estado_revision is distinct from 'en_revision'
     and public.mc_tr_is_notification_anchor_row (new, 'importador_comprobante')
  then
    if new.comprobante_pago_storage_path is not null
       and length (trim (new.comprobante_pago_storage_path)) > 0
    then
      perform public.mc_notify_all_admins (
        'Comprobante de pago recibido',
        format (
          '%s adjuntó un comprobante del pedido #%s para revisar%s.',
          coalesce (v_aliado_name, 'La tienda'),
          v_folio,
          case
            when new.checkout_group_id is not null
              then ' (varias líneas del mismo carrito)'
            else ''
          end
        ),
        'pago',
        v_anchor
      );
    elsif trim (coalesce (new.pago_metodo, '')) = 'efectivo' then
      perform public.mc_notify_all_admins (
        'Pago en efectivo declarado',
        format (
          '%s declaró pago en efectivo del pedido #%s%s. '
          'Confirme cuando haya recibido el dinero.',
          coalesce (v_aliado_name, 'La tienda'),
          v_folio,
          case
            when new.checkout_group_id is not null
              then ' (varias líneas del mismo carrito)'
            else ''
          end
        ),
        'pago',
        v_anchor
      );
    end if;
  end if;

  -- Resultado de revisión del cobro → tienda (copy B2B Conecta).
  if new.pago_estado_revision is distinct from old.pago_estado_revision
     and new.pago_estado_revision in ('aprobado', 'rechazado')
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador')
  then
    v_nota := nullif (trim (new.pago_comprobante_rechazo_nota), '');

    if new.pago_estado_revision = 'aprobado' then
      perform public.mc_insert_notification (
        new.aliado_id,
        'Pago confirmado por B2B Conecta',
        format (
          case
            when trim (coalesce (new.pago_metodo, '')) = 'efectivo'
              then 'B2B Conecta confirmó la recepción del pago en efectivo del pedido #%s.'
            else 'B2B Conecta confirmó su comprobante de pago del pedido #%s.'
          end,
          v_folio
        ),
        'pago',
        v_anchor
      );
    else
      perform public.mc_insert_notification (
        new.aliado_id,
        'Comprobante de pago rechazado',
        format (
          'B2B Conecta no aprobó su comprobante del pedido #%s.%s',
          v_folio,
          case
            when v_nota is not null then ' Motivo: ' || v_nota
            else ' Revise el pedido y adjunte un nuevo comprobante si corresponde.'
          end
        ),
        'pago',
        v_anchor
      );
    end if;
  end if;

  return new;
end;
$$;

-- ─── Admin comparte comprobante B2B → proveedor ─────────────────────────────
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
  v_cond text;
  v_updated integer;
  v_path text := nullif (btrim (coalesce (p_comprobante_path, '')), '');
  v_file text := nullif (btrim (coalesce (p_comprobante_file_name, '')), '');
  v_ref text := nullif (btrim (coalesce (p_referencia, '')), '');
  v_imp uuid;
  v_anchor uuid;
  v_folio text;
begin
  perform public._assert_administrador ();

  select tr.proveedor_pago_condicion, tr.importador_id
    into v_cond, v_imp
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_cond is null then
    raise exception 'Registre primero la condición de pago al proveedor.';
  end if;

  if v_path is not null
     and v_path not like ('admin_proveedor_pago/' || p_request_id::text || '/%') then
    raise exception 'Ruta de comprobante inválida.';
  end if;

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
        'revision_estado', 'pendiente'
      )
    )
  );

  v_anchor := public.mc_tr_notif_anchor_id (p_request_id);
  v_folio := public.mc_tr_notif_folio (coalesce (v_anchor, p_request_id));

  perform public.mc_insert_notification (
    v_imp,
    'B2B Conecta compartió un comprobante de pago',
    format (
      'B2B Conecta compartió un comprobante de pago del pedido #%s. '
      'Revise el archivo y confirme recepción o reporte una diferencia.',
      v_folio
    ),
    'pago_proveedor_revision',
    coalesce (v_anchor, p_request_id)::text
  );

  return jsonb_build_object(
    'updated', v_updated,
    'confirmado', true,
    'tiene_comprobante', v_path is not null,
    'tiene_referencia', v_ref is not null,
    'revision_estado', 'pendiente'
  );
end;
$$;

revoke all on function public.admin_confirma_pago_proveedor (
  uuid, text, text, text, text
) from public;
grant execute on function public.admin_confirma_pago_proveedor (
  uuid, text, text, text, text
) to authenticated;

-- ─── Mayorista confirma recepción → Admin ───────────────────────────────────
create or replace function public.importador_confirma_pago_b2b (
  p_request_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_updated integer;
  v_anchor uuid;
  v_folio text;
  v_imp_name text;
begin
  if v_uid is null then
    raise exception 'Sesión requerida.';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.importador_id is distinct from v_uid then
    raise exception 'Solo el proveedor de este pedido puede confirmar el pago.';
  end if;

  if v_tr.proveedor_pago_confirmado_at is null then
    raise exception 'Aún no hay pago registrado por B2B Conecta.';
  end if;

  if coalesce (v_tr.proveedor_pago_revision_estado, 'pendiente') = 'recibido' then
    return jsonb_build_object('updated', 0, 'estado', 'recibido');
  end if;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_build_object(
      'revision_estado', 'recibido',
      'revision_at', now ()::text,
      'revision_por', v_uid::text,
      'revision_nota', ''
    )
  );

  v_anchor := public.mc_tr_notif_anchor_id (p_request_id);
  v_folio := public.mc_tr_notif_folio (coalesce (v_anchor, p_request_id));

  select nullif (btrim (p.business_name), '')
    into v_imp_name
  from public.profiles p
  where p.id = v_uid;

  perform public.mc_notify_all_admins (
    'Proveedor confirmó recepción del pago',
    format (
      '%s confirmó la recepción del pago B2B del pedido #%s.',
      coalesce (v_imp_name, 'El mayorista'),
      v_folio
    ),
    'pago_proveedor_revision',
    coalesce (v_anchor, p_request_id)::text
  );

  return jsonb_build_object(
    'updated', v_updated,
    'estado', 'recibido'
  );
end;
$$;

revoke all on function public.importador_confirma_pago_b2b (uuid) from public;
grant execute on function public.importador_confirma_pago_b2b (uuid) to authenticated;

-- ─── Mayorista reporta diferencia → Admin ───────────────────────────────────
create or replace function public.importador_reporta_diferencia_pago_b2b (
  p_request_id uuid,
  p_motivo text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_motivo text := nullif (btrim (coalesce (p_motivo, '')), '');
  v_updated integer;
  v_anchor uuid;
  v_folio text;
  v_imp_name text;
begin
  if v_uid is null then
    raise exception 'Sesión requerida.';
  end if;

  if v_motivo is null or char_length (v_motivo) < 4 then
    raise exception 'Indique el motivo de la diferencia (mín. 4 caracteres).';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.importador_id is distinct from v_uid then
    raise exception 'Solo el proveedor de este pedido puede reportar una diferencia.';
  end if;

  if v_tr.proveedor_pago_confirmado_at is null then
    raise exception 'Aún no hay pago registrado por B2B Conecta.';
  end if;

  v_updated := public._admin_apply_proveedor_pago_scope (
    p_request_id,
    jsonb_build_object(
      'revision_estado', 'diferencia',
      'revision_at', now ()::text,
      'revision_por', v_uid::text,
      'revision_nota', v_motivo
    )
  );

  v_anchor := public.mc_tr_notif_anchor_id (p_request_id);
  v_folio := public.mc_tr_notif_folio (coalesce (v_anchor, p_request_id));

  select nullif (btrim (p.business_name), '')
    into v_imp_name
  from public.profiles p
  where p.id = v_uid;

  perform public.mc_notify_all_admins (
    'Diferencia en pago al proveedor',
    format (
      '%s reportó una diferencia en el comprobante del pedido #%s: %s',
      coalesce (v_imp_name, 'El mayorista'),
      v_folio,
      left (v_motivo, 200)
    ),
    'pago_proveedor_diferencia',
    coalesce (v_anchor, p_request_id)::text
  );

  return jsonb_build_object(
    'updated', v_updated,
    'estado', 'diferencia'
  );
end;
$$;

revoke all on function public.importador_reporta_diferencia_pago_b2b (uuid, text)
  from public;
grant execute on function public.importador_reporta_diferencia_pago_b2b (uuid, text)
  to authenticated;

notify pgrst, 'reload schema';
