-- =============================================================================
-- Multi-supplier hardening — Pass 3 (idempotent migration, local-first)
--
-- Scope:
--   A. Security & privacy:
--      - Storage RLS isolation on `order-invoices` across warehouses sharing a
--        `checkout_group_id`, preserving legacy `bundle_<checkout_group_id>/...`
--        ONLY when the object matches a stored invoice path on the caller's row.
--      - `factura_b2b` download RLS resilient to retired anchor rows.
--      - Mediated postventa messages (`admin_aliado` / `admin_importador`),
--        zero PII leakage in `advance_replacement_order`,
--        `mc_apply_checkout_importer_credits`, `tr_notify_pedido_moroso_on_entregado`,
--        and `tr_notify_pedido_pago_regularizado` (plus anchor deduplication).
--   B. Payment & document consistency:
--      - `tr_pago_importador_pendiente_moroso` aligned to liberated B2B invoice
--        (preserving historical pre-mediation compatibility only when applicable).
--      - Atomic warehouse-scoped reservation guards + auto-supersede pending
--        reservation proposals when a warehouse is fully cancelled.
--      - Atomic server-side RPC `importer_submit_proveedor_factura_grupo`
--        (allowing re-upload after `'rechazado'` and locking only on `'recibido'`).
--      - Deterministic locks & active-only filters in `admin_aprobar_pago_aliado`
--        and `admin_rechazar_comprobante_pago`.
--   C. Adjustments & finance:
--      - Preserve original `precio_unitario_proveedor` on partial qty reduction
--        and propagate carrier/document fields on substitute lines in
--        `aliado_respond_catalog_adjustment`.
--      - Include `aprobado_admin` in `aliado_effective_open_exposure`.
--      - Keep `total_ref` and `total_bs` coherent in `mc_apply_checkout_importer_credits`.
--   D. Status transitions, transport, pickup, freight & legacy RPCs:
--      - Preserve pre-assigned `carrier_decision` on transition to `pedido_listo`.
--      - Uniform active-line checks & full-warehouse pickup gate in
--        `admin_avanza_pedido_estado`.
--      - Atomic warehouse-scoped `admin_set_pedido_ruta_maps_url`,
--        `importer_confirm_pickup_location`, `importer_submit_flete_factura_grupo`,
--        `aliado_registra_comprobante_flete_pago`,
--        `importador_set_flete_pago_revision_estado`.
--      - Close/restrict legacy 1-row RPCs (`aliado_select_carrier_for_pedido` 3-arg,
--        `importador_set_pago_revision_estado`, legacy qty-adjustment proposals).
--   E. Notifications, reminders & counters:
--      - Keep Admin badge counting 1 per checkout (`checkout_group_id`); fix
--        Aliado PICKUP `pedido_listo` and Importador cancelled reservation rows.
--      - Fix `admin_pending_action_notification_ids` predicates & warehouse lookup.
--      - Count distinct delinquent warehouses in `run_aliado_pago_pendiente_reminders`.
--      - Defer `trg_mc_notify_tr_insert` so notifications report full warehouse
--        and multi-warehouse checkout totals without duplicates.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- A.1 Storage RLS isolation on `order-invoices`
-- -----------------------------------------------------------------------------
create or replace function public.order_inv_storage_importador_puede_acceder(
  object_name text
)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $function$
  select exists (
    select 1
    from public.transaction_requests tr
    where tr.importador_id = auth.uid ()
      and (
        -- Modern per-warehouse path: <request_id>/...
        (
          (storage.foldername(object_name))[1]
            not in ('factura_b2b', 'admin_proveedor_pago', 'admin_factura_proveedor')
          and (storage.foldername(object_name))[1] not like 'bundle\_%' escape '\'
          and tr.id::text = (storage.foldername(object_name))[1]
        )
        -- Historical path: bundle_<checkout_group_id>/... ONLY when exact path
        -- belongs to an invoice registered on a row of this importer.
        or (
          (storage.foldername(object_name))[1] like 'bundle\_%' escape '\'
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id)::text
            = substring((storage.foldername(object_name))[1] from 8)
          and (
            nullif(btrim(coalesce(tr.proveedor_factura_storage_path, '')), '') = object_name
            or nullif(btrim(coalesce(tr.flete_factura_storage_path, '')), '') = object_name
          )
        )
      )
  );
$function$;

drop policy if exists order_inv_select_participants on storage.objects;
create policy order_inv_select_participants
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'order-invoices'::text
    and (
      public._profiles_caller_is_admin ()
      or (
        (storage.foldername(name))[1]
          <> all (array['factura_b2b'::text, 'admin_proveedor_pago'::text, 'admin_factura_proveedor'::text])
        and public.order_inv_storage_importador_puede_acceder(name)
      )
      or (
        (storage.foldername(name))[1] = 'factura_b2b'::text
        and exists (
          select 1
          from public.transaction_requests tr
          where tr.aliado_id = auth.uid ()
            and tr.factura_b2b_liberada_at is not null
            and nullif(btrim(coalesce(tr.factura_b2b_storage_path, '')), '') is not null
            and tr.factura_b2b_storage_path = objects.name
        )
      )
    )
  );

drop policy if exists order_inv_insert_owner on storage.objects;
create policy order_inv_insert_owner
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'order-invoices'::text
    and (storage.foldername(name))[1]
      <> all (array['factura_b2b'::text, 'admin_proveedor_pago'::text, 'admin_factura_proveedor'::text])
    and (
      -- New uploads must live under the importer's own <request_id>/... folder.
      (
        (storage.foldername(name))[1] not like 'bundle\_%' escape '\'
        and exists (
          select 1
          from public.transaction_requests tr
          where tr.importador_id = auth.uid ()
            and tr.id::text = (storage.foldername(objects.name))[1]
        )
      )
      -- Legacy upsert strictly limited to a bundle object already bound to this importer.
      or (
        (storage.foldername(name))[1] like 'bundle\_%' escape '\'
        and public.order_inv_storage_importador_puede_acceder(name)
      )
    )
  );

drop policy if exists order_inv_update_owner on storage.objects;
create policy order_inv_update_owner
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'order-invoices'::text
    and public.order_inv_storage_importador_puede_acceder(name)
  )
  with check (
    bucket_id = 'order-invoices'::text
    and public.order_inv_storage_importador_puede_acceder(name)
  );

drop policy if exists order_inv_delete_owner on storage.objects;
create policy order_inv_delete_owner
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'order-invoices'::text
    and public.order_inv_storage_importador_puede_acceder(name)
  );

