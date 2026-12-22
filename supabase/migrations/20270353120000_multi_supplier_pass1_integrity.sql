-- Pasada 1: integridad y aislamiento multiproveedor (checkout_group_id × importador_id).
-- 1) `tr_guard_tr_status_actor`: permite al minorista confirmar recepción de retiro
--    `PICKUP` en `pedido_listo`, alineado con `aliado_marca_pedido_entregado` y la UI.
-- 2) `admin_anula_pedido_por_motolink`: alcance inequívoco `p_scope` ('provider' por
--    defecto; 'checkout' solo cuando Admin elige explícitamente todo el pedido),
--    bloqueo determinístico e inclusión de líneas `pendiente` elegibles.
-- 3) `admin_recalc_pedido_tasa_bcv`: limitado al proveedor seleccionado y a líneas
--    activas en bolívares aún no cobradas (sin afectar divisas, pagadas, retiradas ni
--    otros proveedores).
-- 4) Anclas de notificación (`mc_tr_notif_anchor_id`, `mc_tr_group_anchor_line_id`,
--    `mc_tr_is_notification_anchor_row`): priorizan líneas activas y conservan fallback
--    histórico si todo el grupo está cerrado.

-- ---------------------------------------------------------------------------
-- 1) Confirmación de retiro PICKUP en `tr_guard_tr_status_actor`
-- ---------------------------------------------------------------------------
create or replace function public.tr_guard_tr_status_actor ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text;
begin
  if tg_op <> 'UPDATE' then
    return new;
  end if;

  if old.status is not distinct from new.status then
    return new;
  end if;

  -- Timestamps de etapa (idempotentes).
  if new.status = 'en_preparacion' then
    new.at_en_preparacion := coalesce (new.at_en_preparacion, now ());
  elsif new.status = 'pedido_listo' then
    new.at_pedido_listo := coalesce (new.at_pedido_listo, now ());
  elsif new.status = 'en_transito' then
    new.at_en_transito := coalesce (new.at_en_transito, now ());
  elsif new.status = 'entregado' then
    new.at_entregado := coalesce (new.at_entregado, now ());
  elsif new.status = 'rechazado' then
    new.at_rechazado := coalesce (new.at_rechazado, now ());
  elsif new.status = 'aprobado_admin' then
    new.at_aprobado_admin := coalesce (new.at_aprobado_admin, now ());
  end if;

  if auth.uid () is not null then
    new.status_changed_by := auth.uid ();
    new.status_changed_at := now ();
  end if;

  -- Jobs / service_role sin JWT.
  if auth.uid () is null then
    return new;
  end if;

  select p.role
    into v_role
  from public.profiles p
  where p.id = auth.uid ()
    and p.deactivated_at is null;

  if v_role = 'administrador' then
    return new;
  end if;

  -- Tienda: cierre de recepción (tránsito/enviado o retiro PICKUP listo).
  if v_role = 'aliado'
     and old.aliado_id = auth.uid ()
     and new.status = 'entregado'
     and (
       old.status in ('en_transito', 'enviado')
       or (
         old.customer_delivery_mode = 'PICKUP'
         and old.status = 'pedido_listo'
       )
     ) then
    return new;
  end if;

  -- Tienda: cancelación propia → rechazado.
  if v_role = 'aliado'
     and old.aliado_id = auth.uid ()
     and new.status = 'rechazado'
     and old.status not in ('entregado', 'rechazado') then
    return new;
  end if;

  -- Proveedor: solo cancelación en gestión temprana (no avance de fulfillment).
  if v_role = 'importador'
     and old.importador_id = auth.uid ()
     and new.status = 'rechazado'
     and old.status in ('pendiente', 'aprobado_admin', 'en_preparacion', 'pedido_listo') then
    return new;
  end if;

  raise exception
    'El avance del estado del pedido lo gestiona B2B Conecta.';
end;
$$;

-- ---------------------------------------------------------------------------
-- 2) Anclas de notificaciones: priorizar líneas activas + fallback histórico
-- ---------------------------------------------------------------------------
create or replace function public.mc_tr_notif_anchor_id (
  p_row public.transaction_requests
)
returns uuid
language sql
immutable
as $$
  select coalesce (
    p_row.checkout_group_id,
    p_row.original_checkout_group_id,
    p_row.id
  );
$$;

