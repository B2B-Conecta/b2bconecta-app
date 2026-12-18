-- Flujo intermediado de Ajuste de cantidad (Importador -> B2B/Admin -> Aliado).
--
-- Estados en `transaction_requests.qty_adjustment_status` y `order_proposal_catalog.status`:
--   - `en_revision_b2b`: solicitado por el Importador; solo visible/accionable por Admin.
--   - `correccion_proveedor`: Admin pidió corrección al Importador; el Importador puede enviar reemplazo.
--   - `pendiente_aliado`: enviado por Admin al Aliado; solo ahora el Aliado puede aceptar o rechazar.
--   - `aceptado`: aceptado por el Aliado; cambios aplicados atómicamente solo a las partidas de la propuesta.
--   - `rechazado_aliado`: rechazado por el Aliado; cantidades originales intactas; el caso vuelve a B2B.
--   - `reemplazada` (en `order_proposal_catalog`): propuesta sustituida por una más reciente; no accionable.
--
-- Propuestas históricas:
--   - Las filas históricas con `qty_adjustment_status = 'aceptado'` o `'rechazado'` se conservan intactas.
--   - Cualquier fila previa en `pendiente_aliado` sigue siendo respondible por el Aliado sin perder datos.

alter table public.order_proposal_catalog
  add column if not exists status text not null default 'en_revision_b2b',
  add column if not exists requested_by uuid references public.profiles(id) on delete set null,
  add column if not exists requested_at timestamptz not null default now(),
  add column if not exists reviewed_by uuid references public.profiles(id) on delete set null,
  add column if not exists sent_to_aliado_at timestamptz,
  add column if not exists admin_note text,
  add column if not exists responded_by uuid references public.profiles(id) on delete set null,
  add column if not exists responded_at timestamptz,
  add column if not exists replaced_by uuid references public.order_proposal_catalog(proposal_id) on delete set null,
  add column if not exists replaced_at timestamptz;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.order_proposal_catalog'::regclass
      and conname = 'order_proposal_catalog_status_check'
  ) then
    alter table public.order_proposal_catalog
      add constraint order_proposal_catalog_status_check
      check (status in (
        'en_revision_b2b',
        'correccion_proveedor',
        'pendiente_aliado',
        'aceptado',
        'rechazado_aliado',
        'reemplazada'
      ));
  end if;
end $$;