-- -----------------------------------------------------------------------------
-- A.2 Mediated postventa messages & zero PII leakage in replacement/credits
-- -----------------------------------------------------------------------------
create or replace function public.register_order_postventa_caso(
  p_request_id uuid,
  p_kind text,
  p_body text,
  p_affected_qty integer default null,
  p_requested_resolution text default null,
  p_evidence jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_tr public.transaction_requests%rowtype;
  v_role text;
  v_audience text;
  v_kind text := lower(btrim(coalesce(p_kind, '')));
  v_body text := btrim(coalesce(p_body, ''));
  v_pref text := lower(btrim(coalesce(p_requested_resolution, '')));
  v_evidence jsonb := coalesce(p_evidence, '[]'::jsonb);
  v_anchor timestamptz;
  v_id uuid;
  v_at timestamptz := now();
  v_title text;
  v_qty integer;
  v_product_name text;
  v_message text;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;
  if v_kind not in ('devolucion', 'queja') then
    raise exception 'Indique si es una devolución o una queja.';
  end if;
  if char_length(v_body) < 3 then
    raise exception 'Escriba qué ocurrió (mínimo 3 caracteres).';
  end if;
  if not public.order_message_attachments_ok(v_evidence) then
    raise exception 'La evidencia no es válida. Use hasta 3 fotos o 1 video.';
  end if;

  select *
    into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.aliado_id = v_uid then
    v_role := 'aliado';
    v_audience := 'admin_aliado';
  elsif v_tr.importador_id = v_uid then
    v_role := 'importador';
    v_audience := 'admin_importador';
  else
    raise exception 'Solo la tienda o el proveedor de este pedido pueden registrarlo.';
  end if;

  if v_kind = 'devolucion' and v_role <> 'aliado' then
    raise exception 'Solo la tienda puede registrar la observación.';
  end if;

  if v_tr.status <> 'entregado' then
    raise exception 'Solo se registra en un pedido entregado.';
  end if;

  v_anchor := coalesce(v_tr.at_entregado, v_tr.updated_at);
  if v_anchor is null or v_anchor < now() - interval '7 days' then
    raise exception 'El plazo de 7 días para una observación terminó.';
  end if;

  if exists (
    select 1
    from public.order_postventa_casos c
    where c.transaction_request_id = p_request_id
      and c.kind = v_kind
  ) then
    raise exception 'Eso ya quedó registrado en este pedido.';
  end if;

  if v_kind = 'devolucion' then
    if v_pref <> '' and v_pref not in ('credito', 'cambio') then
      raise exception 'La solución indicada no es válida.';
    end if;
    if jsonb_array_length(v_evidence) < 1 then
      raise exception 'Adjunte al menos una foto o un video.';
    end if;
    if exists (
      select 1
      from jsonb_array_elements(v_evidence) e
      where split_part(coalesce(e ->> 'path', ''), '/', 1)
        is distinct from p_request_id::text
    ) then
      raise exception 'La evidencia no corresponde a este pedido.';
    end if;
  else
    v_pref := '';
    v_evidence := '[]'::jsonb;
  end if;

  v_qty := coalesce(p_affected_qty, nullif(v_tr.cantidad, 0), 1);
  if v_qty < 1 then
    v_qty := 1;
  end if;
  if coalesce(v_tr.cantidad, 0) > 0 and v_qty > v_tr.cantidad then
    raise exception 'La cantidad no puede superar las unidades de este producto en el pedido.';
  end if;

  select nullif(btrim(p.name), '')
    into v_product_name
  from public.products p
  where p.id = v_tr.product_id;

  if v_product_name is null then
    v_product_name := 'Producto del pedido';
  end if;

  insert into public.order_postventa_casos (
    transaction_request_id,
    kind,
    body,
    opened_by,
    opened_role,
    created_at,
    product_id,
    product_name,
    affected_qty,
    requested_resolution,
    evidence,
    status
  )
  values (
    p_request_id,
    v_kind,
    v_body,
    v_uid,
    v_role,
    v_at,
    v_tr.product_id,
    v_product_name,
    v_qty,
    nullif(v_pref, ''),
    v_evidence,
    'abierta'
  )
  returning id into v_id;

  if v_kind = 'devolucion' then
    update public.transaction_requests
      set postventa_devolucion_at = v_at
      where id = p_request_id;
    v_title := 'Observación del pedido';
    v_message := v_title
      || '. Producto: '
      || v_product_name
      || '. Unidades: '
      || v_qty::text
      || '. '
      || v_body;
  else
    update public.transaction_requests
      set postventa_queja_at = v_at
      where id = p_request_id;
    v_title := 'Queja registrada';
    v_message := v_title
      || ' en este pedido. Producto: '
      || v_product_name
      || '. Unidades: '
      || v_qty::text
      || '. '
      || v_body;
  end if;

  -- Mediated channel only: Admin <-> corresponding party (never 'shared').
  insert into public.transaction_request_messages (
    transaction_request_id,
    author_id,
    author_role,
    body,
    attachments,
    audience
  )
  values (
    p_request_id,
    v_uid,
    v_role,
    v_message,
    v_evidence,
    v_audience
  );

  return jsonb_build_object(
    'id', v_id,
    'kind', v_kind,
    'body', v_body,
    'opened_role', v_role,
    'created_at', v_at,
    'product_id', v_tr.product_id,
    'product_name', v_product_name,
    'affected_qty', v_qty,
    'requested_resolution', nullif(v_pref, ''),
    'status', 'abierta'
  );
end;
$function$;

create or replace function public.resolve_order_postventa_caso(
  p_request_id uuid,
  p_resolution text,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_tr public.transaction_requests%rowtype;
  v_caso public.order_postventa_casos%rowtype;
  v_resolution text := lower(btrim(coalesce(p_resolution, '')));
  v_note text := btrim(coalesce(p_note, ''));
  v_qty integer;
  v_unit numeric;
  v_credit numeric(14, 4);
  v_at timestamptz := now();
  v_product text;
  v_amount_label text;
  v_body text;
  v_title text;
  v_status text;
  v_note_id uuid;
  v_free integer;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;
  if v_resolution not in ('cambio', 'credito', 'rechazo') then
    raise exception 'Indique crédito, cambio de producto o rechazo.';
  end if;
  if v_resolution = 'rechazo' and char_length(v_note) < 3 then
    raise exception 'Escriba por qué no acepta la devolución.';
  end if;

  select *
    into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  if v_tr.importador_id is distinct from v_uid then
    raise exception 'Solo el proveedor de este pedido puede responder la devolución.';
  end if;

  select *
    into v_caso
  from public.order_postventa_casos c
  where c.transaction_request_id = p_request_id
    and c.kind = 'devolucion'
  for update;

  if not found then
    raise exception 'Primero tiene que existir una devolución registrada.';
  end if;

  if v_caso.status is distinct from 'abierta' or v_caso.resolution is not null then
    raise exception 'Esta devolución ya tiene una respuesta.';
  end if;

  v_qty := coalesce(v_caso.affected_qty, nullif(v_tr.cantidad, 0), 1);
  if v_qty < 1 then
    v_qty := 1;
  end if;

  v_unit := coalesce(v_tr.precio_unitario_aliado, 0);
  if v_unit <= 0 and coalesce(v_tr.cantidad, 0) > 0 then
    v_unit := coalesce(v_tr.precio_total_usd, 0) / v_tr.cantidad;
  end if;
  if v_unit < 0 then
    v_unit := 0;
  end if;

  v_product := coalesce(nullif(btrim(v_caso.product_name), ''), 'el producto');

  if v_resolution = 'credito' then
    v_credit := round(v_unit * v_qty, 4);
    if v_credit <= 0 then
      raise exception 'Este producto no tiene un monto para dejar como crédito.';
    end if;
    v_status := 'aprobada_credito';
    v_title := 'Crédito a favor';
    v_amount_label := trim(to_char(v_credit, 'FM999999990.00'));
    v_body := 'Crédito de '
      || v_amount_label
      || ' REF registrado para el próximo pedido vía B2B Conecta. Producto: '
      || v_product
      || '. Unidades: '
      || v_qty::text
      || '.';
  elsif v_resolution = 'cambio' then
    if v_caso.product_id is null then
      raise exception 'Este producto ya no está en el catálogo. No se puede reservar el cambio.';
    end if;
    select pr.stock - pr.stock_reserved
      into v_free
    from public.products pr
    where pr.id = v_caso.product_id
    for update;
    if v_free is null or v_free < v_qty then
      raise exception 'No hay stock libre para reservar el cambio.';
    end if;
    update public.products
      set stock_reserved = stock_reserved + v_qty
      where id = v_caso.product_id;
    v_credit := null;
    v_status := 'aprobada_cambio';
    v_title := 'Cambio de producto';
    v_body := 'Cambio de producto aprobado sin costo para coordinación con B2B Conecta. Producto: '
      || v_product
      || '. Unidades: '
      || v_qty::text
      || '. Queda pendiente de retiro.';
  else
    v_credit := null;
    v_status := 'rechazada';
    v_title := 'Devolución no aceptada';
    v_body := 'El proveedor no aceptó la devolución. ' || v_note;
  end if;

  update public.order_postventa_casos
    set
      resolution = case when v_resolution = 'rechazo' then null else v_resolution end,
      credit_amount = v_credit,
      resolved_at = v_at,
      resolved_by = v_uid,
      status = v_status,
      rejection_note = case when v_resolution = 'rechazo' then v_note else null end
    where id = v_caso.id;

  update public.transaction_requests
    set
      postventa_resolucion = v_resolution,
      postventa_credito_monto = v_credit
    where id = p_request_id;

  if v_resolution = 'credito' then
    insert into public.aliado_importer_credit_notes (
      aliado_id,
      importador_id,
      caso_id,
      amount,
      remaining,
      status,
      erp_reference
    )
    values (
      v_tr.aliado_id,
      v_tr.importador_id,
      v_caso.id,
      v_credit,
      v_credit,
      'vigente',
      'NC-' || left(v_caso.id::text, 8)
    )
    returning id into v_note_id;
  elsif v_resolution = 'cambio' then
    insert into public.replacement_orders (
      caso_id,
      source_transaction_request_id,
      product_id,
      qty,
      commercial_amount,
      status
    )
    values (
      v_caso.id,
      p_request_id,
      v_caso.product_id,
      v_qty,
      0,
      'pendiente_retiro'
    );
  end if;

  -- Mediated channel Admin <-> Importador only (never 'shared').
  insert into public.transaction_request_messages (
    transaction_request_id,
    author_id,
    author_role,
    body,
    audience
  )
  values (
    p_request_id,
    v_uid,
    'importador',
    v_body,
    'admin_importador'
  );

  return jsonb_build_object(
    'id', v_caso.id,
    'resolution', v_resolution,
    'status', v_status,
    'credit_amount', v_credit,
    'credit_note_id', v_note_id,
    'resolved_at', v_at,
    'affected_qty', v_qty,
    'product_name', v_product,
    'rejection_note', case when v_resolution = 'rechazo' then v_note else null end
  );
end;
$function$;

create or replace function public.advance_replacement_order(
  p_caso_id uuid,
  p_status text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_row public.replacement_orders%rowtype;
  v_next text := lower(btrim(coalesce(p_status, '')));
  v_tr public.transaction_requests%rowtype;
  v_name text;
  v_folio text;
  v_notify uuid;
  v_title text;
  v_body text;
  v_audience text;
begin
  if v_uid is null then
    raise exception 'No autenticado';
  end if;
  if v_next not in ('en_transito', 'entregado') then
    raise exception 'Indique si el cambio va en tránsito o ya se entregó.';
  end if;

  select *
    into v_row
  from public.replacement_orders r
  where r.caso_id = p_caso_id
  for update;

  if not found then
    raise exception 'No hay un cambio de producto para este caso.';
  end if;

  select *
    into v_tr
  from public.transaction_requests tr
  where tr.id = v_row.source_transaction_request_id;

  if v_row.status = 'pendiente_retiro' and v_next = 'en_transito' then
    if v_tr.importador_id is distinct from v_uid then
      raise exception 'Solo el proveedor puede marcar el cambio en tránsito.';
    end if;
  elsif v_row.status = 'en_transito' and v_next = 'entregado' then
    if v_tr.aliado_id is distinct from v_uid then
      raise exception 'Solo la tienda puede confirmar que recibió el cambio.';
    end if;
    if v_row.product_id is not null then
      update public.products
        set
          stock = stock - v_row.qty,
          stock_reserved = stock_reserved - v_row.qty
        where id = v_row.product_id
          and stock >= v_row.qty
          and stock_reserved >= v_row.qty;
      if not found then
        raise exception 'No se pudo descontar el stock del cambio.';
      end if;
    end if;
  else
    raise exception 'Ese paso no corresponde al estado actual del cambio.';
  end if;

  update public.replacement_orders
    set status = v_next, updated_at = now()
    where id = v_row.id;

  v_folio := public.mc_tr_notif_folio(public.mc_tr_notif_anchor_id(v_tr));

  if v_next = 'en_transito' then
    v_name := coalesce(public.mc_warehouse_label(v_tr.importador_id), 'Almacén');
    v_notify := v_tr.aliado_id;
    v_title := v_name || ' · Cambio en tránsito';
    v_body := v_name || ': el cambio de producto del pedido #' || v_folio || ' va en camino.';
    v_audience := 'admin_aliado';
  else
    -- Mediated copy to importer: never expose retailer business_name.
    v_notify := v_tr.importador_id;
    v_title := 'B2B Conecta · Cambio recibido';
    v_body := 'B2B Conecta confirmó la recepción del cambio de producto del pedido #' || v_folio || '.';
    v_audience := 'admin_importador';
  end if;

  if v_notify is not null then
    perform public.mc_insert_notification_dedup (
      v_notify,
      v_title,
      v_body,
      'pedido',
      public.mc_tr_group_anchor_line_id(v_tr)::text,
      v_audience,
      'replacement:' || v_row.id::text || ':' || v_next
    );
  end if;

  return jsonb_build_object('id', v_row.id, 'status', v_next);
end;
$function$;

-- -----------------------------------------------------------------------------
-- B.1 Delinquency aligned to liberated B2B invoice + mediated notifications
-- -----------------------------------------------------------------------------
create or replace function public.tr_pago_importador_pendiente_moroso(
  p_row public.transaction_requests
)
returns boolean
language sql
stable
as $function$
  select
    coalesce(p_row.pago_estado_revision, '') <> 'aprobado'
    and (
      -- Mediated flow: retailer payment is enabled only when B2B invoice is liberated.
      (
        p_row.factura_b2b_liberada_at is not null
        and nullif(btrim(coalesce(p_row.factura_b2b_storage_path, '')), '') is not null
      )
      -- Historical pre-mediation fallback only.
      or (
        public._tr_is_historical_pre_mediation(p_row)
        and nullif(btrim(coalesce(p_row.proveedor_factura_storage_path, '')), '') is not null
      )
    );
$function$;

drop trigger if exists trg_clear_aliado_pago_reminder_tr on public.transaction_requests;
create trigger trg_clear_aliado_pago_reminder_tr
  after update of status, pago_estado_revision, factura_b2b_liberada_at, factura_b2b_storage_path, proveedor_factura_storage_path, carrier_flete_pago_modo_snapshot, flete_factura_storage_path, flete_comprobante_pago_storage_path, flete_pago_estado_revision
  on public.transaction_requests
  for each row
  execute function public.tr_clear_aliado_pago_reminder_on_tr_update();

create or replace function public.tr_notify_pedido_moroso_on_entregado()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_group uuid;
  v_group_anchor text;
  v_folio text;
  v_warehouse text;
  v_aliado_name text;
  v_imp_name text;
  v_pago_es text;
  v_units integer;
  v_lines integer;
begin
  if new.status <> 'entregado'::text
     or old.status is not distinct from 'entregado'::text then
    return new;
  end if;

  if not public.tr_is_moroso_pago_pendiente (new) then
    return new;
  end if;

  -- Fire once per warehouse block (checkout_group_id x importador_id).
  if not public.mc_tr_is_notification_anchor_row (new, 'aliado_importador') then
    return new;
  end if;

  v_group := coalesce(new.checkout_group_id, new.original_checkout_group_id);
  v_group_anchor := public.mc_tr_group_anchor_line_id(new)::text;
  v_folio := public.mc_tr_notif_folio(public.mc_tr_notif_anchor_id(new));
  v_warehouse := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');
  v_pago_es := public.mc_tr_pago_estado_label_es(new.pago_estado_revision);

  select
    coalesce(sum(tr.cantidad), 0)::integer,
    count(*)::integer
  into v_units, v_lines
  from public.transaction_requests tr
  where tr.importador_id = new.importador_id
    and tr.status not in ('rechazado', 'cancelado')
    and (
      tr.id = new.id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );

  select nullif(trim(p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  select nullif(trim(p.business_name), '')
    into v_imp_name
  from public.profiles p
  where p.id = new.importador_id;

  -- 1) Retailer notification (mediated: warehouse label only, never supplier PII).
  perform public.mc_insert_notification_dedup (
    new.aliado_id,
    'Pedido moroso · pago pendiente',
    format(
      'Recibió el pedido #%s de %s (%s uds · %s partida(s)). El pago ante B2B Conecta figura %s. '
      'Registre su comprobante hasta que sea aprobado.',
      v_folio,
      v_warehouse,
      v_units,
      v_lines,
      v_pago_es
    ),
    'morosidad',
    v_group_anchor,
    'admin_aliado',
    'moroso:aliado:' || v_group_anchor
  );

  -- 2) Admins only (never notify importer about retailer payment / PII).
  perform public.mc_notify_all_admins_dedup (
    'Pedido moroso',
    format(
      'Pedido #%s entregado (%s uds) · %s → %s · cobro minorista %s.',
      v_folio,
      v_units,
      coalesce(v_aliado_name, 'aliado'),
      coalesce(v_imp_name, 'importador'),
      v_pago_es
    ),
    'morosidad',
    v_group_anchor,
    'admin_aliado',
    'moroso:admin:' || v_group_anchor
  );

  return new;
end;
$function$;

create or replace function public.tr_notify_pedido_pago_regularizado()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_group_anchor text;
  v_folio text;
  v_warehouse text;
  v_was_moroso boolean;
  v_now_ok boolean;
begin
  if new.status <> 'entregado'::text then
    return new;
  end if;

  v_was_moroso := public.tr_is_moroso_pago_pendiente (old);
  v_now_ok := not public.tr_is_moroso_pago_pendiente (new);

  if not v_was_moroso or not v_now_ok then
    return new;
  end if;

  if coalesce(old.pago_estado_revision, '') = coalesce(new.pago_estado_revision, '')
     and coalesce(old.flete_pago_estado_revision, '')
       = coalesce(new.flete_pago_estado_revision, '') then
    return new;
  end if;

  -- Fire once per warehouse block.
  if not public.mc_tr_is_notification_anchor_row (new, 'aliado_importador') then
    return new;
  end if;

  v_group_anchor := public.mc_tr_group_anchor_line_id(new)::text;
  v_folio := public.mc_tr_notif_folio(public.mc_tr_notif_anchor_id(new));
  v_warehouse := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');

  -- Retailer only (mediated: do not leak retailer payment status to importer).
  perform public.mc_insert_notification_dedup (
    new.aliado_id,
    'Pago confirmado',
    format(
      'Los pagos pendientes del pedido #%s (%s) quedaron al día. Ya no figura como moroso.',
      v_folio,
      v_warehouse
    ),
    'pago',
    v_group_anchor,
    'admin_aliado',
    'moroso_reg:aliado:' || v_group_anchor || ':' || coalesce(new.pago_aprobado_at::text, now()::text)
  );

  return new;
end;
$function$;

-- -----------------------------------------------------------------------------
-- B.2 Reservation integrity per warehouse (deterministic locks, full-group lock,
--     active-stage check on accept, auto-supersede on warehouse cancellation)
-- -----------------------------------------------------------------------------
create or replace function public.admin_propone_reserva_pedido(
  p_request_id uuid,
  p_vence_fecha date
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_anchor uuid;
  v_active_count integer := 0;
  v_active_units integer := 0;
  v_has_blocked_stage boolean := false;
  v_today_ccs date := (now() at time zone 'America/Caracas')::date;
  v_expires_at timestamptz;
  v_existing public.order_reservation_proposals%rowtype;
  v_prop_id uuid;
  v_msg_id uuid;
  v_updated integer := 0;
  v_folio text;
  v_fecha_es text;
  v_locked boolean := false;
begin
  perform public._assert_administrador ();

  if p_vence_fecha is null then
    raise exception 'Indique la fecha de vencimiento de la reserva.'
      using errcode = 'P0001';
  end if;

  if p_vence_fecha < v_today_ccs then
    raise exception 'La fecha de vencimiento de la reserva no puede ser anterior a hoy.'
      using errcode = 'P0001';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  -- Deterministic row lock across all active lines of this warehouse.
  perform tr.id
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
  order by tr.id
  for update;

  select
    count(*)::integer,
    coalesce(sum(tr.cantidad), 0)::integer,
    coalesce(bool_or(tr.status in ('en_transito', 'enviado', 'entregado')), false)
  into v_active_count, v_active_units, v_has_blocked_stage
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  if v_active_count = 0 then
    raise exception 'No se puede proponer reserva en un pedido cancelado.'
      using errcode = 'P0001';
  end if;

  if v_active_units <= 0 then
    raise exception 'No se puede proponer reserva sin mercancía activa.'
      using errcode = 'P0001';
  end if;

  if v_has_blocked_stage then
    raise exception 'La etapa actual del pedido no permite proponer reserva.'
      using errcode = 'P0001';
  end if;

  select tr.id
    into v_anchor
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
  order by tr.created_at asc, tr.id asc
  limit 1;

  select exists (
    select 1
    from public.transaction_requests tr
    where tr.importador_id = v_imp
      and (
        tr.id = v_anchor
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
      and tr.status not in ('rechazado', 'cancelado')
      and tr.reserva_propuesta_estado = 'aceptada'
      and tr.reserva_vence_at is not null
      and tr.reserva_vence_at >= now()
  ) into v_locked;

  if v_locked then
    raise exception
      'La reserva ya fue aceptada por el importador y está bloqueada hasta su vencimiento.'
      using errcode = 'P0001';
  end if;

  v_expires_at := ((p_vence_fecha::timestamp + time '23:59:59') at time zone 'America/Caracas');
  v_fecha_es := to_char(p_vence_fecha, 'DD/MM/YYYY');
  v_folio := public.mc_tr_notif_folio(coalesce(v_group, v_anchor));

  select * into v_existing
  from public.order_reservation_proposals p
  where p.importador_id = v_imp
    and p.status = 'pendiente'
    and (
      (v_group is not null and p.checkout_group_id = v_group)
      or (v_group is null and p.anchor_request_id = v_anchor)
    )
  order by p.created_at desc
  limit 1;

  if found and v_existing.proposed_date = p_vence_fecha then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'proposal_id', v_existing.id,
      'message_id', v_existing.message_id,
      'proposed_date', v_existing.proposed_date,
      'expires_at', v_existing.expires_at,
      'status', v_existing.status
    );
  end if;

  update public.order_reservation_proposals p
  set status = 'superseded'
  where p.importador_id = v_imp
    and p.status = 'pendiente'
    and (
      (v_group is not null and p.checkout_group_id = v_group)
      or (v_group is null and p.anchor_request_id = v_anchor)
    );

  insert into public.order_reservation_proposals (
    anchor_request_id,
    checkout_group_id,
    importador_id,
    proposed_date,
    expires_at,
    status,
    proposed_by
  )
  values (
    v_anchor,
    v_group,
    v_imp,
    p_vence_fecha,
    v_expires_at,
    'pendiente',
    v_uid
  )
  returning id into v_prop_id;

  insert into public.transaction_request_messages (
    transaction_request_id,
    author_id,
    author_role,
    body,
    audience
  )
  values (
    v_anchor,
    v_uid,
    'administrador',
    'Propuesta de reserva · vence ' || v_fecha_es || ' [reserva_propuesta:' || v_prop_id::text || ']',
    'admin_importador'
  )
  returning id into v_msg_id;

  update public.order_reservation_proposals
  set message_id = v_msg_id
  where id = v_prop_id;

  update public.transaction_requests tr
  set
    reserva_propuesta_id = v_prop_id,
    reserva_propuesta_estado = 'pendiente',
    reserva_propuesta_vence_at = v_expires_at,
    reserva_propuesta_respondida_at = null,
    reserva_propuesta_rechazo_nota = null,
    updated_at = now()
  where tr.importador_id = v_imp
    and (
      tr.id = v_anchor
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  get diagnostics v_updated = row_count;

  perform public.mc_insert_notification_dedup(
    v_imp,
    'Propuesta de reserva de B2B Conecta',
    format(
      'B2B Conecta propone vencer la reserva del pedido #%s el %s. Acepte o rechace en el chat privado.',
      v_folio,
      v_fecha_es
    ),
    'reserva_propuesta',
    v_anchor::text,
    'admin_importador',
    'reserva_propuesta:' || v_prop_id::text
  );

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'updated', v_updated,
    'proposal_id', v_prop_id,
    'message_id', v_msg_id,
    'proposed_date', p_vence_fecha,
    'expires_at', v_expires_at,
    'status', 'pendiente'
  );
end;
$function$;

create or replace function public.admin_clear_pedido_reserva(p_request_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_imp uuid;
  v_locked boolean := false;
  v_updated integer := 0;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);
  v_imp := v_tr.importador_id;

  -- Deterministic lock on all active lines of this warehouse.
  perform tr.id
  from public.transaction_requests tr
  where tr.importador_id = v_imp
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
  order by tr.id
  for update;

  -- Enforce accepted reservation lock across ANY active line of this warehouse.
  select exists (
    select 1
    from public.transaction_requests tr
    where tr.importador_id = v_imp
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
      and tr.status not in ('rechazado', 'cancelado')
      and tr.reserva_propuesta_estado = 'aceptada'
      and tr.reserva_vence_at is not null
      and tr.reserva_vence_at >= now()
  ) into v_locked;

  if v_locked then
    raise exception
      'La reserva aceptada por el importador está bloqueada hasta su vencimiento.'
      using errcode = 'P0001';
  end if;

  update public.order_reservation_proposals p
  set status = 'superseded'
  where p.importador_id = v_imp
    and p.status = 'pendiente'
    and (
      (v_group is not null and p.checkout_group_id = v_group)
      or (v_group is null and p.anchor_request_id = p_request_id)
    );

  update public.transaction_requests tr
  set
    reserva_confirmada_at = null,
    reserva_vence_at = null,
    reserva_confirmada_por = null,
    reserva_nota = null,
    reserva_propuesta_id = null,
    reserva_propuesta_estado = null,
    reserva_propuesta_vence_at = null,
    reserva_propuesta_respondida_at = null,
    reserva_propuesta_rechazo_nota = null,
    updated_at = now()
  where tr.importador_id = v_imp
    and tr.status not in ('rechazado', 'cancelado')
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    );

  get diagnostics v_updated = row_count;
  return jsonb_build_object('updated', v_updated, 'importador_id', v_imp);
end;
$function$;

create or replace function public.importador_responde_reserva_propuesta(
  p_proposal_id uuid,
  p_decision text,
  p_motivo text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid ();
  v_prop public.order_reservation_proposals%rowtype;
  v_dec text := lower(btrim(coalesce(p_decision, '')));
  v_motivo text := nullif(btrim(coalesce(p_motivo, '')), '');
  v_active_count integer := 0;
  v_has_blocked_stage boolean := false;
  v_active_anchor uuid;
  v_updated integer := 0;
  v_now timestamptz := now();
  v_folio text;
  v_fecha_es text;
  v_imp_name text;
begin
  if v_uid is null then
    raise exception 'Sesión requerida.' using errcode = '42501';
  end if;

  if v_dec not in ('aceptada', 'rechazada') then
    raise exception 'Decisión inválida. Use aceptada o rechazada.'
      using errcode = 'P0001';
  end if;

  select * into v_prop
  from public.order_reservation_proposals p
  where p.id = p_proposal_id
  for update;

  if not found then
    raise exception 'Propuesta de reserva no encontrada.'
      using errcode = 'P0001';
  end if;

  if v_prop.importador_id is distinct from v_uid then
    raise exception 'Solo el importador asignado puede responder esta propuesta.'
      using errcode = '42501';
  end if;

  if v_prop.status = v_dec then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'updated', 0,
      'proposal_id', v_prop.id,
      'status', v_prop.status,
      'expires_at', v_prop.expires_at
    );
  end if;

  if v_prop.status <> 'pendiente' then
    raise exception 'Esta propuesta ya no está pendiente (estado: %).', v_prop.status
      using errcode = 'P0001';
  end if;

  -- Deterministic lock on active warehouse lines before responding.
  perform tr.id
  from public.transaction_requests tr
  where tr.importador_id = v_prop.importador_id
    and (
      tr.id = v_prop.anchor_request_id
      or (
        v_prop.checkout_group_id is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id)
              = v_prop.checkout_group_id
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
  order by tr.id
  for update;

  select
    count(*)::integer,
    coalesce(bool_or(tr.status in ('en_transito', 'enviado', 'entregado')), false)
  into v_active_count, v_has_blocked_stage
  from public.transaction_requests tr
  where tr.importador_id = v_prop.importador_id
    and (
      tr.id = v_prop.anchor_request_id
      or (
        v_prop.checkout_group_id is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id)
              = v_prop.checkout_group_id
      )
    )
    and tr.status not in ('rechazado', 'cancelado');

  if v_active_count = 0 then
    raise exception 'No se puede responder una propuesta de reserva en un pedido cancelado.'
      using errcode = 'P0001';
  end if;

  if v_dec = 'aceptada' and v_has_blocked_stage then
    raise exception 'El pedido ya fue despachado o entregado y no admite aceptar la reserva.'
      using errcode = 'P0001';
  end if;

  if v_dec = 'aceptada' and v_prop.expires_at < v_now then
    raise exception
      'La fecha propuesta ya venció. Solicite a B2B Conecta una nueva propuesta.'
      using errcode = 'P0001';
  end if;

  select tr.id
    into v_active_anchor
  from public.transaction_requests tr
  where tr.importador_id = v_prop.importador_id
    and (
      tr.id = v_prop.anchor_request_id
      or (
        v_prop.checkout_group_id is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id)
              = v_prop.checkout_group_id
      )
    )
    and tr.status not in ('rechazado', 'cancelado')
  order by tr.created_at asc nulls last, tr.id asc
  limit 1;

  update public.order_reservation_proposals
  set
    status = v_dec,
    responded_by = v_uid,
    responded_at = v_now,
    rejection_reason = case when v_dec = 'rechazada' then v_motivo else null end
  where id = v_prop.id;

  if v_dec = 'aceptada' then
    update public.transaction_requests tr
    set
      reserva_confirmada_at = v_now,
      reserva_vence_at = v_prop.expires_at,
      reserva_confirmada_por = v_prop.proposed_by,
      reserva_nota = null,
      reserva_propuesta_id = v_prop.id,
      reserva_propuesta_estado = 'aceptada',
      reserva_propuesta_vence_at = v_prop.expires_at,
      reserva_propuesta_respondida_at = v_now,
      reserva_propuesta_rechazo_nota = null,
      updated_at = v_now
    where tr.importador_id = v_prop.importador_id
      and (
        tr.id = v_prop.anchor_request_id
        or (
          v_prop.checkout_group_id is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id)
                = v_prop.checkout_group_id
        )
      )
      and tr.status not in ('rechazado', 'cancelado');
  else
    update public.transaction_requests tr
    set
      reserva_propuesta_id = v_prop.id,
      reserva_propuesta_estado = 'rechazada',
      reserva_propuesta_vence_at = v_prop.expires_at,
      reserva_propuesta_respondida_at = v_now,
      reserva_propuesta_rechazo_nota = v_motivo,
      updated_at = v_now
    where tr.importador_id = v_prop.importador_id
      and (
        tr.id = v_prop.anchor_request_id
        or (
          v_prop.checkout_group_id is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id)
                = v_prop.checkout_group_id
        )
      )
      and tr.status not in ('rechazado', 'cancelado');
  end if;

  get diagnostics v_updated = row_count;

  v_folio := public.mc_tr_notif_folio(
    coalesce(v_prop.checkout_group_id, v_prop.anchor_request_id)
  );
  v_fecha_es := to_char(v_prop.proposed_date, 'DD/MM/YYYY');
  v_imp_name := coalesce(public.mc_profile_label(v_uid), 'El importador');

  if v_dec = 'aceptada' then
    perform public.mc_notify_all_admins_dedup(
      'Reserva aceptada por el importador',
      format(
        '%s aceptó la reserva del pedido #%s (vence %s). La fecha quedó bloqueada.',
        v_imp_name,
        v_folio,
        v_fecha_es
      ),
      'reserva_respuesta',
      coalesce(v_active_anchor, v_prop.anchor_request_id)::text,
      'admin_importador',
      'reserva_resp:' || v_prop.id::text || ':aceptada'
    );
  else
    perform public.mc_notify_all_admins_dedup(
      'Propuesta de reserva rechazada',
      left(
        format(
          '%s rechazó la fecha %s del pedido #%s%s. Puede proponer una nueva fecha.',
          v_imp_name,
          v_fecha_es,
          v_folio,
          case when v_motivo is not null then ': ' || v_motivo else '' end
        ),
        280
      ),
      'reserva_respuesta',
      coalesce(v_active_anchor, v_prop.anchor_request_id)::text,
      'admin_importador',
      'reserva_resp:' || v_prop.id::text || ':rechazada'
    );
  end if;

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'updated', v_updated,
    'proposal_id', v_prop.id,
    'status', v_dec,
    'expires_at', v_prop.expires_at
  );