create or replace function public.mc_tr_group_anchor_line_id (
  p_row public.transaction_requests
)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select coalesce (
    (
      select tr.id
      from public.transaction_requests tr
      where tr.importador_id = p_row.importador_id
        and (
          tr.id = p_row.id
          or (
            coalesce (p_row.checkout_group_id, p_row.original_checkout_group_id) is not null
            and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) =
                coalesce (p_row.checkout_group_id, p_row.original_checkout_group_id)
          )
        )
      order by
        case when tr.status not in ('rechazado', 'cancelado') then 0 else 1 end asc,
        tr.created_at asc nulls last,
        tr.id asc
      limit 1
    ),
    p_row.id
  );
$$;

revoke all on function public.mc_tr_group_anchor_line_id (public.transaction_requests)
  from public;

create or replace function public.mc_tr_is_notification_anchor_row (
  p_row public.transaction_requests,
  p_scope text
)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_anchor uuid;
  v_anchor_row_id uuid;
begin
  v_anchor := public.mc_tr_notif_anchor_id (p_row);

  if p_scope = 'aliado_importador' then
    select tr.id
      into v_anchor_row_id
    from public.transaction_requests tr
    where tr.aliado_id = p_row.aliado_id
      and tr.importador_id = p_row.importador_id
      and public.mc_tr_notif_anchor_id (tr) = v_anchor
    order by
      case when tr.status not in ('rechazado', 'cancelado') then 0 else 1 end asc,
      tr.created_at asc nulls last,
      tr.id asc
    limit 1;

    return p_row.id = v_anchor_row_id;
  elsif p_scope = 'importador_comprobante' then
    select tr.id
      into v_anchor_row_id
    from public.transaction_requests tr
    where tr.importador_id = p_row.importador_id
      and public.mc_tr_notif_anchor_id (tr) = v_anchor
      and coalesce (tr.comprobante_pago_storage_path, '')
        = coalesce (p_row.comprobante_pago_storage_path, '')
    order by
      case when tr.status not in ('rechazado', 'cancelado') then 0 else 1 end asc,
      tr.created_at asc nulls last,
      tr.id asc
    limit 1;

    return p_row.id = v_anchor_row_id;
  end if;

  return true;
end;
$$;

-- ---------------------------------------------------------------------------
-- 3) Anulación desde Admin con alcance explícito ('provider' | 'checkout')
-- ---------------------------------------------------------------------------
drop function if exists public.admin_anula_pedido_por_motolink (uuid, text);