-- 1) Cotización de propuesta: autoriza Importador, Aliado y Administrador;
--    evalúa mínimos compartidos de variantes (`parent_sku`) y grupos explícitos,
--    separando `issues` bloqueantes de `minimum_issues` informativos para B2B.
create or replace function public.order_proposal_quote(
  p_request_id uuid,
  p_quantities jsonb,
  p_additions jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = 'public'
as $$
declare
  v_uid uuid := auth.uid();
  v_is_admin boolean := false;
  a transaction_requests%rowtype;
  supplier profiles%rowtype;
  p products%rowtype;
  l transaction_requests%rowtype;
  ref numeric;
  usd numeric;
  unit numeric;
  promo record;
  pct numeric;
  entry record;
  q integer;
  item jsonb;
  items jsonb := '[]';
  groups jsonb := '{}';
  variant_families jsonb := '{}';
  v_parent text;
  v_fam_count integer;
  v_fam_min integer;
  v_fam_stock bigint;
  v_fam_name text;
  subtotal numeric := 0;
  ref_total numeric := 0;
  units integer := 0;
  issues text[] := '{}';
  min_issues text[] := '{}';
begin
  select exists (
    select 1 from public.profiles where id = v_uid and role = 'administrador'
  ) into v_is_admin;

  select * into strict a
  from transaction_requests
  where id = p_request_id
    and (v_is_admin or v_uid in (importador_id, aliado_id));

  select * into strict supplier from profiles where id = a.importador_id;

  for entry in
    select tr.product_id as pid, tr.id as lid,
      coalesce((p_quantities ->> tr.id::text)::integer, tr.cantidad) as qty,
      null::uuid as replaces
    from transaction_requests tr
    where (tr.id = a.id or tr.checkout_group_id = a.checkout_group_id)
      and tr.aliado_id = a.aliado_id
      and tr.importador_id = a.importador_id
      and tr.status = 'pendiente'
    union all
    select e.key::uuid, null::uuid,
      case when jsonb_typeof(e.value) = 'object' then (e.value ->> 'qty')::integer
           else (e.value #>> '{}')::integer end,
      case when jsonb_typeof(e.value) = 'object' then nullif(e.value ->> 'replaces', '')::uuid
           else null::uuid end
    from jsonb_each(coalesce(p_additions, '{}'::jsonb)) e
    order by pid, lid
  loop
    q := entry.qty;
    select * into strict p from products where id = entry.pid and owner_id = a.importador_id;
    if q < 0 or q is null then
      raise exception 'Cantidad inválida.';
    end if;

    if entry.lid is null then
      if q = 0 or exists (
        select 1 from transaction_requests t
        where (t.id = a.id or t.checkout_group_id = a.checkout_group_id)
          and t.importador_id = a.importador_id
          and t.product_id = p.id
      ) then
        raise exception 'Elija un repuesto distinto a los del pedido.';
      end if;
      if entry.replaces is not null and not exists (
        select 1 from transaction_requests t
        where t.id = entry.replaces
          and t.aliado_id = a.aliado_id
          and t.importador_id = a.importador_id
          and (t.id = a.id or t.checkout_group_id = a.checkout_group_id)
      ) then
        issues := array_append(issues, 'La alternativa no corresponde a una línea de este pedido.');
      elsif entry.replaces is not null and coalesce(
        (p_quantities ->> entry.replaces::text)::integer,
        (select cantidad from transaction_requests where id = entry.replaces)
      ) <> 0 then
        issues := array_append(issues, 'Marque agotada la línea original antes de sustituirla.');
      end if;
      if not p.is_active or q > p.stock - coalesce(p.stock_reserved, 0) then
        issues := array_append(issues, format('Stock insuficiente para %s.', p.name));
      end if;
      select campaign_id, discount_percent into promo
      from public.promo_resolve_discount_for_product(p.id, p.owner_id, null)
      limit 1;
      pct := case
        when public.motoconecta_product_volume_discount_pct(p.discount_rules, q) > 0 then null
        else promo.discount_percent
      end;
      ref := public.mc_checkout_ref_unit_v1(p.price_usd, p.discount_rules, q, pct);
      usd := public.mc_checkout_usd_unit_v1(ref, p.sale_price_usd, p.discount_rules, coalesce(supplier.pago_solo_divisas, false));
      unit := case when a.metodo_pago_moneda = 'DIVISAS' then usd else ref end;
      item := jsonb_build_object(
        'id', p.id, 'name', p.name, 'sku', p.sku, 'image', p.image_url,
        'qty', q, 'unit', unit, 'ref', ref, 'usd', usd,
        'campaign_id', promo.campaign_id, 'base', p.price_usd
      );
      if entry.replaces is not null then
        item := item || jsonb_build_object('kind', 'substitute', 'replaces', entry.replaces);
      end if;
      items := items || jsonb_build_array(item);
    else
      select * into strict l from transaction_requests where id = entry.lid;
      unit := l.precio_total_usd / l.cantidad;
      ref := coalesce((l.discount_rules ->> 'checkout_ref_unit')::numeric, l.total_ref / l.cantidad, unit);
    end if;

    -- Evaluación de mínimos: grupo explícito > familia de variantes (`parent_sku`) > MOQ individual.
    if q > 0 then
      if p.minimum_group_id is not null then
        groups := groups || jsonb_build_object(
          p.minimum_group_id::text,
          coalesce((groups ->> p.minimum_group_id::text)::integer, 0) + q
        );
      else
        v_parent := nullif(lower(btrim(coalesce(p.parent_sku, ''))), '');
        v_fam_count := 0;
        if v_parent is not null then
          select count(*)::integer into v_fam_count
          from public.products p2
          where p2.owner_id = a.importador_id
            and p2.minimum_group_id is null
            and p2.is_active = true
            and lower(btrim(coalesce(p2.parent_sku, ''))) = v_parent;
        end if;

        if v_fam_count >= 2 then
          variant_families := variant_families || jsonb_build_object(
            v_parent,
            coalesce((variant_families ->> v_parent)::integer, 0) + q
          );
        elsif coalesce(supplier.min_order_units, 0) < 1
              and q < coalesce(p.min_order_qty, 1) then
          min_issues := array_append(
            min_issues,
            format('%s requiere %s unidades (propuestas: %s).', p.name, p.min_order_qty, q)
          );
        end if;
      end if;
    end if;

    subtotal := subtotal + q * unit;
    ref_total := ref_total + q * ref;
    units := units + q;
  end loop;

  -- Mínimos de grupos explícitos (`product_minimum_groups`).
  for entry in
    select g.name, g.minimum_units - e.value::integer as missing
    from jsonb_each_text(groups) e
    join product_minimum_groups g on g.id = e.key::uuid
    where e.value::integer < g.minimum_units
  loop
    min_issues := array_append(
      min_issues,
      case when entry.missing = 1
        then format('Falta 1 unidad para el mínimo combinado de «%s».', entry.name)
        else format('Faltan %s unidades para el mínimo combinado de «%s».', entry.missing, entry.name)
      end
    );
  end loop;

  -- Mínimos compartidos de familias de variantes (`parent_sku`) cuando no manda `min_order_units` del proveedor.
  if coalesce(supplier.min_order_units, 0) < 1 then
    for entry in select key as parent_key, value::integer as fam_units from jsonb_each_text(variant_families) loop
      select
        max(greatest(coalesce(p2.min_order_qty, 1), 1))::integer,
        min(p2.name),
        coalesce(sum(greatest(p2.stock - coalesce(p2.stock_reserved, 0), 0)), 0)
      into v_fam_min, v_fam_name, v_fam_stock
      from public.products p2
      where p2.owner_id = a.importador_id
        and p2.minimum_group_id is null
        and p2.is_active = true
        and lower(btrim(coalesce(p2.parent_sku, ''))) = entry.parent_key;

      if coalesce(v_fam_min, 1) >= 2 and entry.fam_units < v_fam_min then
        min_issues := array_append(
          min_issues,
          case when (v_fam_min - entry.fam_units) = 1
            then format('Falta 1 unidad para el mínimo combinado de «%s».', coalesce(v_fam_name, entry.parent_key))
            else format('Faltan %s unidades para el mínimo combinado de «%s».', v_fam_min - entry.fam_units, coalesce(v_fam_name, entry.parent_key))
          end
        );
      end if;
    end loop;
  end if;

  if units = 0 then
    issues := array_append(issues, 'Agregue al menos un repuesto disponible.');
  end if;
  if units < coalesce(supplier.min_order_units, 0) then
    min_issues := array_append(
      min_issues,
      format('Faltan %s unidades para el mínimo del proveedor.', supplier.min_order_units - units)
    );
  end if;
  if ref_total < coalesce(supplier.min_order_amount_ref, 0) then
    min_issues := array_append(
      min_issues,
      format('Faltan %s REF para el mínimo comercial del proveedor.', round(supplier.min_order_amount_ref - ref_total, 2))
    );
  end if;

  return jsonb_build_object(
    'items', items,
    'subtotal', round(subtotal, 2),
    'units', units,
    'issues', to_jsonb(issues),
    'minimum_issues', to_jsonb(min_issues)
  );
end;
$$;

-- 2) Importador -> B2B: solicita ajuste a Administración (NO envía al Aliado).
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
set search_path = 'public'
as $$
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
    if v_line.proveedor_factura_storage_path is not null
       or v_line.factura_url is not null
       or v_line.comprobante_pago_storage_path is not null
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

  -- Marcar propuestas anteriores reemplazadas como no accionables.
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

  -- Registro en canal privado Admin <-> Importador.
  v_chat_body := public.order_adjustment_proposal_chat_body(v_proposal, v_note, quote);
  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, body, audience
  ) values (
    v_anchor.id, v_user, 'importador',
    'Solicitud de ajuste enviada a B2B Conecta.' || E'\n' || v_chat_body,
    'admin_importador'
  );

  -- Notificar SOLO a Administración (el Aliado no recibe aviso hasta envío de B2B).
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
$$;