end;
$function$;

create or replace function public.tr_supersede_reservation_on_warehouse_cancelled()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_group uuid;
  v_has_active boolean;
begin
  if new.status not in ('rechazado', 'cancelado')
     or old.status in ('rechazado', 'cancelado') then
    return new;
  end if;

  v_group := coalesce(new.checkout_group_id, new.original_checkout_group_id);

  select exists (
    select 1
    from public.transaction_requests tr
    where tr.importador_id = new.importador_id
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.id = new.id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
  ) into v_has_active;

  if not v_has_active then
    update public.order_reservation_proposals p
    set status = 'superseded'
    where p.importador_id = new.importador_id
      and p.status = 'pendiente'
      and (
        (v_group is not null and p.checkout_group_id = v_group)
        or (v_group is null and p.anchor_request_id = new.id)
      );
  end if;

  return new;
end;
$function$;

drop trigger if exists trg_supersede_reservation_on_warehouse_cancelled on public.transaction_requests;
create trigger trg_supersede_reservation_on_warehouse_cancelled
  after update of status on public.transaction_requests
  for each row
  execute function public.tr_supersede_reservation_on_warehouse_cancelled();

-- -----------------------------------------------------------------------------
-- B.3 Atomic server-side RPC for supplier invoice upload/replacement
-- -----------------------------------------------------------------------------
create or replace function public.importer_submit_proveedor_factura_grupo(
  p_request_id uuid,
  p_storage_path text,
  p_file_name text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_path text := nullif(btrim(coalesce(p_storage_path, '')), '');
  v_file_name text := nullif(btrim(coalesce(p_file_name, '')), '');
  v_active_ids uuid[] := '{}';
  v_old_paths text[] := '{}';
  v_line public.transaction_requests%rowtype;
  v_prop public.order_reservation_proposals%rowtype;
  v_now timestamptz := now();
  v_anchor uuid;
  v_updated integer := 0;
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  if not exists (
    select 1
    from public.profiles p
    where p.id = v_uid
      and p.role = 'importador'
  ) then
    raise exception 'Solo el importador puede adjuntar la factura del proveedor.'
      using errcode = '42501';
  end if;

  if v_path is null then
    raise exception 'Ruta de la factura requerida.' using errcode = 'P0001';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.' using errcode = 'P0001';
  end if;

  if v_tr.importador_id is distinct from v_uid then
    raise exception 'No autorizado: las líneas deben ser de su almacén.'
      using errcode = '42501';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  for v_line in
    select *
    from public.transaction_requests tr
    where tr.importador_id = v_uid
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
    order by tr.id
    for update
  loop
    v_active_ids := array_append(v_active_ids, v_line.id);

    if v_line.status not in ('pendiente', 'aprobado_admin', 'en_preparacion', 'pedido_listo') then
      raise exception
        'Solo puede adjuntar o reemplazar la factura antes de marcar el pedido en tránsito.'
        using errcode = 'P0001';
    end if;

    -- Lock ONLY when supplier already confirmed payment receipt ('recibido').
    -- Allows updating invoice if previous B2B payment proof was rejected ('rechazado').
    if lower(btrim(coalesce(v_line.proveedor_pago_revision_estado, ''))) = 'recibido' then
      raise exception
        'Pago confirmado · factura bloqueada en solo lectura.'
        using errcode = 'P0001';
    end if;

    -- Validate accepted, non-expired reservation on every active line.
    declare
      v_prop_st text := lower(btrim(coalesce(v_line.reserva_propuesta_estado, '')));
      v_vencida boolean := v_line.reserva_vence_at is not null and v_line.reserva_vence_at < v_now;
      v_aceptada boolean := (v_prop_st = 'aceptada' and not v_vencida);
      v_legacy boolean := (
        v_prop_st = ''
        and (v_line.reserva_confirmada_at is not null or v_line.reserva_vence_at is not null)
        and not v_vencida
      );
    begin
      if not v_aceptada and not v_legacy then
        if v_prop_st = 'pendiente' then
          raise exception 'Acepte la reserva propuesta por Administración antes de adjuntar la factura.'
            using errcode = 'P0001';
        elsif v_prop_st = 'rechazada' then
          raise exception 'Reserva rechazada. Espere una nueva propuesta de Administración.'
            using errcode = 'P0001';
        elsif v_vencida then
          raise exception 'La reserva está vencida. Reconfirme disponibilidad con Administración.'
            using errcode = 'P0001';
        else
          raise exception 'Espere a que Administración proponga y se acepte la reserva.'
            using errcode = 'P0001';
        end if;
      end if;
    end;

    if v_line.reserva_propuesta_id is not null then
      select * into v_prop
      from public.order_reservation_proposals p
      where p.id = v_line.reserva_propuesta_id;

      if not found then
        raise exception 'Espere a que Administración proponga y se acepte la reserva.'
          using errcode = 'P0001';
      end if;
      if v_prop.status = 'superseded' then
        raise exception 'La reserva anterior quedó reemplazada tras el ajuste. Espere una nueva propuesta de Administración.'
          using errcode = 'P0001';
      elsif v_prop.status = 'pendiente' then
        raise exception 'Acepte la reserva propuesta por Administración antes de adjuntar la factura.'
          using errcode = 'P0001';
      elsif v_prop.status = 'rechazada' then
        raise exception 'Reserva rechazada. Espere una nueva propuesta de Administración.'
          using errcode = 'P0001';
      elsif v_prop.status <> 'aceptada' then
        raise exception 'Espere a que Administración proponga y se acepte la reserva.'
          using errcode = 'P0001';
      elsif v_prop.expires_at is not null and v_prop.expires_at < v_now then
        raise exception 'La reserva está vencida. Reconfirme disponibilidad con Administración.'
          using errcode = 'P0001';
      end if;
    end if;

    if nullif(btrim(coalesce(v_line.proveedor_factura_storage_path, '')), '') is not null
       and btrim(v_line.proveedor_factura_storage_path) <> v_path
       and not (btrim(v_line.proveedor_factura_storage_path) = any (v_old_paths)) then
      v_old_paths := array_append(v_old_paths, btrim(v_line.proveedor_factura_storage_path));
    end if;
  end loop;

  if coalesce(array_length(v_active_ids, 1), 0) = 0 then
    raise exception 'No hay líneas activas en este almacén para adjuntar factura.'
      using errcode = 'P0001';
  end if;

  v_anchor := v_active_ids[1];

  update public.transaction_requests tr
  set
    proveedor_factura_storage_path = v_path,
    proveedor_factura_file_name = coalesce(v_file_name, v_path),
    proveedor_factura_submitted_at = v_now,
    proveedor_factura_uploaded_by = v_uid,
    proveedor_factura_uploaded_by_role = 'importador',
    updated_at = v_now
  where tr.id = any (v_active_ids);

  get diagnostics v_updated = row_count;

  return jsonb_build_object(
    'ok', true,
    'updated', v_updated,
    'anchor_id', v_anchor,
    'old_paths', to_jsonb(v_old_paths)
  );
end;
$function$;

grant execute on function public.importer_submit_proveedor_factura_grupo(uuid, text, text)
  to authenticated;

-- -----------------------------------------------------------------------------
-- B.4 Admin payment approval/rejection: active-only + deterministic lock
-- -----------------------------------------------------------------------------
create or replace function public.admin_aprobar_pago_aliado(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_path text;
  v_updated integer := 0;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  -- Deterministic lock across all active lines of this warehouse.
  perform tr.id
  from public.transaction_requests tr
  where tr.importador_id = v_tr.importador_id
    and tr.status not in ('rechazado', 'cancelado')
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
  order by tr.id
  for update;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if v_tr.status in ('rechazado', 'cancelado') then
    raise exception 'No se puede aprobar el pago de una partida cancelada';
  end if;

  if coalesce(trim(v_tr.pago_estado_revision), '') <> 'en_revision' then
    raise exception 'El pago no está en revisión';
  end if;

  if trim(coalesce(v_tr.pago_metodo, '')) = 'efectivo' then
    null;
  elsif v_tr.comprobante_pago_storage_path is null
     or length(trim(v_tr.comprobante_pago_storage_path)) = 0 then
    raise exception 'No hay comprobante para aprobar';
  end if;

  v_path := nullif(btrim(coalesce(v_tr.comprobante_pago_storage_path, '')), '');

  update public.transaction_requests tr
  set
    pago_estado_revision = 'aprobado',
    pago_comprobante_rechazo_nota = null,
    pago_aprobado_at = coalesce(tr.pago_aprobado_at, now()),
    confirmado_por = auth.uid(),
    updated_at = now()
  where tr.importador_id = v_tr.importador_id
    and tr.status not in ('rechazado', 'cancelado')
    and coalesce(trim(tr.pago_estado_revision), '') = 'en_revision'
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        and (
          (v_path is not null
            and nullif(btrim(coalesce(tr.comprobante_pago_storage_path, '')), '') = v_path)
          or (v_path is null
            and coalesce(tr.pago_metodo, '') = coalesce(v_tr.pago_metodo, ''))
        )
      )
    );

  get diagnostics v_updated = row_count;
  if v_updated < 1 then
    raise exception 'El pago no está en revisión o el pedido no existe';
  end if;

  perform public._admin_resolve_order_incidents_of_kind (
    p_request_id,
    'entrega_sin_cobro',
    auth.uid (),
    'Cobro al minorista confirmado (comprobante aprobado).'
  );