create or replace function public.admin_anula_pedido_por_motolink (
  p_request_id uuid,
  p_motivo text,
  p_scope text default 'provider'
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid ();
  v_scope text := lower (btrim (coalesce (p_scope, 'provider')));
  v_motivo text := btrim (coalesce (p_motivo, ''));
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_buyer_suspended boolean := false;
  v_ids uuid[];
  v_imp_rec record;
begin
  perform public._assert_administrador ();

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  if length (v_motivo) < 3 or length (v_motivo) > 4000 then
    raise exception 'Indique un motivo de anulación de entre 3 y 4000 caracteres';
  end if;

  if v_scope not in ('provider', 'checkout') then
    raise exception 'Alcance de anulación inválido (use provider o checkout).'
      using errcode = '22023';
  end if;

  select *
    into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  v_group := coalesce (v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  select exists (
    select 1
    from public.profiles p
    where p.id = v_tr.aliado_id
      and p.role = 'aliado'
      and p.account_access_status = 'rejected'
      and p.deactivated_at is null
  ) into v_buyer_suspended;

  -- Bloqueo determinístico por id de todas las filas dentro del alcance elegido.
  perform 1
  from public.transaction_requests tr
  where (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and (
      v_scope = 'checkout'
      or tr.importador_id = v_tr.importador_id
    )
  order by tr.id
  for update;

  -- Filas elegibles dentro del alcance:
  -- A) Partidas activas en curso (`aprobado_admin`, `en_preparacion`, `pedido_listo`, `en_transito`, `enviado`).
  -- B) Partidas en `pendiente` cuando el minorista está suspendido sin facturación/pago en ese proveedor,
  --    o cuando ese mismo proveedor ya tiene otra partida en curso dentro del alcance.
  with scoped as (
    select tr.*
    from public.transaction_requests tr
    where (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
      and (
        v_scope = 'checkout'
        or tr.importador_id = v_tr.importador_id
      )
  ),
  supplier_flags as (
    select
      s.importador_id,
      bool_or (
        s.status in (
          'aprobado_admin',
          'en_preparacion',
          'pedido_listo',
          'en_transito',
          'enviado'
        )
      ) as has_in_progress,
      bool_or (
        nullif (btrim (coalesce (s.proveedor_factura_storage_path, '')), '') is not null
        or s.proveedor_factura_submitted_at is not null
        or nullif (btrim (coalesce (s.factura_b2b_storage_path, '')), '') is not null
        or s.factura_b2b_liberada_at is not null
        or nullif (btrim (coalesce (s.comprobante_pago_storage_path, '')), '') is not null
        or s.comprobante_pago_submitted_at is not null
        or s.pago_aprobado_at is not null
        or btrim (coalesce (s.pago_estado_revision, '')) in ('en_revision', 'aprobado')
        or nullif (btrim (coalesce (to_jsonb (s) ->> 'efectivo_respaldo_storage_path', '')), '') is not null
        or (to_jsonb (s) ->> 'efectivo_respaldo_submitted_at') is not null
        or nullif (btrim (coalesce (s.flete_factura_storage_path, '')), '') is not null
        or s.flete_factura_submitted_at is not null
        or nullif (btrim (coalesce (s.flete_comprobante_pago_storage_path, '')), '') is not null
        or s.flete_comprobante_submitted_at is not null
        or s.flete_pago_aprobado_at is not null
        or btrim (coalesce (s.flete_pago_estado_revision, '')) in ('en_revision', 'aprobado')
        or coalesce (s.credito_aplicado_monto, 0) > 0
      ) as has_billing_or_payment
    from scoped s
    group by s.importador_id
  ),
  eligible as (
    select s.id, s.importador_id, s.created_at
    from scoped s
    join supplier_flags sf on sf.importador_id = s.importador_id
    where s.status in (
        'aprobado_admin',
        'en_preparacion',
        'pedido_listo',
        'en_transito',
        'enviado'
      )
      or (
        s.status = 'pendiente'
        and (
          (v_buyer_suspended and not sf.has_billing_or_payment)
          or sf.has_in_progress
        )
      )
  )
  select coalesce (
    array_agg (e.id order by e.created_at nulls last, e.id),
    array[]::uuid[]
  )
    into v_ids
  from eligible e;

  if v_ids is null or cardinality (v_ids) = 0 then
    raise exception
      'Solo se puede anular pedidos en curso (no pendientes de primera gestión, ni entregados ni ya cerrados)';
  end if;

  -- Bloqueo determinístico de inventario antes de restituir stock vía trigger.
  perform 1
  from public.products p
  where p.id in (
    select tr.product_id
    from public.transaction_requests tr
    where tr.id = any (v_ids)
      and coalesce (tr.checkout_stock_debited_qty, 0) > 0
  )
  order by p.id
  for no key update;

  -- Un solo UPDATE atómico sobre las filas elegibles (dispara stock, unlink y notificaciones).
  update public.transaction_requests tr
  set
    status = 'rechazado',
    at_rechazado = now (),
    anulado_por_motolink = true,
    motolink_anulacion_motivo = v_motivo,
    updated_at = now ()
  where tr.id = any (v_ids);

  -- Un mensaje de auditoría por cada proveedor afectado en ambos canales privados.
  for v_imp_rec in
    select distinct on (tr.importador_id)
      tr.id as anchor_id,
      tr.importador_id
    from public.transaction_requests tr
    where tr.id = any (v_ids)
    order by tr.importador_id, tr.created_at asc nulls last, tr.id asc
  loop
    insert into public.transaction_request_messages (
      transaction_request_id,
      author_id,
      author_role,
      audience,
      body
    )
    values
      (
        v_imp_rec.anchor_id,
        v_uid,
        'administrador',
        'admin_aliado',
        format ('Pedido anulado por B2B Conecta. Motivo: %s', v_motivo)
      ),
      (
        v_imp_rec.anchor_id,
        v_uid,
        'administrador',
        'admin_importador',
        format ('Pedido anulado por B2B Conecta. Motivo: %s', v_motivo)
      );
  end loop;
end;
$$;

comment on function public.admin_anula_pedido_por_motolink (uuid, text, text) is
  'Admin: anula las partidas elegibles del almacén (p_scope=provider, por defecto) o del pedido completo (p_scope=checkout explícito).';

revoke all on function public.admin_anula_pedido_por_motolink (uuid, text, text)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_anula_pedido_por_motolink (uuid, text, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- 4) Recálculo de tasa BCV acotado a checkout_group_id × importador_id
--    (solo líneas activas en bolívares pendientes de cobro)
-- ---------------------------------------------------------------------------
create or replace function public.admin_recalc_pedido_tasa_bcv (p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_tasa numeric;
  v_old_tasa numeric;
  v_old_bs numeric;
  v_new_bs numeric;
  v_updated int := 0;
  v_already int := 0;
  v_eligible_ids uuid[];
  v_has_stale boolean := false;
begin
  perform public._assert_administrador ();

  if p_request_id is null then
    raise exception 'Pedido inválido.';
  end if;

  select *
    into v_row
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce (v_row.checkout_group_id, v_row.original_checkout_group_id);
  v_imp := v_row.importador_id;

  -- Bloqueo determinístico estrictamente limitado al proveedor seleccionado.
  perform 1
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
  order by tr.id
  for update;

  -- El límite de "una sola vez" aplica por proveedor dentro del pedido, nunca consume a otros almacenes.
  select count (*)::int
    into v_already
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.tasa_bcv_recalc_at is not null;

  if v_already > 0 then
    raise exception 'Este almacén ya tuvo una actualización de tasa BCV en este pedido. Solo se permite una vez por proveedor.';
  end if;

  select c.value_numeric
    into v_tasa
  from public.app_global_config c
  where c.key = 'tasa_bcv';

  if coalesce (v_tasa, 0) <= 0 then
    raise exception 'No hay tasa BCV vigente para recalcular.';
  end if;

  -- Solo líneas activas de este proveedor, en bolívares (nunca divisas) y pendientes de cobro.
  select coalesce (array_agg (tr.id order by tr.id), array[]::uuid[])
    into v_eligible_ids
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce (tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
    and not coalesce (tr.cancelado_por_aliado, false)
    and not coalesce (tr.anulado_por_motolink, false)
    and upper (btrim (coalesce (tr.metodo_pago_moneda, ''))) <> 'DIVISAS'
    and (
      upper (btrim (coalesce (tr.metodo_pago_moneda, ''))) = 'BOLIVARES'
      or tr.total_bs is not null
      or tr.tasa_bcv_aplicada is not null
    )
    and coalesce (btrim (tr.pago_estado_revision), '') <> 'aprobado'
    and tr.pago_aprobado_at is null;

  if v_eligible_ids is null or cardinality (v_eligible_ids) = 0 then
    raise exception 'No hay líneas activas en bolívares pendientes de cobro para actualizar en este almacén.';
  end if;

  select
    min (tr.tasa_bcv_aplicada) filter (where tr.tasa_bcv_aplicada is not null),
    bool_or (
      tr.tasa_bcv_aplicada is null
      or abs (tr.tasa_bcv_aplicada - v_tasa) > 0.00005
    ),
    coalesce (sum (tr.total_bs), 0)
    into v_old_tasa, v_has_stale, v_old_bs
  from public.transaction_requests tr
  where tr.id = any (v_eligible_ids);

  if not coalesce (v_has_stale, false) then
    raise exception 'La tasa congelada de este almacén ya coincide con la tasa vigente.';
  end if;

  update public.transaction_requests tr
  set
    tasa_bcv_aplicada = v_tasa,
    total_bs = round (
      coalesce (tr.total_ref, tr.precio_total_usd, 0) * v_tasa,
      2
    ),
    tasa_bcv_recalc_at = now (),
    updated_at = now ()
  where tr.id = any (v_eligible_ids);

  get diagnostics v_updated = row_count;

  select coalesce (sum (tr.total_bs), 0)
    into v_new_bs
  from public.transaction_requests tr
  where tr.id = any (v_eligible_ids);

  return jsonb_build_object (
    'updated_rows', v_updated,
    'checkout_group_id', v_group,
    'importador_id', v_imp,
    'old_tasa', v_old_tasa,
    'new_tasa', v_tasa,
    'old_total_bs', v_old_bs,
    'new_total_bs', v_new_bs
  );
end;
$$;

comment on function public.admin_recalc_pedido_tasa_bcv (uuid) is
  'Admin: reaplica una sola vez la tasa BCV vigente a líneas activas en bolívares pendientes de cobro del proveedor seleccionado.';

revoke all on function public.admin_recalc_pedido_tasa_bcv (uuid) from public;
grant execute on function public.admin_recalc_pedido_tasa_bcv (uuid) to authenticated;

notify pgrst, 'reload schema';