-- 3) B2B/Admin -> Aliado: aprueba el envío al Aliado, publica en chat privado Admin <-> Aliado y notifica al Aliado.
create or replace function public.admin_send_qty_adjustment_to_aliado(
  p_proposal_id uuid,
  p_aliado_note text default null
)
returns void
language plpgsql
security definer
set search_path = 'public'
as $$
declare
  v_admin uuid := auth.uid();
  v_prop public.order_proposal_catalog%rowtype;
  v_anchor public.transaction_requests%rowtype;
  v_line public.transaction_requests%rowtype;
  v_note text := nullif(btrim(p_aliado_note), '');
  v_estado text;
  v_almacen text;
  v_body text;
  v_lines_count integer := 0;
begin
  if not exists (
    select 1 from public.profiles where id = v_admin and role = 'administrador'
  ) then
    raise exception 'Solo Administración puede enviar ajustes al aliado.' using errcode = '42501';
  end if;

  select * into v_prop
  from public.order_proposal_catalog
  where proposal_id = p_proposal_id
  for update;

  if not found then
    raise exception 'Propuesta de ajuste no encontrada.';
  end if;

  -- Idempotencia: si ya fue enviada al Aliado, no duplicar avisos ni cambios.
  if v_prop.status = 'pendiente_aliado' then
    return;
  end if;

  if v_prop.status <> 'en_revision_b2b' then
    raise exception 'Esta propuesta ya no está en revisión por B2B (estado: %).', v_prop.status;
  end if;

  for v_line in
    select * from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id
    order by id for update
  loop
    if v_line.status <> 'pendiente'
       or v_line.qty_adjustment_status <> 'en_revision_b2b' then
      raise exception 'El pedido cambió mientras se revisaba el ajuste.';
    end if;
    if v_anchor.id is null then
      v_anchor := v_line;
    end if;
    v_lines_count := v_lines_count + 1;

    update public.transaction_requests
    set qty_adjustment_status = 'pendiente_aliado',
        qty_adjustment_note = v_note,
        updated_at = now()
    where id = v_line.id;
  end loop;

  if v_lines_count = 0 then
    raise exception 'No hay partidas asociadas a esta propuesta.';
  end if;

  update public.order_proposal_catalog
  set status = 'pendiente_aliado',
      reviewed_by = v_admin,
      sent_to_aliado_at = now(),
      admin_note = v_note
  where proposal_id = p_proposal_id;

  select nullif(btrim(estado), '') into v_estado
  from public.profiles
  where id = v_anchor.importador_id;
  v_almacen := case when v_estado is not null then 'Almacén ' || v_estado else 'Almacén' end;

  v_body := format('B2B Conecta envió un ajuste de cantidad para %s.', v_almacen)
    || E'\n'
    || public.order_adjustment_proposal_chat_body(p_proposal_id, v_note, v_prop.items);

  -- Chat privado Admin <-> Aliado (sin exponer identidad comercial ni nota interna del proveedor).
  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, body, audience
  ) values (
    v_anchor.id, v_admin, 'administrador', v_body, 'admin_aliado'
  );

  -- Notificación directa al Aliado con acceso al pedido.
  insert into public.notifications (
    user_id, title, body, type, related_id, channel_audience, dedup_key
  ) values (
    v_anchor.aliado_id,
    'Ajuste de cantidad disponible',
    format('B2B Conecta envió un ajuste para %s. Revisa y responde en tu pedido.', v_almacen),
    'envio',
    v_anchor.id::text,
    'admin_aliado',
    'qty_adj_sent:' || p_proposal_id::text
  );