end;
$function$;

create or replace function public.admin_rechazar_comprobante_pago(
  p_request_id uuid,
  p_nota text default null
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_path text;
  v_nota text;
  v_updated integer := 0;
begin
  perform public._assert_administrador ();

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'El pago no está en revisión o el pedido no existe';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  perform tr.id
  from public.transaction_requests tr
  where tr.importador_id = v_tr.importador_id
    and tr.status not in ('rechazado', 'cancelado')
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
  order by tr.id
  for update;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if v_tr.status in ('rechazado', 'cancelado') then
    raise exception 'No se puede rechazar el pago de una partida cancelada';
  end if;

  if coalesce(trim(v_tr.pago_estado_revision), '') = 'aprobado' then
    raise exception 'El cobro ya está confirmado; no se puede rechazar el comprobante.';
  end if;

  if coalesce(trim(v_tr.pago_estado_revision), '') <> 'en_revision' then
    raise exception 'El pago no está en revisión o el pedido no existe';
  end if;

  v_nota := nullif(btrim(coalesce(p_nota, '')), '');
  v_path := nullif(btrim(coalesce(v_tr.comprobante_pago_storage_path, '')), '');

  update public.transaction_requests tr
  set
    pago_estado_revision = 'rechazado',
    pago_comprobante_rechazo_nota = v_nota,
    pago_aprobado_at = null,
    confirmado_por = auth.uid(),
    updated_at = now()
  where tr.importador_id = v_tr.importador_id
    and tr.status not in ('rechazado', 'cancelado')
    and coalesce(trim(tr.pago_estado_revision), '') = 'en_revision'
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        and (
          (v_path is not null
            and nullif(btrim(coalesce(tr.comprobante_pago_storage_path, '')), '') = v_path)
          or (v_path is null
            and coalesce(tr.pago_metodo, '') = coalesce(v_tr.pago_metodo, ''))
        )
      )
    );

  get diagnostics v_updated = row_count;
  if v_updated < 1 then
    raise exception 'El pago no está en revisión o el pedido no existe';
  end if;
end;
$function$;

-- -----------------------------------------------------------------------------
-- C.1 Adjustments: preserve `precio_unitario_proveedor` & propagate warehouse
--     carrier/document fields to substitute lines; guard against B2B invoice
-- -----------------------------------------------------------------------------
create or replace function public.importer_propose_catalog_adjustment(
  p_request_id uuid,
  p_quantities jsonb,
  p_note text,
  p_additions jsonb,
  p_expected jsonb
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_user uuid := auth.uid();
  v_anchor public.transaction_requests%rowtype;
  v_line public.transaction_requests%rowtype;
  v_proposal uuid := gen_random_uuid();
  v_note text := nullif(btrim(p_note), '');
  v_qty integer;
  v_changed integer := 0;
  quote jsonb;
  v_seen integer := 0;
  v_kept integer := 0;
  v_prev_proposals uuid[] := '{}';
  v_chat_body text;
begin
  select * into v_anchor from public.transaction_requests
  where id = p_request_id and importador_id = v_user;
  if not found or not exists (
    select 1 from public.profiles where id = v_user and role = 'importador'
  ) then
    raise exception 'Pedido no disponible.';
  end if;
  if jsonb_typeof(p_quantities) is distinct from 'object'
     or char_length(v_note) > 500 then
    raise exception 'Propuesta inválida.';
  end if;

  for v_line in
    select * from public.transaction_requests
    where importador_id = v_user
      and aliado_id = v_anchor.aliado_id
      and (id = p_request_id or checkout_group_id = v_anchor.checkout_group_id)
      and status = 'pendiente'
    order by id for update
  loop
    if v_line.qty_adjustment_status in ('en_revision_b2b', 'pendiente_aliado')
       or v_line.checkout_group_id is distinct from v_anchor.checkout_group_id then
      raise exception 'El pedido ya tiene un ajuste en revisión o enviado al aliado.';
    end if;
    if nullif(btrim(coalesce(v_line.proveedor_factura_storage_path, '')), '') is not null
       or nullif(btrim(coalesce(v_line.factura_b2b_storage_path, '')), '') is not null
       or nullif(btrim(coalesce(v_line.factura_url, '')), '') is not null
       or nullif(btrim(coalesce(v_line.comprobante_pago_storage_path, '')), '') is not null
       or coalesce(v_line.credito_aplicado_monto, 0) > 0 then
      raise exception 'Este pedido tiene factura, comprobante o crédito aplicado. Coordine el ajuste antes de cambiar cantidades.';
    end if;

    if v_line.qty_adjustment_proposal_id is not null
       and not (v_line.qty_adjustment_proposal_id = any(v_prev_proposals)) then
      v_prev_proposals := array_append(v_prev_proposals, v_line.qty_adjustment_proposal_id);
    end if;

    v_qty := v_line.cantidad;
    if p_quantities ? v_line.id::text then
      v_seen := v_seen + 1;
      if jsonb_typeof(p_quantities -> v_line.id::text) <> 'number'
         or (p_quantities ->> v_line.id::text) !~ '^[0-9]+$' then
        raise exception 'Indique cantidades enteras.';
      end if;
      v_qty := (p_quantities ->> v_line.id::text)::integer;
    end if;
    if v_qty > v_line.cantidad then
      raise exception 'La cantidad propuesta supera la solicitada.';
    end if;
    if v_qty <> v_line.cantidad then
      v_changed := v_changed + 1;
    end if;
    if v_qty > 0 then
      v_kept := v_kept + 1;
    end if;

    update public.transaction_requests set
      proposal_catalog_summary = null,
      qty_adjustment_proposal_id = v_proposal,
      qty_adjustment_status = 'en_revision_b2b',
      qty_adjustment_offered = v_qty,
      qty_adjustment_solicitada_snapshot = v_line.cantidad,
      qty_adjustment_note = v_note,
      updated_at = now()
    where id = v_line.id;
  end loop;

  if v_seen <> (select count(*) from jsonb_object_keys(p_quantities))
     or ((v_changed = 0 or v_kept = 0) and coalesce(p_additions, '{}'::jsonb) = '{}'::jsonb) then
    raise exception 'Ajuste al menos un producto y conserve al menos uno en el pedido.';
  end if;

  quote := public.order_proposal_quote(p_request_id, p_quantities, p_additions);
  if quote -> 'issues' <> '[]'::jsonb then
    raise exception '%', quote -> 'issues';
  end if;
  if quote is distinct from p_expected then
    raise exception 'La cotización cambió. Revise la propuesta.';
  end if;

  insert into public.order_proposal_catalog (
    proposal_id, supplier_id, buyer_id, items, status, requested_by, requested_at
  ) values (
    v_proposal, v_user, v_anchor.aliado_id, quote, 'en_revision_b2b', v_user, now()
  );

  if cardinality(v_prev_proposals) > 0 then
    update public.order_proposal_catalog
    set status = 'reemplazada',
        replaced_by = v_proposal,
        replaced_at = now()
    where proposal_id = any(v_prev_proposals)
      and status in ('en_revision_b2b', 'correccion_proveedor', 'rechazado_aliado', 'pendiente_aliado');
  end if;

  update public.transaction_requests
  set proposal_catalog_summary = quote
  where qty_adjustment_proposal_id = v_proposal;

  v_chat_body := public.order_adjustment_proposal_chat_body(v_proposal, v_note, quote);
  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, body, audience
  ) values (
    v_anchor.id, v_user, 'importador',
    'Solicitud de ajuste enviada a B2B Conecta.' || E'\n' || v_chat_body,
    'admin_importador'
  );

  insert into public.notifications (
    user_id, title, body, type, related_id, channel_audience, dedup_key
  )
  select
    p.id,
    'Solicitud de ajuste de cantidad',
    format('El proveedor solicitó ajustar %s partida(s). Revisa y decide si enviarlo al aliado.', v_changed),
    'envio',
    v_anchor.id::text,
    'admin_importador',
    'qty_adj_req:' || v_proposal::text || ':' || p.id::text
  from public.profiles p
  where p.role = 'administrador';
end;
$function$;

create or replace function public.aliado_respond_catalog_adjustment(
  p_proposal_id uuid,
  p_accept boolean,
  p_expected jsonb
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_user uuid := auth.uid();
  v_prop public.order_proposal_catalog%rowtype;
  v_line public.transaction_requests%rowtype;
  v_anchor public.transaction_requests%rowtype;
  v_inserted_id uuid;
  v_first_inserted_id uuid;
  saved jsonb;
  v_live jsonb;
  quantities jsonb;
  additions jsonb;
  item jsonb;
  group_id uuid;
  v_ratio numeric;
begin
  if p_accept is null or not exists (
    select 1 from public.profiles where id = v_user and role = 'aliado'
  ) then
    raise exception 'Respuesta inválida.';
  end if;

  select * into v_prop
  from public.order_proposal_catalog
  where proposal_id = p_proposal_id and buyer_id = v_user
  for update;

  if not found then
    raise exception 'Propuesta no disponible.';
  end if;

  if (p_accept and v_prop.status = 'aceptado')
     or (not p_accept and v_prop.status = 'rechazado_aliado') then
    return;
  end if;

  if v_prop.status <> 'pendiente_aliado' then
    raise exception 'Esta propuesta ya no está vigente para responder (estado: %).', v_prop.status;
  end if;

  saved := v_prop.items;
  if saved is null or saved is distinct from p_expected then
    raise exception 'Actualice el detalle de la propuesta.';
  end if;

  if p_accept then
    select * into strict v_anchor
    from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id
      and aliado_id = v_user
    order by id limit 1 for update;

    select jsonb_object_agg(id::text, qty_adjustment_offered)
      into quantities
    from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id;

    select coalesce(jsonb_object_agg(
      x ->> 'id',
      case when x ? 'replaces'
        then jsonb_build_object('qty', x -> 'qty', 'replaces', x -> 'replaces')
        else x -> 'qty' end
    ), '{}') into additions
    from jsonb_array_elements(saved -> 'items') x;

    perform id from public.products where id in (
      select key::uuid from jsonb_each(additions)
    ) order by id for update;

    v_live := public.order_proposal_quote(v_anchor.id, quantities, additions);
    if v_live is distinct from saved or (v_live -> 'issues') <> '[]'::jsonb then
      raise exception 'El stock, el precio o las condiciones cambiaron. Rechace esta propuesta para que B2B la actualice.';
    end if;

    group_id := coalesce(v_anchor.checkout_group_id, v_anchor.id);
    perform set_config('b2b.applying_approved_qty_adjustment', 'true', true);
    perform set_config(
      'b2b.checkout_delivery_v2',
      jsonb_build_object(
        'user_id', v_user,
        'suppliers', jsonb_build_object(
          v_anchor.importador_id::text,
          jsonb_build_object(
            'mode', v_anchor.customer_delivery_mode,
            'location_id', v_anchor.customer_pickup_location_id,
            'snapshot', v_anchor.customer_delivery_snapshot
          )
        )
      )::text,
      true
    );

    for item in select value from jsonb_array_elements(saved -> 'items') loop
      insert into public.transaction_requests (
        aliado_id, importador_id, product_id, status, cantidad,
        precio_total_usd, precio_base_aliado_total, precio_unitario_proveedor, precio_unitario_aliado,
        destino_entrega_usa_perfil, destino_entrega_texto, destino_entrega_maps_url, checkout_group_id,
        discount_rules, commission_rate_snapshot, promo_campaign_id,
        importer_carrier_id, importer_carrier_driver_id,
        carrier_decision, carrier_decision_at, carrier_selected_at,
        carrier_company_name_snapshot, carrier_fee_usd_snapshot,
        carrier_flete_pago_modo_snapshot, carrier_eta_hours_snapshot,
        carrier_distance_km_snapshot, carrier_accepted_pago_metodos_snapshot,
        carrier_pago_instrucciones_snapshot,
        transporte_asignacion_nota, transporte_asignacion_at, transporte_asignacion_por,
        admin_ruta_maps_url,
        metodo_pago_moneda, tasa_bcv_aplicada, total_ref, total_bs,
        customer_delivery_mode, customer_pickup_location_id, customer_delivery_snapshot,
        pickup_location_id, pickup_location_mode, pickup_carrier_id,
        pickup_label, pickup_direccion, pickup_ciudad, pickup_estado, pickup_maps_url,
        minorista_pago_condicion, proveedor_pago_condicion
      )
      select
        v_user, v_anchor.importador_id, (item ->> 'id')::uuid, 'pendiente', q,
        round((item ->> 'usd')::numeric * q, 4),
        round((item ->> 'usd')::numeric * q, 4),
        (item ->> 'base')::numeric,
        (item ->> 'usd')::numeric,
        v_anchor.destino_entrega_usa_perfil, v_anchor.destino_entrega_texto,
        v_anchor.destino_entrega_maps_url, group_id,
        jsonb_build_object(
          'checkout_pricing_version', 1,
          'checkout_payment_currency', v_anchor.metodo_pago_moneda,
          'checkout_ref_unit', r,
          'checkout_usd_unit', (item ->> 'usd')::numeric
        ),
        v_anchor.commission_rate_snapshot, (item ->> 'campaign_id')::uuid,
        v_anchor.importer_carrier_id, v_anchor.importer_carrier_driver_id,
        v_anchor.carrier_decision, v_anchor.carrier_decision_at, v_anchor.carrier_selected_at,
        v_anchor.carrier_company_name_snapshot, v_anchor.carrier_fee_usd_snapshot,
        v_anchor.carrier_flete_pago_modo_snapshot, v_anchor.carrier_eta_hours_snapshot,
        v_anchor.carrier_distance_km_snapshot, v_anchor.carrier_accepted_pago_metodos_snapshot,
        v_anchor.carrier_pago_instrucciones_snapshot,
        v_anchor.transporte_asignacion_nota, v_anchor.transporte_asignacion_at, v_anchor.transporte_asignacion_por,
        v_anchor.admin_ruta_maps_url,
        v_anchor.metodo_pago_moneda, v_anchor.tasa_bcv_aplicada,
        round(r * q, 2),
        case when v_anchor.tasa_bcv_aplicada is not null
          then round(r * q * v_anchor.tasa_bcv_aplicada, 2)
          else null end,
        v_anchor.customer_delivery_mode, v_anchor.customer_pickup_location_id, v_anchor.customer_delivery_snapshot,
        v_anchor.pickup_location_id, v_anchor.pickup_location_mode, v_anchor.pickup_carrier_id,
        v_anchor.pickup_label, v_anchor.pickup_direccion, v_anchor.pickup_ciudad, v_anchor.pickup_estado, v_anchor.pickup_maps_url,
        v_anchor.minorista_pago_condicion, v_anchor.proveedor_pago_condicion
      from (
        select (item ->> 'qty')::integer q,
               (item ->> 'ref')::numeric r
      ) prices
      returning id into v_inserted_id;

      if v_first_inserted_id is null then
        v_first_inserted_id := v_inserted_id;
      end if;
    end loop;
  end if;

  for v_line in
    select * from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id
      and aliado_id = v_user
    order by id for update
  loop
    if v_anchor.id is null or v_anchor.qty_adjustment_offered = 0 then
      v_anchor := v_line;
    end if;
    if v_line.status <> 'pendiente'
       or v_line.qty_adjustment_status is distinct from 'pendiente_aliado'
       or v_line.qty_adjustment_solicitada_snapshot is distinct from v_line.cantidad
       or v_line.qty_adjustment_offered is null then
      raise exception 'El pedido cambió. Actualice la ficha.';
    end if;

    if not p_accept then
      update public.transaction_requests
      set qty_adjustment_status = 'rechazado_aliado',
          updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = v_line.cantidad then
      update public.transaction_requests
      set checkout_group_id = case when additions <> '{}'::jsonb then group_id else checkout_group_id end,
          proposal_catalog_summary = null,
          qty_adjustment_proposal_id = null,
          qty_adjustment_status = null,
          qty_adjustment_offered = null,
          qty_adjustment_note = null,
          qty_adjustment_solicitada_snapshot = null,
          updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = 0 then
      update public.transaction_requests
      set proposal_catalog_summary = null,
          qty_adjustment_proposal_id = null,
          qty_adjustment_status = 'aceptado',
          status = 'rechazado',
          at_rechazado = now(),
          importador_cancelacion_motivo = 'Producto sin disponibilidad en el ajuste aceptado.',
          original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id, group_id),
          checkout_group_id = null,
          updated_at = now()
      where id = v_line.id;
    else
      v_ratio := v_line.qty_adjustment_offered::numeric / v_line.cantidad;
      update public.transaction_requests
      set checkout_group_id = case when additions <> '{}'::jsonb then group_id else checkout_group_id end,
          proposal_catalog_summary = null,
          qty_adjustment_proposal_id = null,
          qty_adjustment_status = 'aceptado',
          cantidad = v_line.qty_adjustment_offered,
          precio_total_usd = round(v_line.precio_total_usd * v_ratio, 4),
          precio_base_aliado_total = round(coalesce(v_line.precio_base_aliado_total, v_line.precio_total_usd) * v_ratio, 4),
          -- Preserve original supplier unit cost; never derive from retailer selling total.
          precio_unitario_proveedor = v_line.precio_unitario_proveedor,
          precio_unitario_aliado = coalesce(
            v_line.precio_unitario_aliado,
            round(coalesce(v_line.precio_base_aliado_total, v_line.precio_total_usd) / v_line.cantidad, 6)
          ),
          total_ref = case when v_line.total_ref is not null then round(v_line.total_ref * v_ratio, 2) else null end,
          total_bs = case when v_line.total_bs is not null then round(v_line.total_bs * v_ratio, 2) else null end,
          updated_at = now()
      where id = v_line.id;
    end if;
  end loop;

  if v_anchor.id is null then
    raise exception 'La propuesta ya no está pendiente.';
  end if;

  if p_accept and v_anchor.qty_adjustment_offered = 0 and v_first_inserted_id is not null then
    select * into v_anchor from public.transaction_requests where id = v_first_inserted_id;
  end if;

  if p_accept then
    update public.order_reservation_proposals p
    set status = 'superseded'
    where p.importador_id = v_anchor.importador_id
      and p.status in ('pendiente', 'aceptada')
      and (
        (group_id is not null and p.checkout_group_id = group_id)
        or (group_id is null and p.anchor_request_id = v_anchor.id)
      );

    update public.transaction_requests tr
    set
      reserva_confirmada_at = null,
      reserva_vence_at = null,
      reserva_confirmada_por = null,
      reserva_nota = null,
      reserva_propuesta_id = null,
      reserva_propuesta_estado = null,
      reserva_propuesta_vence_at = null,
      reserva_propuesta_respondida_at = null,
      reserva_propuesta_rechazo_nota = null,
      updated_at = now()
    where tr.importador_id = v_anchor.importador_id
      and (
        tr.id = v_anchor.id
        or (
          group_id is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = group_id
        )
      )
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.reserva_propuesta_id is not null
        or tr.reserva_propuesta_estado is not null
        or tr.reserva_vence_at is not null
        or tr.reserva_confirmada_at is not null
      );
  end if;

  update public.order_proposal_catalog
  set status = case when p_accept then 'aceptado' else 'rechazado_aliado' end,
      responded_by = v_user,
      responded_at = now()
  where proposal_id = p_proposal_id;

  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, body, audience
  ) values (
    v_anchor.id, v_user, 'aliado',
    case when p_accept
      then 'La tienda aceptó el ajuste de cantidad. Las partidas fueron actualizadas.'
      else 'La tienda rechazó el ajuste de cantidad. Se conservan las cantidades originales para revisión de B2B Conecta.'
    end,
    'admin_aliado'
  );

  insert into public.notifications (
    user_id, title, body, type, related_id, channel_audience, dedup_key
  )
  select
    p.id,
    case when p_accept then 'Ajuste de cantidad aceptado' else 'Ajuste de cantidad rechazado' end,
    case when p_accept
      then 'El aliado aceptó el ajuste de cantidad. Las partidas quedaron actualizadas.'
      else 'El aliado rechazó el ajuste de cantidad. Las cantidades originales se conservan; decide cómo continuar.'
    end,
    'envio',
    v_anchor.id::text,
    'admin_aliado',
    'qty_adj_resp:' || p_proposal_id::text || ':' || p.id::text
  from public.profiles p
  where p.role = 'administrador';

  if p_accept then
    insert into public.notifications (
      user_id, title, body, type, related_id, channel_audience, dedup_key
    ) values (
      v_anchor.importador_id,
      'Ajuste de cantidad confirmado por B2B',
      'B2B Conecta confirmó las cantidades ajustadas del pedido.',
      'envio',
      v_anchor.id::text,
      'admin_importador',
      'qty_adj_imp_ok:' || p_proposal_id::text
    );
  end if;
end;
$function$;

-- -----------------------------------------------------------------------------
-- C.2 Open exposure (include aprobado_admin) & credit notes (USD/REF/BS + no PII)
-- -----------------------------------------------------------------------------
create or replace function public.aliado_effective_open_exposure(p_aliado_id uuid)
returns numeric
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
begin
  if auth.uid () is null then
    return 0;
  end if;
  if auth.uid () is distinct from p_aliado_id
     and not exists (
       select 1
       from public.profiles p
       where p.id = auth.uid ()
         and p.role = 'administrador'
     ) then
    raise exception 'not authorized' using errcode = '42501';
  end if;

  return coalesce(
    (
      select sum(tr.precio_total_usd)::numeric
      from public.transaction_requests tr
      where tr.aliado_id = p_aliado_id
        and tr.status = any (
          array[
            'pendiente'::text,
            'aprobado_admin'::text,
            'en_preparacion'::text,
            'pedido_listo'::text,
            'en_transito'::text,
            'enviado'::text
          ]
        )
    ),
    0::numeric
  );
end;
$function$;