end;
$$;

grant execute on function public.admin_send_qty_adjustment_to_aliado(uuid, text) to authenticated;

-- 4) B2B/Admin -> Importador: pide corrección al proveedor.
create or replace function public.admin_request_qty_adjustment_correction(
  p_proposal_id uuid,
  p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = 'public'
as $$
declare
  v_admin uuid := auth.uid();
  v_prop public.order_proposal_catalog%rowtype;
  v_anchor public.transaction_requests%rowtype;
  v_line public.transaction_requests%rowtype;
  v_reason text := nullif(btrim(p_reason), '');
  v_count integer := 0;
begin
  if not exists (
    select 1 from public.profiles where id = v_admin and role = 'administrador'
  ) then
    raise exception 'Solo Administración puede pedir corrección al proveedor.' using errcode = '42501';
  end if;

  select * into v_prop
  from public.order_proposal_catalog
  where proposal_id = p_proposal_id
  for update;

  if not found then
    raise exception 'Propuesta de ajuste no encontrada.';
  end if;

  -- Idempotencia.
  if v_prop.status = 'correccion_proveedor' then
    return;
  end if;

  if v_prop.status not in ('en_revision_b2b', 'rechazado_aliado') then
    raise exception 'No se puede pedir corrección en estado %.', v_prop.status;
  end if;

  for v_line in
    select * from public.transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id
    order by id for update
  loop
    if v_anchor.id is null then
      v_anchor := v_line;
    end if;
    v_count := v_count + 1;
    update public.transaction_requests
    set qty_adjustment_status = 'correccion_proveedor',
        qty_adjustment_note = coalesce(v_reason, qty_adjustment_note),
        updated_at = now()
    where id = v_line.id;
  end loop;

  if v_count = 0 then
    raise exception 'No hay partidas asociadas a esta propuesta.';
  end if;

  update public.order_proposal_catalog
  set status = 'correccion_proveedor',
      reviewed_by = v_admin,
      admin_note = v_reason
  where proposal_id = p_proposal_id;

  insert into public.transaction_request_messages (
    transaction_request_id, author_id, author_role, body, audience
  ) values (
    v_anchor.id, v_admin, 'administrador',
    case
      when v_reason is not null then 'B2B Conecta solicitó corregir el ajuste de cantidad: ' || v_reason
      else 'B2B Conecta solicitó corregir el ajuste de cantidad. Envíe una nueva propuesta.'
    end,
    'admin_importador'
  );

  insert into public.notifications (
    user_id, title, body, type, related_id, channel_audience, dedup_key
  ) values (
    v_anchor.importador_id,
    'Corrección requerida en ajuste de cantidad',
    coalesce(v_reason, 'B2B Conecta pidió ajustar tu solicitud. Revisa el pedido y envía una nueva propuesta.'),
    'envio',
    v_anchor.id::text,
    'admin_importador',
    'qty_adj_corr:' || p_proposal_id::text
  );
end;
$$;

grant execute on function public.admin_request_qty_adjustment_correction(uuid, text) to authenticated;

-- 5) B2B/Admin: cerrar ajuste rechazado por el aliado y continuar con cantidades originales.
create or replace function public.admin_dismiss_rejected_qty_adjustment(
  p_proposal_id uuid
)
returns void
language plpgsql
security definer
set search_path = 'public'
as $$
declare
  v_admin uuid := auth.uid();
  v_prop public.order_proposal_catalog%rowtype;