create or replace function public.mc_apply_checkout_importer_credits(
  p_group_id uuid,
  p_apply jsonb
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid();
  v_imp uuid;
  v_subtotal numeric(14, 4);
  v_available numeric(14, 4);
  v_apply numeric(14, 4);
  v_cut numeric(14, 4);
  v_ratio numeric;
  v_left numeric(14, 4);
  v_applied numeric(14, 4);
  v_i integer;
  v_n integer;
  v_line record;
  v_note record;
  v_anchor uuid;
  v_folio text;
begin
  if v_uid is null or p_group_id is null then
    return;
  end if;
  if p_apply is null or jsonb_typeof(p_apply) <> 'object' then
    return;
  end if;
  if not exists (
    select 1
    from public.transaction_requests tr
    where tr.checkout_group_id = p_group_id
      and tr.aliado_id = v_uid
      and tr.status not in ('rechazado', 'cancelado')
  ) then
    raise exception 'Pedido no encontrado.';
  end if;

  v_folio := public.mc_tr_notif_folio(p_group_id);

  for v_imp in
    select (e.key)::uuid
    from jsonb_each(p_apply) e
    where coalesce(e.value #>> '{}', '') in ('true', 't')
  loop
    select coalesce(sum(tr.precio_total_usd), 0)
      into v_subtotal
    from public.transaction_requests tr
    where tr.checkout_group_id = p_group_id
      and tr.importador_id = v_imp
      and tr.aliado_id = v_uid
      and tr.status not in ('rechazado', 'cancelado');

    select coalesce(sum(n.remaining), 0)
      into v_available
    from public.aliado_importer_credit_notes n
    where n.aliado_id = v_uid
      and n.importador_id = v_imp
      and n.status = 'vigente'
      and n.remaining > 0;

    v_apply := least(v_subtotal, v_available);
    if v_apply <= 0 then
      continue;
    end if;

    select count(*)
      into v_n
    from public.transaction_requests tr
    where tr.checkout_group_id = p_group_id
      and tr.importador_id = v_imp
      and tr.aliado_id = v_uid
      and tr.status not in ('rechazado', 'cancelado')
      and tr.precio_total_usd > 0;

    v_left := v_apply;
    v_applied := 0;
    v_i := 0;

    for v_line in
      select
        tr.id,
        tr.precio_total_usd,
        tr.precio_base_aliado_total,
        tr.total_ref,
        tr.total_bs,
        tr.tasa_bcv_aplicada
      from public.transaction_requests tr
      where tr.checkout_group_id = p_group_id
        and tr.importador_id = v_imp
        and tr.aliado_id = v_uid
        and tr.status not in ('rechazado', 'cancelado')
        and tr.precio_total_usd > 0
      order by tr.id
      for update
    loop
      v_i := v_i + 1;
      if v_i = v_n then
        v_cut := least(v_left, v_line.precio_total_usd);
      else
        v_cut := round((v_apply * v_line.precio_total_usd / v_subtotal)::numeric, 4);
        if v_cut > v_left then
          v_cut := v_left;
        end if;
        if v_cut > v_line.precio_total_usd then
          v_cut := v_line.precio_total_usd;
        end if;
      end if;
      if v_cut < 0 then
        v_cut := 0;
      end if;

      v_ratio := case
        when v_line.precio_total_usd > 0
          then greatest((v_line.precio_total_usd - v_cut) / v_line.precio_total_usd, 0)
        else 0
      end;

      update public.transaction_requests
        set
          precio_total_usd = precio_total_usd - v_cut,
          precio_base_aliado_total = greatest(
            coalesce(precio_base_aliado_total, precio_total_usd) - v_cut,
            0
          ),
          total_ref = case
            when v_line.total_ref is not null then round(v_line.total_ref * v_ratio, 2)
            else null
          end,
          total_bs = case
            when v_line.total_ref is not null and v_line.tasa_bcv_aplicada is not null
              then round(round(v_line.total_ref * v_ratio, 2) * v_line.tasa_bcv_aplicada, 2)
            when v_line.total_bs is not null
              then round(v_line.total_bs * v_ratio, 2)
            else null
          end,
          credito_aplicado_monto = coalesce(credito_aplicado_monto, 0) + v_cut,
          updated_at = now()
        where id = v_line.id;

      v_left := v_left - v_cut;
      v_applied := v_applied + v_cut;
    end loop;

    v_left := v_applied;
    for v_note in
      select n.id, n.remaining
      from public.aliado_importer_credit_notes n
      where n.aliado_id = v_uid
        and n.importador_id = v_imp
        and n.status = 'vigente'
        and n.remaining > 0
      order by n.created_at, n.id
      for update
    loop
      exit when v_left <= 0;
      v_cut := least(v_note.remaining, v_left);
      update public.aliado_importer_credit_notes
        set
          remaining = remaining - v_cut,
          status = case
            when remaining - v_cut <= 0 then 'aplicado'
            else 'vigente'
          end,
          applied_checkout_group_id = case
            when remaining - v_cut <= 0 then p_group_id
            else applied_checkout_group_id
          end,
          applied_at = case
            when remaining - v_cut <= 0 then now()
            else applied_at
          end
        where id = v_note.id;
      v_left := v_left - v_cut;
    end loop;

    if v_applied > 0 then
      select tr.id
        into v_anchor
      from public.transaction_requests tr
      where tr.checkout_group_id = p_group_id
        and tr.importador_id = v_imp
        and tr.aliado_id = v_uid
        and tr.status not in ('rechazado', 'cancelado')
      order by tr.created_at asc nulls last, tr.id asc
      limit 1;

      -- Mediated notification to importer: never expose retailer business_name.
      perform public.mc_insert_notification_dedup (
        v_imp,
        'B2B Conecta · Pedido #' || v_folio || ' con crédito',
        'Se aplicaron ' || trim(to_char(v_applied, 'FM999999990.00'))
          || ' REF de saldo a favor en el pedido #' || v_folio || '.',
        'pedido',
        coalesce(v_anchor, p_group_id)::text,
        'admin_importador',
        'credit_applied:' || p_group_id::text || ':' || v_imp::text
      );
    end if;
  end loop;
end;
$function$;

-- -----------------------------------------------------------------------------
-- D.1 Transitions, transport, pickup, maps URL, freight & legacy RPC locks
-- -----------------------------------------------------------------------------
alter table public.transaction_requests
  add column if not exists admin_ruta_maps_url text;

create or replace function public.tr_transaction_requests_pedido_listo_carrier_decision()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if tg_op = 'update'
     and new.status = 'pedido_listo'
     and old.status is distinct from 'pedido_listo' then
    -- Preserve pre-assigned or explicitly skipped carrier decision made by Admin.
    if coalesce(new.carrier_decision, '') not in ('selected', 'skipped')
       and new.importer_carrier_id is null then
      new.carrier_decision := 'not_applicable';
      new.carrier_decision_at := now();
    end if;
  end if;
  return new;
end;
$function$;

create or replace function public.admin_avanza_pedido_estado(
  p_request_id uuid,
  p_next_status text,
  p_transit_eta_days integer default 0,
  p_transit_eta_hours integer default 0
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tr public.transaction_requests%rowtype;
  v_next text;
  v_days integer;
  v_hours integer;
  v_imp uuid;
  v_group uuid;
  v_from text[];
  v_active_ids uuid[] := '{}';
  v_line record;
begin
  perform public._assert_administrador ();

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  v_next := nullif(btrim(coalesce(p_next_status, '')), '');
  if v_next is null then
    raise exception 'Estado destino inválido';
  end if;

  if v_next = 'en_preparacion' then
    v_from := array['pendiente', 'aprobado_admin'];
  elsif v_next = 'pedido_listo' then
    v_from := array['en_preparacion'];
  elsif v_next = 'en_transito' then
    v_from := array['pedido_listo', 'en_preparacion'];
    v_days := coalesce(p_transit_eta_days, 0);
    v_hours := coalesce(p_transit_eta_hours, 0);
    if v_days < 0 or v_days > 365 or v_hours < 0 or v_hours > 23 then
      raise exception 'ETA inválido: días 0–365, horas 0–23';
    end if;
  else
    raise exception 'Transición no permitida para administración: %', v_next;
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  v_imp := v_tr.importador_id;
  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  -- Deterministic lock on ALL active lines of this warehouse; require uniform
  -- origin stage so a warehouse can never advance partially.
  for v_line in
    select tr.id, tr.status
    from public.transaction_requests tr
    where tr.importador_id = v_imp
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
    order by tr.id
    for update
  loop
    if not (v_line.status = any (v_from)) then
      if v_next = 'en_preparacion' then
        raise exception 'Solo pedidos nuevos pueden pasar a preparación (todas las líneas activas del almacén deben estar pendientes o aprobadas).';
      elsif v_next = 'pedido_listo' then
        raise exception 'Solo pedidos en preparación pueden marcarse listos (todas las líneas activas del almacén deben estar en preparación).';
      else
        raise exception 'El pedido no está en un estado válido para tránsito en todas las líneas activas del almacén.';
      end if;
    end if;
    v_active_ids := array_append(v_active_ids, v_line.id);
  end loop;

  if coalesce(array_length(v_active_ids, 1), 0) = 0 then
    raise exception 'No hay líneas activas en este almacén para avanzar de estado.';
  end if;

  if v_next = 'en_transito' then
    -- Validate pickup authorization on EVERY active line of the warehouse.
    for v_line in
      select unnest(v_active_ids) as id
    loop
      perform public.mc_assert_pedido_retiro_autorizado(v_line.id);
    end loop;

    update public.transaction_requests tr
    set
      status = 'en_transito',
      transit_eta_days = v_days,
      transit_eta_hours = v_hours,
      transit_eta_set_at = case
        when v_days > 0 or v_hours > 0 then now()
        else transit_eta_set_at
      end,
      updated_at = now()
    where tr.id = any (v_active_ids);
  else
    update public.transaction_requests tr
    set
      status = v_next,
      updated_at = now()
    where tr.id = any (v_active_ids);
  end if;
end;
$function$;

create or replace function public.admin_set_pedido_ruta_maps_url(
  p_request_id uuid,
  p_url text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_url text := nullif(btrim(coalesce(p_url, '')), '');
  v_active_ids uuid[] := '{}';
  v_line record;
  v_updated integer := 0;
begin
  perform public._assert_administrador ();

  if v_url is not null and v_url !~* '^https?://.+' then
    raise exception 'Use una URL http(s) válida o deje el campo vacío.'
      using errcode = 'P0001';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.' using errcode = 'P0001';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  for v_line in
    select tr.id, tr.status
    from public.transaction_requests tr
    where tr.importador_id = v_tr.importador_id
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
    order by tr.id
    for update
  loop
    if v_line.status not in (
      'pendiente', 'aprobado_admin', 'en_preparacion', 'pedido_listo', 'en_transito', 'enviado'
    ) then
      raise exception 'El enlace de ruta solo se puede editar mientras el pedido está activo en fulfillment.'
        using errcode = 'P0001';
    end if;
    v_active_ids := array_append(v_active_ids, v_line.id);
  end loop;

  if coalesce(array_length(v_active_ids, 1), 0) = 0 then
    raise exception 'El enlace de ruta solo se puede editar mientras el pedido está activo en fulfillment.'
      using errcode = 'P0001';
  end if;

  update public.transaction_requests tr
  set
    admin_ruta_maps_url = v_url,
    updated_at = now()
  where tr.id = any (v_active_ids);

  get diagnostics v_updated = row_count;
  return jsonb_build_object('ok', true, 'updated', v_updated, 'url', v_url);
end;
$function$;

grant execute on function public.admin_set_pedido_ruta_maps_url(uuid, text)
  to authenticated;

create or replace function public.importer_confirm_pickup_location(
  p_request_id uuid,
  p_mode text,
  p_pickup_location_id uuid default null
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid;
  v_row public.transaction_requests%rowtype;
  v_group uuid;
  v_active_ids uuid[] := '{}';
  v_line record;
  v_mode text;
  v_label text;
  v_estado text;
  v_ciudad text;
  v_direccion text;
  v_lat numeric;
  v_lng numeric;
  v_maps text;
  v_carrier_id uuid;
  v_loc record;
  v_prof record;
  v_carrier record;
begin
  v_uid := public.motoconecta_assert_importador_role ();
  v_mode := coalesce(nullif(trim(p_mode), ''), 'warehouse');

  if v_mode not in ('warehouse', 'carrier_base', 'alternate') then
    raise exception 'Modo de punto de recolección no válido.';
  end if;

  select * into v_row
  from public.transaction_requests tr
  where tr.id = p_request_id
    and tr.importador_id = v_uid;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_group := coalesce(v_row.checkout_group_id, v_row.original_checkout_group_id);

  for v_line in
    select tr.id, tr.status, tr.carrier_decision, tr.importer_carrier_id
    from public.transaction_requests tr
    where tr.importador_id = v_uid
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
    order by tr.id
    for update
  loop
    if v_line.status is distinct from 'pedido_listo' then
      raise exception 'Solo puede confirmar recolección en pedidos listos para despacho.';
    end if;
    if v_line.carrier_decision = 'pending' then
      raise exception 'Espere a que se defina el transporte del pedido.';
    end if;
    if v_line.carrier_decision = 'not_applicable'
       and public.motoconecta_importador_has_active_carriers(v_uid) then
      raise exception 'Espere a que se defina el transporte del pedido.';
    end if;
    if v_mode = 'carrier_base' then
      if v_line.carrier_decision is distinct from 'selected' then
        raise exception 'La base del transportista solo aplica si hay transportista asignado.';
      end if;
      if v_line.importer_carrier_id is null then
        raise exception 'No hay transportista asignado a este pedido.';
      end if;
    end if;
    v_active_ids := array_append(v_active_ids, v_line.id);
    if v_carrier_id is null and v_line.importer_carrier_id is not null then
      v_carrier_id := v_line.importer_carrier_id;
    end if;
  end loop;

  if coalesce(array_length(v_active_ids, 1), 0) = 0 then
    raise exception 'No hay líneas activas en este almacén para confirmar recolección.';
  end if;

  if v_mode = 'alternate' then
    if p_pickup_location_id is null then
      raise exception 'Seleccione una ubicación alterna.';
    end if;
    select l.*
      into v_loc
    from public.importer_pickup_locations l
    where l.id = p_pickup_location_id
      and l.importador_id = v_uid
      and l.is_active = true;
    if not found then
      raise exception 'Ubicación alterna no válida.';
    end if;
    v_label := v_loc.label;
    v_estado := v_loc.estado;
    v_ciudad := v_loc.ciudad;
    v_direccion := v_loc.direccion;
    v_lat := v_loc.latitude;
    v_lng := v_loc.longitude;
    v_maps := v_loc.maps_url;
    v_carrier_id := null;
  elsif v_mode = 'carrier_base' then
    select c.*
      into v_carrier
    from public.importer_carriers c
    where c.id = coalesce(v_row.importer_carrier_id, v_carrier_id);

    v_label := coalesce(v_carrier.company_name, 'Base del transportista');
    v_estado := v_carrier.base_estado;
    v_ciudad := v_carrier.base_ciudad;
    v_direccion := coalesce(
      nullif(trim(concat_ws(', ', v_carrier.base_ciudad, v_carrier.base_estado)), ''),
      v_carrier.company_name
    );
    v_lat := v_carrier.base_latitude;
    v_lng := v_carrier.base_longitude;
    v_maps := v_carrier.base_maps_url;
    v_carrier_id := v_carrier.id;
  else
    select
      p.business_name,
      p.estado,
      p.ciudad,
      p.direccion,
      p.latitude,
      p.longitude,
      p.fiscal_maps_url
    into v_prof
    from public.profiles p
    where p.id = v_uid;

    v_label := coalesce(nullif(trim(v_prof.business_name), ''), 'Mi almacén');
    v_estado := v_prof.estado;
    v_ciudad := v_prof.ciudad;
    v_direccion := v_prof.direccion;
    v_lat := v_prof.latitude;
    v_lng := v_prof.longitude;
    v_maps := v_prof.fiscal_maps_url;
    v_carrier_id := null;

    if coalesce(btrim(v_direccion), '') = '' then
      raise exception 'Complete la dirección de su almacén en el perfil antes de usar «Mi almacén».';
    end if;
  end if;

  update public.transaction_requests tr
  set
    pickup_location_mode = v_mode,
    pickup_confirmed_at = now(),
    pickup_label = v_label,
    pickup_estado = v_estado,
    pickup_ciudad = v_ciudad,
    pickup_direccion = v_direccion,
    pickup_latitude = v_lat,
    pickup_longitude = v_lng,
    pickup_maps_url = v_maps,
    pickup_location_id = case when v_mode = 'alternate' then p_pickup_location_id else null end,
    pickup_carrier_id = v_carrier_id,
    updated_at = now()
  where tr.id = any (v_active_ids)
    and tr.importador_id = v_uid;
end;
$function$;

create or replace function public.importer_submit_flete_factura_grupo(
  p_request_id uuid,
  p_storage_path text,
  p_file_name text
)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_path text := nullif(btrim(coalesce(p_storage_path, '')), '');
  v_file_name text := nullif(btrim(coalesce(p_file_name, '')), '');
  v_active_ids uuid[] := '{}';
  v_old_paths text[] := '{}';
  v_line record;
  v_updated integer := 0;
begin
  if v_uid is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  if v_path is null then
    raise exception 'Ruta de la factura del flete requerida.' using errcode = 'P0001';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.' using errcode = 'P0001';
  end if;

  if v_tr.importador_id is distinct from v_uid then
    raise exception 'No autorizado a adjuntar factura de flete en este pedido.'
      using errcode = '42501';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  for v_line in
    select
      tr.id,
      tr.status,
      tr.carrier_flete_pago_modo_snapshot,
      tr.flete_factura_storage_path
    from public.transaction_requests tr
    where tr.importador_id = v_uid
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
    order by tr.id
    for update
  loop
    if v_line.status not in ('pendiente', 'aprobado_admin', 'en_preparacion', 'pedido_listo') then
      raise exception 'Solo puede adjuntar la factura de flete antes de marcar en tránsito.'
        using errcode = 'P0001';
    end if;
    if coalesce(v_line.carrier_flete_pago_modo_snapshot, '') <> 'pago_separado' then
      raise exception 'La factura de flete solo aplica cuando el pago del transporte es separado.'
        using errcode = 'P0001';
    end if;
    v_active_ids := array_append(v_active_ids, v_line.id);
    if nullif(btrim(coalesce(v_line.flete_factura_storage_path, '')), '') is not null
       and btrim(v_line.flete_factura_storage_path) <> v_path
       and not (btrim(v_line.flete_factura_storage_path) = any (v_old_paths)) then
      v_old_paths := array_append(v_old_paths, btrim(v_line.flete_factura_storage_path));
    end if;
  end loop;

  if coalesce(array_length(v_active_ids, 1), 0) = 0 then
    raise exception 'No hay líneas activas en este almacén.' using errcode = 'P0001';
  end if;

  update public.transaction_requests tr
  set
    flete_factura_storage_path = v_path,
    flete_factura_file_name = coalesce(v_file_name, v_path),
    flete_factura_submitted_at = now(),
    updated_at = now()
  where tr.id = any (v_active_ids);

  get diagnostics v_updated = row_count;
  return jsonb_build_object(
    'ok', true,
    'updated', v_updated,
    'old_paths', to_jsonb(v_old_paths)
  );
end;
$function$;

grant execute on function public.importer_submit_flete_factura_grupo(uuid, text, text)
  to authenticated;

create or replace function public.aliado_registra_comprobante_flete_pago(
  p_request_id uuid,
  p_metodo text,
  p_storage_path text,
  p_file_name text
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_active_ids uuid[] := '{}';
  v_line record;
  v_carrier uuid;
  v_metodo text;
  v_allowed_global text[] := public.motoconecta_all_pago_metodos ();
  v_accepted text[];
begin
  if auth.uid () is null then
    raise exception 'No autenticado';
  end if;

  v_metodo := lower(trim(coalesce(p_metodo, '')));
  if v_metodo = '' or not (v_metodo = any (v_allowed_global)) then
    raise exception 'Método de pago no permitido';
  end if;

  if p_storage_path is null or length(trim(p_storage_path)) = 0 then
    raise exception 'Ruta del comprobante requerida';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;
  if v_tr.aliado_id is distinct from auth.uid () then
    raise exception 'No autorizado';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  for v_line in
    select
      tr.id,
      tr.status,
      tr.carrier_flete_pago_modo_snapshot,
      tr.flete_factura_storage_path,
      tr.importer_carrier_id,
      tr.flete_pago_estado_revision
    from public.transaction_requests tr
    where tr.importador_id = v_tr.importador_id
      and tr.aliado_id = auth.uid ()
      and tr.status not in ('rechazado', 'cancelado')
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
        )
      )
    order by tr.id
    for update
  loop
    if coalesce(v_line.carrier_flete_pago_modo_snapshot, '') <> 'pago_separado' then
      raise exception 'El comprobante de flete solo aplica cuando el transporte se paga por separado';
    end if;
    if v_line.importer_carrier_id is null then
      raise exception 'Debe seleccionar un transportista antes de registrar el pago del flete';
    end if;
    if v_line.flete_factura_storage_path is null
       or length(trim(v_line.flete_factura_storage_path)) = 0 then
      raise exception 'El importador aún no adjunta la factura del flete';
    end if;
    if coalesce(trim(v_line.flete_pago_estado_revision), '') = 'aprobado' then
      raise exception 'El pago del flete ya fue confirmado; no puede modificar el comprobante';
    end if;
    v_carrier := coalesce(v_carrier, v_line.importer_carrier_id);
    v_active_ids := array_append(v_active_ids, v_line.id);
  end loop;

  if coalesce(array_length(v_active_ids, 1), 0) = 0 then
    raise exception 'El pedido está cancelado o rechazado';
  end if;

  select coalesce(ic.accepted_pago_metodos, public.motoconecta_all_pago_metodos ())
    into v_accepted
  from public.importer_carriers ic
  where ic.id = v_carrier;

  if not (v_metodo = any (v_accepted)) then
    raise exception
      'Este transportista no acepta el método de pago seleccionado. Elija otro o acuerde con el transportista.';
  end if;

  update public.transaction_requests tr
  set
    flete_pago_metodo = v_metodo,
    flete_comprobante_pago_storage_path = trim(p_storage_path),
    flete_comprobante_pago_file_name = nullif(trim(coalesce(p_file_name, '')), ''),
    flete_comprobante_submitted_at = now(),
    flete_pago_estado_revision = 'en_revision',
    flete_comprobante_rechazo_nota = null,
    flete_pago_aprobado_at = null,
    updated_at = now()
  where tr.id = any (v_active_ids)
    and tr.aliado_id = auth.uid ();
end;
$function$;

create or replace function public.importador_set_flete_pago_revision_estado(
  p_request_id uuid,
  p_nuevo_estado text,
  p_rechazo_nota text default null
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tr public.transaction_requests%rowtype;
  v_group uuid;
  v_path text;
  v_updated integer := 0;
begin
  if auth.uid () is null then
    raise exception 'No autenticado';
  end if;
  if trim(p_nuevo_estado) not in ('aprobado', 'rechazado') then
    raise exception 'Estado no válido';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;
  if v_tr.importador_id is distinct from auth.uid () then
    raise exception 'No autorizado';
  end if;

  v_group := coalesce(v_tr.checkout_group_id, v_tr.original_checkout_group_id);

  perform tr.id
  from public.transaction_requests tr
  where tr.importador_id = auth.uid ()
    and tr.status not in ('rechazado', 'cancelado')
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
      )
    )
  order by tr.id
  for update;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if coalesce(trim(v_tr.flete_pago_estado_revision), '') <> 'en_revision' then
    raise exception 'El comprobante del flete no está en revisión';
  end if;

  v_path := nullif(btrim(coalesce(v_tr.flete_comprobante_pago_storage_path, '')), '');

  if trim(p_nuevo_estado) = 'aprobado' then
    if v_path is null then
      raise exception 'No hay comprobante de flete para aprobar';
    end if;
    update public.transaction_requests tr
    set
      flete_pago_estado_revision = 'aprobado',
      flete_comprobante_rechazo_nota = null,
      flete_pago_aprobado_at = now(),
      updated_at = now()
    where tr.importador_id = auth.uid ()
      and tr.status not in ('rechazado', 'cancelado')
      and coalesce(trim(tr.flete_pago_estado_revision), '') = 'en_revision'
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
          and nullif(btrim(coalesce(tr.flete_comprobante_pago_storage_path, '')), '') = v_path
        )
      );
  else
    update public.transaction_requests tr
    set
      flete_pago_estado_revision = 'rechazado',
      flete_comprobante_rechazo_nota = nullif(trim(p_rechazo_nota), ''),
      flete_pago_aprobado_at = null,
      updated_at = now()
    where tr.importador_id = auth.uid ()
      and tr.status not in ('rechazado', 'cancelado')
      and coalesce(trim(tr.flete_pago_estado_revision), '') = 'en_revision'
      and (
        tr.id = p_request_id
        or (
          v_group is not null
          and coalesce(tr.checkout_group_id, tr.original_checkout_group_id) = v_group
          and (
            v_path is null
            or nullif(btrim(coalesce(tr.flete_comprobante_pago_storage_path, '')), '') = v_path
          )
        )
      );
  end if;

  get diagnostics v_updated = row_count;
  if v_updated < 1 then
    raise exception 'El comprobante del flete no está en revisión';
  end if;
end;
$function$;

-- Drop legacy 3-arg carrier overload: the 4-arg overload (with DEFAULT NULL on
-- args 3 & 4) uniquely handles 2/3/4-arg calls and blocks retailer selection.
drop function if exists public.aliado_select_carrier_for_pedido(uuid, uuid, uuid);

-- Restrict legacy importer payment review RPC to historical pre-mediation orders only.
create or replace function public.importador_set_pago_revision_estado(
  p_request_id uuid,
  p_nuevo_estado text,
  p_rechazo_nota text default null
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_tr public.transaction_requests%rowtype;
begin
  if auth.uid () is null then
    raise exception 'No autenticado';
  end if;
  if trim(p_nuevo_estado) not in ('aprobado', 'rechazado') then
    raise exception 'Estado no válido';
  end if;

  select * into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;
  if v_tr.importador_id is distinct from auth.uid () then
    raise exception 'No autorizado';
  end if;

  if not public._tr_is_historical_pre_mediation(v_tr) then
    raise exception
      'B2B Conecta revisa y aprueba los pagos de la tienda en pedidos intermediados.'
      using errcode = '42501';
  end if;

  if coalesce(trim(v_tr.pago_estado_revision), '') not in ('en_revision', 'pendiente') then
    raise exception 'El pago no está en revisión';
  end if;

  if trim(p_nuevo_estado) = 'aprobado' then
    if trim(coalesce(v_tr.pago_metodo, '')) <> 'efectivo'
       and nullif(trim(coalesce(v_tr.comprobante_pago_storage_path, '')), '') is null then
      raise exception 'No hay comprobante para aprobar';
    end if;
    update public.transaction_requests
    set
      pago_estado_revision = 'aprobado',
      pago_comprobante_rechazo_nota = null,
      pago_aprobado_at = now(),
      confirmado_por = auth.uid(),
      updated_at = now()
    where id = p_request_id;
  else
    update public.transaction_requests
    set
      pago_estado_revision = 'rechazado',
      pago_comprobante_rechazo_nota = nullif(trim(p_rechazo_nota), ''),
      pago_aprobado_at = null,
      updated_at = now()
    where id = p_request_id;
  end if;
end;
$function$;

-- Close legacy direct qty-adjustment proposal RPCs (bypass Admin mediation).
create or replace function public.importer_propone_ajuste_cantidad(
  p_request_id uuid,
  p_offered_qty integer,
  p_note text
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  raise exception
    'Los ajustes de cantidad deben enviarse a revisión de B2B Conecta mediante el flujo de ajuste de catálogo.'
    using errcode = 'P0001';
end;
$function$;

create or replace function public.importer_propose_order_quantities(
  p_request_id uuid,
  p_quantities jsonb,
  p_note text
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  raise exception
    'Los ajustes de cantidad deben enviarse a revisión de B2B Conecta mediante el flujo de ajuste de catálogo.'
    using errcode = 'P0001';
end;
$function$;

-- Harden legacy qty-adjustment response RPCs: reject mediated catalog proposals,
-- preserve `precio_unitario_proveedor`, and never write to `'shared'` audience.
create or replace function public.aliado_respond_order_quantities(
  p_proposal_id uuid,
  p_accept boolean
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_user uuid := auth.uid();
  v_line public.transaction_requests%rowtype;
  v_anchor public.transaction_requests%rowtype;
  v_ratio numeric;
begin
  if p_accept is null or not exists (
    select 1 from public.profiles where id = v_user and role = 'aliado'
  ) then
    raise exception 'Respuesta inválida.';
  end if;

  if exists (
    select 1 from public.order_proposal_catalog c
    where c.proposal_id = p_proposal_id
  ) then
    raise exception 'Use la respuesta de propuesta de catálogo mediada por B2B Conecta.'
      using errcode = 'P0001';
  end if;

  for v_line in
    select * from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id and aliado_id = v_user
    order by id for update
  loop
    if v_line.proposal_catalog_summary is not null then
      raise exception 'Use la respuesta de propuesta de catálogo mediada por B2B Conecta.'
        using errcode = 'P0001';
    end if;
    if v_anchor.id is null or v_anchor.qty_adjustment_offered = 0 then
      v_anchor := v_line;
    end if;
    if v_line.status <> 'pendiente'
       or v_line.qty_adjustment_status is distinct from 'pendiente_aliado'
       or v_line.qty_adjustment_solicitada_snapshot is distinct from v_line.cantidad
       or v_line.qty_adjustment_offered is null then
      raise exception 'El pedido cambió. Actualice la ficha.';
    end if;
    if not p_accept or v_line.qty_adjustment_offered = v_line.cantidad then
      update public.transaction_requests set
        qty_adjustment_proposal_id = null, qty_adjustment_status = null,
        qty_adjustment_offered = null, qty_adjustment_note = null,
        qty_adjustment_solicitada_snapshot = null, updated_at = now()
      where id = v_line.id;
    elsif v_line.qty_adjustment_offered = 0 then
      update public.transaction_requests set
        qty_adjustment_proposal_id = null, qty_adjustment_status = 'aceptado',
        status = 'rechazado', at_rechazado = now(),
        importador_cancelacion_motivo = 'Producto sin disponibilidad en la propuesta aceptada.',
        original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id),
        checkout_group_id = null, updated_at = now()
      where id = v_line.id;
    else
      v_ratio := v_line.qty_adjustment_offered::numeric / v_line.cantidad;
      update public.transaction_requests set
        qty_adjustment_proposal_id = null, qty_adjustment_status = 'aceptado',
        cantidad = v_line.qty_adjustment_offered,
        precio_total_usd = round(v_line.precio_total_usd * v_ratio, 4),
        precio_base_aliado_total = round(coalesce(v_line.precio_base_aliado_total,
          v_line.precio_total_usd) * v_ratio, 4),
        precio_unitario_proveedor = v_line.precio_unitario_proveedor,
        precio_unitario_aliado = coalesce(
          v_line.precio_unitario_aliado,
          round(coalesce(v_line.precio_base_aliado_total, v_line.precio_total_usd) / v_line.cantidad, 6)
        ),
        total_ref = case when v_line.total_ref is not null then round(v_line.total_ref * v_ratio, 2) else null end,
        total_bs = case when v_line.total_bs is not null then round(v_line.total_bs * v_ratio, 2) else null end,
        updated_at = now()
      where id = v_line.id;
    end if;
  end loop;
  if v_anchor.id is null then
    raise exception 'La propuesta ya no está pendiente.';
  end if;
  perform public.mc_insert_notification_dedup(
    v_anchor.importador_id,
    case when p_accept then 'Propuesta aceptada' else 'Propuesta rechazada' end,
    case when p_accept then 'B2B Conecta confirmó las cantidades ajustadas.'
      else 'El ajuste fue rechazado. El pedido conserva las cantidades originales.' end,
    'envio',
    v_anchor.id::text,
    'admin_importador',
    'legacy_qty_resp:' || p_proposal_id::text
  );
end;
$function$;

create or replace function public.aliado_responde_ajuste_cantidad(
  p_request_id uuid,
  p_aceptar boolean
)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid ();
  v_tr public.transaction_requests%rowtype;
  v_product text;
  v_ratio numeric;
  v_new_total numeric;
  v_new_base numeric;
begin
  if v_uid is null then
    raise exception 'No hay sesión activa';
  end if;

  select tr.*
    into v_tr
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  if v_tr.aliado_id is distinct from v_uid then
    raise exception 'Este pedido no es suyo';
  end if;

  if v_tr.qty_adjustment_proposal_id is not null or v_tr.proposal_catalog_summary is not null then
    raise exception 'Use la respuesta de propuesta de catálogo mediada por B2B Conecta.'
      using errcode = 'P0001';
  end if;

  if v_tr.qty_adjustment_status is distinct from 'pendiente_aliado' then
    raise exception 'No hay propuesta de cantidad pendiente';
  end if;

  if v_tr.qty_adjustment_offered is null
     or v_tr.qty_adjustment_offered < 1
     or v_tr.cantidad is null
     or v_tr.cantidad < 1 then
    raise exception 'Datos de propuesta inconsistentes';
  end if;

  select coalesce(pr.name, 'Pedido')
    into v_product
  from public.products pr
  where pr.id = v_tr.product_id;

  if not p_aceptar then
    update public.transaction_requests
    set
      status = 'rechazado',
      at_rechazado = now(),
      cancelado_por_aliado = true,
      aliado_cancelacion_motivo =
        'Rechazo de la propuesta de ajuste de cantidad del proveedor (pedido cerrado).',
      importador_cancelacion_motivo = null,
      qty_adjustment_status = null,
      qty_adjustment_offered = null,
      qty_adjustment_note = null,
      qty_adjustment_solicitada_snapshot = null,
      original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id),
      checkout_group_id = null,
      updated_at = now()
    where id = p_request_id;

    insert into public.transaction_request_messages (
      transaction_request_id, author_id, author_role, body, audience
    )
    values (
      p_request_id, v_uid, 'aliado',
      format('Pedido cerrado: rechazó la oferta de %s uds (había solicitado %s uds).',
        v_tr.qty_adjustment_offered, v_tr.cantidad),
      'admin_aliado'
    );
    return;
  end if;

  v_ratio := (v_tr.qty_adjustment_offered::numeric / v_tr.cantidad::numeric);
  v_new_total := round(v_tr.precio_total_usd * v_ratio, 4);
  v_new_base := round(coalesce(v_tr.precio_base_aliado_total, v_tr.precio_total_usd) * v_ratio, 4);

  update public.transaction_requests
  set
    cantidad = v_tr.qty_adjustment_offered,
    precio_total_usd = v_new_total,
    precio_base_aliado_total = v_new_base,
    precio_unitario_proveedor = v_tr.precio_unitario_proveedor,
    precio_unitario_aliado = coalesce(
      v_tr.precio_unitario_aliado,
      round(v_new_base / nullif(v_tr.qty_adjustment_offered, 0)::numeric, 6)
    ),
    total_ref = case when v_tr.total_ref is not null then round(v_tr.total_ref * v_ratio, 2) else null end,
    total_bs = case when v_tr.total_bs is not null then round(v_tr.total_bs * v_ratio, 2) else null end,
    qty_adjustment_status = 'aceptado',
    updated_at = now()
  where id = p_request_id;

  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, body, audience
  )
  values (
    p_request_id, v_uid, 'aliado',
    format('Aceptó la nueva cantidad: %s uds (total referencia %s REF).',
      v_tr.qty_adjustment_offered, round(v_new_total::numeric, 2)::text),
    'admin_aliado'
  );
end;
$function$;

-- -----------------------------------------------------------------------------
-- E.1 Badges, Admin pending-action notifications, reminders & checkout insert
-- -----------------------------------------------------------------------------
-- Admin badge decision preserved: 1 per checkout_group_id regardless of warehouses.
create or replace function public.count_order_badge(p_scope text)
returns integer
language sql
stable
set search_path to 'public'
as $function$
  select count(distinct case when checkout_group_id is null
    then 'i:' || id::text else 'g:' || checkout_group_id::text end)::integer
  from public.transaction_requests
  where case p_scope
    when 'importador' then importador_id = auth.uid()
      and status not in ('rechazado', 'cancelado')
      and (
        status = 'pendiente'
        or reserva_propuesta_estado = 'pendiente'
        or (
          proveedor_pago_confirmado_at is not null
          and coalesce(proveedor_pago_revision_estado, 'pendiente') = 'pendiente'
        )
        or (
          status in ('en_preparacion', 'pedido_listo')
          and nullif(btrim(coalesce(proveedor_factura_storage_path, '')), '') is null
        )
      )
    when 'aliado' then aliado_id = auth.uid()
      and status not in ('rechazado', 'cancelado')
      and (
        (status = 'pendiente' and qty_adjustment_status = 'pendiente_aliado')
        or status in ('en_transito', 'enviado')
        or (customer_delivery_mode = 'PICKUP' and status = 'pedido_listo')
        or (
          factura_b2b_liberada_at is not null
          and nullif(btrim(coalesce(factura_b2b_storage_path, '')), '') is not null
          and coalesce(pago_estado_revision, '') not in ('aprobado', 'en_revision')
        )
      )
    when 'admin_active' then status in (
      'pendiente', 'aprobado_admin', 'en_preparacion', 'pedido_listo', 'en_transito', 'enviado'
    )
    when 'admin_pending' then status = 'pendiente'
    else false end;
$function$;

create or replace function public.admin_pending_action_notification_ids(
  p_notification_ids uuid[]
)
returns uuid[]
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_uid uuid := auth.uid ();
  v_is_admin boolean;
  v_result uuid[];
begin
  if v_uid is null or p_notification_ids is null or cardinality(p_notification_ids) = 0 then
    return '{}'::uuid[];
  end if;

  select exists (
    select 1
    from public.profiles p
    where p.id = v_uid
      and p.role = 'administrador'
      and p.deactivated_at is null
  ) into v_is_admin;

  if not coalesce(v_is_admin, false) then
    return '{}'::uuid[];
  end if;

  with candidates as (
    select
      n.id,
      lower(btrim(coalesce(n.type, ''))) as ntype,
      case
        when nullif(btrim(n.related_id), '') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
          then btrim(n.related_id)::uuid
        else null
      end as rel_uuid
    from public.notifications n
    where n.user_id = v_uid
      and n.id = any (p_notification_ids)
  ),
  -- Resolve each order-related notification to the active sibling lines of its
  -- warehouse (checkout_group_id x importador_id), resilient to retired anchors.
  warehouse_lines as (
    select
      c.id as notif_id,
      tr.*
    from candidates c
    join public.transaction_requests seed
      on seed.id = c.rel_uuid
    join public.transaction_requests tr
      on tr.importador_id = seed.importador_id
     and tr.status not in ('rechazado', 'cancelado')
     and (
       tr.id = seed.id
       or (
         coalesce(seed.checkout_group_id, seed.original_checkout_group_id) is not null
         and coalesce(tr.checkout_group_id, tr.original_checkout_group_id)
               = coalesce(seed.checkout_group_id, seed.original_checkout_group_id)
       )
     )
    where c.rel_uuid is not null
  )
  select coalesce(array_agg(c.id), '{}'::uuid[])
    into v_result
  from candidates c
  where c.rel_uuid is not null
    and (
      -- 1) KYC / accounts pending review
      (
        c.ntype in ('kyc', 'kyc_pendiente', 'cuenta_revision', 'entrepreneur', 'actividad')
        and exists (
          select 1
          from public.profiles pr
          where pr.id = c.rel_uuid
            and pr.account_access_status = 'pending_review'
            and pr.deactivated_at is null
        )
      )
      -- 2) Open support tickets
      or (
        c.ntype = 'soporte'
        and exists (
          select 1
          from public.support_tickets st
          where st.id = c.rel_uuid
            and st.closed_at is null
            and lower(btrim(coalesce(st.status, ''))) not in ('resuelto', 'cerrado', 'closed')
        )
      )
      -- 3) Unresolved order incidents (by anchor or active sibling of the same warehouse)
      or (
        c.ntype = 'incidencia_pedido'
        and (
          exists (
            select 1
            from public.order_admin_incidents inc
            where inc.transaction_request_id = c.rel_uuid
              and inc.resolved_at is null
              and lower(btrim(coalesce(inc.status, ''))) not in ('resuelta', 'cerrada', 'resolved')
          )
          or exists (
            select 1
            from warehouse_lines wl
            join public.order_admin_incidents inc
              on inc.transaction_request_id = wl.id
            where wl.notif_id = c.id
              and inc.resolved_at is null
              and lower(btrim(coalesce(inc.status, ''))) not in ('resuelta', 'cerrada', 'resolved')
          )
        )
      )
      -- 4) Supplier invoice received awaiting B2B review/liberation
      or (
        c.ntype = 'factura_proveedor_recibida'
        and exists (
          select 1
          from warehouse_lines wl
          where wl.notif_id = c.id
            and wl.status <> 'entregado'
            and nullif(btrim(coalesce(wl.proveedor_factura_storage_path, '')), '') is not null
            and wl.proveedor_factura_revisada_at is null
            and wl.factura_b2b_liberada_at is null
        )
      )
      -- 5) Retailer payment or freight proof submitted and awaiting Admin review
      or (
        c.ntype = 'pago'
        and exists (
          select 1
          from warehouse_lines wl
          where wl.notif_id = c.id
            and (
              lower(btrim(coalesce(wl.pago_estado_revision, ''))) = 'en_revision'
              or lower(btrim(coalesce(wl.flete_pago_estado_revision, ''))) = 'en_revision'
            )
        )
      )
      -- 6) Supplier reported difference on B2B payment proof (still rejected)
      or (
        c.ntype = 'pago_proveedor_diferencia'
        and exists (
          select 1
          from warehouse_lines wl
          where wl.notif_id = c.id
            and lower(btrim(coalesce(wl.proveedor_pago_revision_estado, ''))) = 'rechazado'
        )
      )
      -- 7) Reservation rejected by supplier on an active warehouse
      or (
        c.ntype = 'reserva_respuesta'
        and exists (
          select 1
          from warehouse_lines wl
          where wl.notif_id = c.id
            and wl.status <> 'entregado'
            and lower(btrim(coalesce(wl.reserva_propuesta_estado, ''))) = 'rechazada'
        )
      )
      -- 8) Orders in initial pending stage
      or (
        c.ntype in ('supervision', 'validacion')
        and exists (
          select 1
          from warehouse_lines wl
          where wl.notif_id = c.id
            and wl.status = 'pendiente'
        )
      )
    );

  return coalesce(v_result, '{}'::uuid[]);
end;
$function$;

create or replace function public.run_aliado_pago_pendiente_reminders()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  rec record;
  v_count int := 0;
  v_anchor uuid;
  v_cerrado timestamptz;
  v_last timestamptz;
  v_pendientes int;
  v_body text;
begin
  perform set_config ('row_security', 'off', true);

  for rec in
    select distinct on (tr.aliado_id, tr.importador_id, public.mc_tr_notif_anchor_id (tr))
      tr.id,
      tr.aliado_id,
      tr.importador_id,
      public.mc_tr_group_anchor_line_id (tr) as anchor_id,
      coalesce(tr.at_entregado, tr.updated_at, now()) as cerrado_at
    from public.transaction_requests tr
    where public.tr_is_moroso_pago_pendiente (tr)
    order by tr.aliado_id, tr.importador_id, public.mc_tr_notif_anchor_id (tr), tr.id
  loop
    v_anchor := rec.anchor_id;
    v_cerrado := rec.cerrado_at;

    if v_cerrado > now() - interval '12 hours' then
      continue;
    end if;

    select r.last_sent_at
      into v_last
    from public.aliado_pago_pendiente_reminder_sent r
    where r.aliado_id = rec.aliado_id
      and r.anchor_id = v_anchor;

    if v_last is not null and v_last > now() - interval '12 hours' then
      continue;
    end if;

    -- Count distinct delinquent warehouse blocks, never individual product rows.
    select count(distinct (tr2.importador_id::text || ':' || public.mc_tr_notif_anchor_id(tr2)::text))::int
      into v_pendientes
    from public.transaction_requests tr2
    where tr2.aliado_id = rec.aliado_id
      and public.tr_is_moroso_pago_pendiente (tr2);

    v_body := format(
      'Tiene %s pedido(s) entregado(s) con pago pendiente ante B2B Conecta. '
      'Registre su comprobante en la app para evitar restricciones en su cuenta.',
      v_pendientes
    );

    perform public.mc_insert_notification (
      rec.aliado_id,
      'Recordatorio · pago pendiente',
      v_body,
      'morosidad',
      v_anchor::text
    );

    insert into public.aliado_pago_pendiente_reminder_sent (aliado_id, anchor_id, last_sent_at)
    values (rec.aliado_id, v_anchor, now())
    on conflict (aliado_id, anchor_id)
    do update set last_sent_at = excluded.last_sent_at;

    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$function$;