begin
  if not exists (
    select 1 from public.profiles where id = v_admin and role = 'administrador'
  ) then
    raise exception 'Solo Administración puede cerrar un ajuste rechazado.' using errcode = '42501';
  end if;

  select * into v_prop
  from public.order_proposal_catalog
  where proposal_id = p_proposal_id
  for update;

  if not found or v_prop.status <> 'rechazado_aliado' then
    return;
  end if;

  update public.transaction_requests
  set proposal_catalog_summary = null,
      qty_adjustment_proposal_id = null,
      qty_adjustment_status = null,
      qty_adjustment_offered = null,
      qty_adjustment_note = null,
      qty_adjustment_solicitada_snapshot = null,
      updated_at = now()
  where qty_adjustment_proposal_id = p_proposal_id;
end;
$$;

grant execute on function public.admin_dismiss_rejected_qty_adjustment(uuid) to authenticated;

-- 6) Aliado -> B2B: responde SOLO a una propuesta vigente enviada por B2B (`pendiente_aliado`).
create or replace function public.aliado_respond_catalog_adjustment(
  p_proposal_id uuid,
  p_accept boolean,
  p_expected jsonb
)
returns void
language plpgsql
security definer
set search_path = 'public'
as $$
declare
  v_user uuid := auth.uid();
  v_prop public.order_proposal_catalog%rowtype;
  v_line public.transaction_requests%rowtype;
  v_anchor public.transaction_requests%rowtype;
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

  -- Idempotencia ante doble clic o reintento de la misma respuesta.
  if (p_accept and v_prop.status = 'aceptado')
     or (not p_accept and v_prop.status = 'rechazado_aliado') then
    return;
  end if;

  -- Solo es accionable si está vigente y B2B ya la envió al Aliado.
  if v_prop.status <> 'pendiente_aliado' then
    raise exception 'Esta propuesta ya no está vigente para responder (estado: %).', v_prop.status;
  end if;

  saved := v_prop.items;
  if saved is null or saved is distinct from p_expected then
    raise exception 'Actualice el detalle de la propuesta.';
  end if;

  if p_accept then
    select * into strict v_anchor
    from transaction_requests
    where qty_adjustment_proposal_id = p_proposal_id
      and aliado_id = v_user
    order by id limit 1 for update;

    select jsonb_object_agg(id::text, qty_adjustment_offered)
      into quantities
    from transaction_requests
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
        discount_rules, commission_rate_snapshot, promo_campaign_id, importer_carrier_id,
        importer_carrier_driver_id, metodo_pago_moneda, tasa_bcv_aplicada, total_ref, total_bs
      )
      select
        v_user, v_anchor.importador_id, (item ->> 'id')::uuid, 'pendiente', q, u * q, u * q,
        (item ->> 'base')::numeric, u, v_anchor.destino_entrega_usa_perfil, v_anchor.destino_entrega_texto,
        v_anchor.destino_entrega_maps_url, group_id,
        jsonb_build_object(
          'checkout_pricing_version', 1,
          'checkout_payment_currency', v_anchor.metodo_pago_moneda,
          'checkout_ref_unit', r,
          'checkout_usd_unit', (item ->> 'usd')::numeric
        ),
        v_anchor.commission_rate_snapshot, (item ->> 'campaign_id')::uuid,
        v_anchor.importer_carrier_id, v_anchor.importer_carrier_driver_id,
        v_anchor.metodo_pago_moneda, v_anchor.tasa_bcv_aplicada,
        round(r * q, 2), round(r * q * v_anchor.tasa_bcv_aplicada, 2)
      from (
        select (item ->> 'qty')::integer q,
               (item ->> 'unit')::numeric u,
               (item ->> 'ref')::numeric r
      ) prices;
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
      -- Rechazo: conserva cantidades originales y devuelve el caso a B2B (sin cierre automático).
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
          original_checkout_group_id = coalesce(original_checkout_group_id, checkout_group_id),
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
          precio_unitario_proveedor = round(v_line.precio_total_usd / v_line.cantidad, 6),
          precio_unitario_aliado = round(coalesce(v_line.precio_base_aliado_total, v_line.precio_total_usd) / v_line.cantidad, 6),
          total_ref = case when v_line.total_ref is not null then round(v_line.total_ref * v_ratio, 2) else null end,
          total_bs = case when v_line.total_bs is not null then round(v_line.total_bs * v_ratio, 2) else null end,
          updated_at = now()
      where id = v_line.id;
    end if;
  end loop;

  if v_anchor.id is null then
    raise exception 'La propuesta ya no está pendiente.';
  end if;

  update public.order_proposal_catalog
  set status = case when p_accept then 'aceptado' else 'rechazado_aliado' end,
      responded_by = v_user,
      responded_at = now()
  where proposal_id = p_proposal_id;

  -- Registro en chat privado Admin <-> Aliado.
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

  -- Notificar a Administración (y al Importador solo al aceptar, sin exponer datos del Aliado).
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
      'qty_adj_acc_imp:' || p_proposal_id::text
    );
  end if;