create or replace function public.mc_notify_tr_insert()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_aliado_name text;
  v_imp_name text;
  v_warehouse text;
  v_product text;
  v_group_anchor text;
  v_checkout_anchor text;
  v_qty integer;
  v_total numeric;
  v_line_count integer;
  v_checkout_warehouses integer;
  v_checkout_qty integer;
  v_checkout_total numeric;
  v_folio text;
begin
  perform set_config ('row_security', 'off', true);

  -- Skip notifications for substitute lines inserted during an approved qty adjustment.
  if coalesce(current_setting('b2b.applying_approved_qty_adjustment', true), '') = 'true' then
    return new;
  end if;

  -- Fire exactly once per warehouse block (checkout_group_id x importador_id).
  if new.id is distinct from public.mc_tr_group_anchor_line_id(new) then
    return new;
  end if;

  select nullif(btrim(p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  select nullif(btrim(p.business_name), '')
    into v_imp_name
  from public.profiles p
  where p.id = new.importador_id;

  v_warehouse := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');
  v_product := public.mc_tr_product_label(new);
  v_group_anchor := new.id::text;
  v_checkout_anchor := coalesce(new.checkout_group_id, new.id)::text;
  v_folio := public.mc_tr_notif_folio(coalesce(new.checkout_group_id, new.id));

  -- Aggregate full warehouse totals across all lines inserted in this checkout.
  select
    coalesce(sum(tr.cantidad), 0)::integer,
    round(coalesce(sum(tr.precio_total_usd), 0)::numeric, 2),
    count(*)::integer
  into v_qty, v_total, v_line_count
  from public.transaction_requests tr
  where tr.importador_id = new.importador_id
    and tr.status not in ('rechazado', 'cancelado')
    and (
      tr.id = new.id
      or (
        new.checkout_group_id is not null
        and tr.checkout_group_id = new.checkout_group_id
      )
    );

  -- 1) Admin: full warehouse summary anchored to this warehouse.
  perform public.mc_notify_all_admins_dedup (
    'Nuevo pedido intermediado',
    format (
      'La tienda %s solicitó %s hacia %s (pedido #%s — %s uds · %s REF). '
      'Gestione reserva, chat privado y avance en Pedidos.',
      coalesce(v_aliado_name, 'minorista'),
      case
        when v_line_count > 1 then format('«%s» +%s producto(s)', v_product, v_line_count - 1)
        else format('«%s»', v_product)
      end,
      coalesce(v_imp_name, 'proveedor'),
      v_folio,
      v_qty,
      v_total
    ),
    'supervision',
    v_group_anchor,
    null,
    'tr_insert:admin:' || v_group_anchor
  );

  -- 2) Importer: full warehouse totals, zero retailer PII.
  perform public.mc_insert_notification_dedup (
    new.importador_id,
    'B2B Conecta solicita confirmar el pedido',
    format (
      'B2B Conecta solicita confirmar el pedido #%s — %s partida(s), %s uds · %s REF. '
      'Conserve disponibilidad; Administración coordinará reserva, factura y retiro.',
      v_folio,
      v_line_count,
      v_qty,
      v_total
    ),
    'pedido',
    v_group_anchor,
    null,
    'tr_insert:imp:' || v_group_anchor
  );

  -- 3) Retailer: single deduplicated checkout summary reflecting all warehouses.
  select
    count(distinct tr.importador_id)::integer,
    coalesce(sum(tr.cantidad), 0)::integer,
    round(coalesce(sum(tr.precio_total_usd), 0)::numeric, 2)
  into v_checkout_warehouses, v_checkout_qty, v_checkout_total
  from public.transaction_requests tr
  where tr.status not in ('rechazado', 'cancelado')
    and (
      tr.id = new.id
      or (
        new.checkout_group_id is not null
        and tr.checkout_group_id = new.checkout_group_id
      )
    );

  perform public.mc_insert_notification_dedup (
    new.aliado_id,
    format ('Pedido #%s registrado', v_folio),
    case
      when v_checkout_warehouses > 1 then
        format (
          'Recibimos su pedido #%s con %s almacenes (%s uds · %s REF). '
          'B2B Conecta coordinará la confirmación y el envío por cada almacén.',
          v_folio,
          v_checkout_warehouses,
          v_checkout_qty,
          v_checkout_total
        )
      else
        format (
          'Recibimos su pedido #%s hacia %s (%s uds · %s REF). '
          'B2B Conecta coordinará la confirmación y el envío.',
          v_folio,
          v_warehouse,
          v_checkout_qty,
          v_checkout_total
        )
    end,
    'pedido',
    v_checkout_anchor,
    null,
    'tr_insert:aliado:' || v_checkout_anchor
  );

  return new;
end;
$function$;

drop trigger if exists trg_mc_notify_tr_insert on public.transaction_requests;
create constraint trigger trg_mc_notify_tr_insert
  after insert on public.transaction_requests
  deferrable initially deferred
  for each row
  execute function public.mc_notify_tr_insert();