end;
$$;

-- 7) Actualizar guardas para permitir transiciones controladas por RPCs SECURITY DEFINER
--    y bloquear edición directa de columnas o cambios de estado mientras haya un ajuste abierto.
create or replace function public.guard_order_quantity_proposal()
returns trigger
language plpgsql
set search_path = 'public'
as $$
begin
  if current_user in ('authenticated', 'anon') then
    if new.qty_adjustment_proposal_id is distinct from old.qty_adjustment_proposal_id
       or new.qty_adjustment_status is distinct from old.qty_adjustment_status then
      raise exception 'Gestione el ajuste de cantidad mediante los comandos del pedido.';
    end if;
    if old.qty_adjustment_proposal_id is not null
       and (new.status is distinct from old.status
         or new.cantidad is distinct from old.cantidad
         or new.checkout_group_id is distinct from old.checkout_group_id
         or new.proveedor_factura_storage_path is distinct from old.proveedor_factura_storage_path
         or new.factura_url is distinct from old.factura_url
         or new.comprobante_pago_storage_path is distinct from old.comprobante_pago_storage_path
         or new.credito_aplicado_monto is distinct from old.credito_aplicado_monto) then
      raise exception 'Resuelva primero el ajuste de cantidad del pedido.';
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.tr_block_status_change_while_qty_pending()
returns trigger
language plpgsql
as $$
begin
  if new.status is distinct from old.status
     and coalesce(old.qty_adjustment_status, '') in (
       'en_revision_b2b', 'correccion_proveedor', 'pendiente_aliado', 'rechazado_aliado'
     )
     and new.status is distinct from 'rechazado' then
    raise exception 'Resuelva primero el ajuste de cantidad antes de cambiar el estado del pedido.';
  end if;
  return new;
end;
$$;

-- Desactivar la publicación cruzada heredada en canal `shared` desde `notifications`;
-- los RPCs ahora escriben explícitamente en `admin_importador` y `admin_aliado`.
create or replace function public.chat_history_for_catalog_adjustment()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $$
begin
  return new;
end;
$$;
