-- Notificaciones al minorista: cara pública del importador = «Almacén [Estado]».
-- Administración e importadores siguen viendo el nombre comercial completo.
-- El push reutiliza title/body de `notifications`; no hace falta tocar Edge Functions.

create or replace function public.mc_warehouse_label (p_id uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when nullif(btrim(p.estado), '') is not null then 'Almacén ' || btrim(p.estado)
    else 'Almacén'
  end
  from public.profiles p
  where p.id = p_id;
$$;

revoke all on function public.mc_warehouse_label (uuid) from public;

comment on function public.mc_warehouse_label (uuid) is
  'Etiqueta pública del importador para el minorista: Almacén [Estado].';

-- Nombre de un actor según el rol del destinatario de la notificación.
create or replace function public.mc_actor_label_for_role (
  p_actor_id uuid,
  p_viewer_role text
)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case
    when lower(coalesce(p_viewer_role, '')) = 'aliado'
         and coalesce(p.role, '') = 'importador'
      then public.mc_warehouse_label(p.id)
    else coalesce(
      nullif(btrim(p.business_name), ''),
      public.mc_warehouse_label(p.id),
      'Un usuario'
    )
  end
  from public.profiles p
  where p.id = p_actor_id;
$$;

revoke all on function public.mc_actor_label_for_role (uuid, text) from public;

comment on function public.mc_actor_label_for_role (uuid, text) is
  'Para aliado+importador → Almacén [Estado]; resto → business_name.';

-- ---------------------------------------------------------------------------
-- Chat de pedido: el minorista ve el almacén; admin e importador ven comercial.
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_trm_insert ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado uuid;
  v_imp uuid;
  v_status text;
  v_product text;
  v_name text;
  v_admin_name text;
  v_preview text;
  v_body text;
  v_admin uuid;
begin
  perform set_config('row_security', 'off', true);

  select tr.aliado_id, tr.importador_id, tr.status, nullif(btrim(pr.name), '')
    into v_aliado, v_imp, v_status, v_product
  from public.transaction_requests tr
  left join public.products pr on pr.id = tr.product_id
  where tr.id = new.transaction_request_id;

  if v_aliado is null then
    return new;
  end if;

  v_preview := public.mc_message_preview(new.body, new.attachments);
  if v_product is not null then
    v_body := 'En el pedido de ' || v_product || ': ' || v_preview;
  else
    v_body := 'En tu pedido: ' || v_preview;
  end if;

  v_admin_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');

  if new.author_role = 'aliado' and v_imp is not null then
    v_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');
    perform public.mc_insert_notification(
      v_imp,
      v_name,
      v_body,
      'mensaje',
      new.transaction_request_id::text
    );
  elsif new.author_role = 'importador' then
    v_name := coalesce(
      public.mc_actor_label_for_role(new.author_id, 'aliado'),
      'Almacén'
    );
    perform public.mc_insert_notification(
      v_aliado,
      v_name,
      v_body,
      'mensaje',
      new.transaction_request_id::text
    );
  elsif new.author_role = 'administrador' then
    perform public.mc_insert_notification(
      v_aliado,
      'B2B Conecta',
      v_body,
      'mensaje',
      new.transaction_request_id::text
    );
    if v_imp is not null then
      perform public.mc_insert_notification(
        v_imp,
        'B2B Conecta',
        v_body,
        'mensaje',
        new.transaction_request_id::text
      );
    end if;
  end if;

  if new.author_role in ('aliado', 'importador')
     and v_status = 'entregado' then
    for v_admin in
      select adm.id
      from public.profiles adm
      where adm.role = 'administrador'
        and adm.deactivated_at is null
        and adm.id is distinct from new.author_id
        and adm.id is distinct from v_aliado
        and adm.id is distinct from v_imp
    loop
      perform public.mc_insert_notification(
        v_admin,
        v_admin_name,
        v_body,
        'mensaje',
        new.transaction_request_id::text
      );
    end loop;
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Mensaje directo tienda ↔ almacén
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_store_supplier_message ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado uuid;
  v_imp uuid;
  v_product text;
  v_name text;
  v_preview text;
  v_body text;
begin
  perform set_config('row_security', 'off', true);

  select t.aliado_id, t.importador_id
    into v_aliado, v_imp
  from public.store_supplier_threads t
  where t.id = new.thread_id;

  v_product := nullif(btrim(coalesce(new.product_name, '')), '');
  v_preview := public.mc_message_preview(new.body, '[]'::jsonb);

  if new.author_role = 'aliado' and v_imp is not null then
    v_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');
    v_body := case
      when v_product is not null then
        'Preguntó por ' || v_product || ': ' || v_preview
      else
        'Sobre tu catálogo: ' || v_preview
    end;
    perform public.mc_insert_notification(
      v_imp,
      v_name,
      v_body,
      'mensaje_directo',
      new.thread_id::text
    );
  elsif new.author_role = 'importador' and v_aliado is not null then
    v_name := coalesce(
      public.mc_actor_label_for_role(new.author_id, 'aliado'),
      'Almacén'
    );
    v_body := case
      when v_product is not null then
        'Sobre ' || v_product || ': ' || v_preview
      else
        'Sobre su catálogo: ' || v_preview
    end;
    perform public.mc_insert_notification(
      v_aliado,
      v_name,
      v_body,
      'mensaje_directo',
      new.thread_id::text
    );
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Catálogo publicado → solo aliados
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_catalog_published (
  p_owner uuid,
  p_count integer,
  p_product_name text default null,
  p_product_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_name text;
  v_is_importer boolean := false;
  v_product text;
  v_user uuid;
  v_first boolean := false;
begin
  if p_owner is null or coalesce(p_count, 0) < 1 then
    return;
  end if;

  perform set_config('row_security', 'off', true);

  select p.role = 'importador', public.mc_warehouse_label(p.id)
    into v_is_importer, v_name
  from public.profiles p
  where p.id = p_owner;

  if v_is_importer is distinct from true then
    return;
  end if;

  v_name := coalesce(v_name, 'Almacén');
  v_product := coalesce(nullif(btrim(p_product_name), ''), 'un repuesto');

  update public.profiles
  set catalog_announced_at = now()
  where id = p_owner
    and catalog_announced_at is null;

  v_first := found;

  if v_first then
    for v_user in
      select p.id
      from public.profiles p
      where p.role = 'aliado'
        and p.deactivated_at is null
        and coalesce(p.account_access_status, 'active') = 'active'
        and p.id <> p_owner
    loop
      perform public.mc_insert_notification(
        v_user,
        v_name || ' publicó su catálogo',
        'Ya puedes ver sus repuestos en B2B Conecta.',
        'catalogo',
        p_owner::text
      );
    end loop;
    return;
  end if;

  for v_user in
    select distinct audience.user_id
    from (
      select tr.aliado_id as user_id
      from public.transaction_requests tr
      where tr.importador_id = p_owner
      union
      select f.user_id
      from public.aliado_product_favorites f
      join public.products pr on pr.id = f.product_id
      where pr.owner_id = p_owner
    ) audience
    join public.profiles p on p.id = audience.user_id
    where p.role = 'aliado'
      and p.deactivated_at is null
      and coalesce(p.account_access_status, 'active') = 'active'
      and p.id <> p_owner
  loop
    perform public.mc_insert_notification(
      v_user,
      v_name,
      case
        when p_count = 1 then 'Nuevo en su catálogo: ' || v_product || '.'
        else 'Publicó ' || p_count::text || ' productos nuevos en su catálogo.'
      end,
      'catalogo',
      case
        when p_count = 1 and p_product_id is not null then p_product_id::text
        else p_owner::text
      end
    );
  end loop;
end;
$$;

revoke all on function public.mc_notify_catalog_published (uuid, integer, text, uuid) from public;

-- ---------------------------------------------------------------------------
-- Promociones → solo aliados
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_promo_campaign_aliados ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_should boolean := false;
  v_name text;
  v_label text;
  v_offer text;
  v_title text;
  v_body text;
  v_user uuid;
begin
  if new.is_active is distinct from true then
    return new;
  end if;

  if tg_op = 'INSERT' then
    v_should := true;
  elsif tg_op = 'UPDATE' then
    v_should := old.is_active is distinct from true;
  end if;

  if not v_should then
    return new;
  end if;

  perform set_config('row_security', 'off', true);

  v_label := coalesce(
    nullif(btrim(new.display_title), ''),
    nullif(btrim(new.internal_title), ''),
    'una promoción'
  );

  if new.discount_percent is not null and new.discount_percent > 0 then
    v_offer := trim(to_char(new.discount_percent, 'FM999'))
      || '% en '
      || v_label;
  else
    v_offer := v_label;
  end if;

  if new.importador_id is not null then
    v_name := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');
    v_title := 'Nueva promoción de ' || v_name;
  else
    v_title := 'Nueva promoción en el catálogo';
  end if;
  v_body := v_offer || '. Mírala en el catálogo.';

  for v_user in
    select p.id
    from public.profiles p
    where p.role = 'aliado'
      and p.deactivated_at is null
      and coalesce(p.account_access_status, 'active') = 'active'
  loop
    perform public.mc_insert_notification(
      v_user,
      v_title,
      v_body,
      'promocion',
      new.id::text
    );
  end loop;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Estados de pedido → copy al aliado con almacén
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_tr_status_changed ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp_name text;
  v_carrier_name text;
  v_anchor text;
  v_product text;
  v_has_carriers boolean;
  v_title text;
  v_body text;
  v_target uuid;
  v_aliado_title text;
  v_aliado_body text;
begin
  perform set_config ('row_security', 'off', true);

  if tg_op <> 'UPDATE' then
    return new;
  end if;

  if old.status is not distinct from new.status then
    return new;
  end if;

  v_imp_name := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');

  select nullif(trim(ic.company_name), '')
    into v_carrier_name
  from public.importer_carriers ic
  where ic.id = new.importer_carrier_id;

  v_anchor := public.mc_tr_notif_anchor_id (new)::text;
  v_product := public.mc_tr_product_label (new);
  v_has_carriers := public.motoconecta_importador_has_active_carriers (new.importador_id);

  if new.status in (
    'en_preparacion'::text,
    'pedido_listo'::text,
    'en_transito'::text,
    'enviado'::text
  ) then
    v_target := new.aliado_id;
    v_title := case new.status
      when 'en_preparacion' then 'Pedido en preparación'
      when 'pedido_listo' then 'Listo para despacho'
      when 'en_transito' then 'Pedido en tránsito'
      else 'Actualización de pedido'
    end;

    v_body := case new.status
      when 'en_preparacion' then format(
        '%s confirmó su solicitud y está preparando %s.',
        v_imp_name,
        v_product
      )
      when 'pedido_listo' then case
        when v_has_carriers then
          format(
            'Su pedido %s está listo en %s. Elija un transportista o deje la entrega a elección del almacén.',
            v_product,
            v_imp_name
          )
        else
          format(
            'Su pedido %s está listo para despacho en %s.',
            v_product,
            v_imp_name
          )
      end
      when 'en_transito' then case
        when v_carrier_name is not null then
          format(
            '%s despachó %s con %s. Va en camino a su taller.',
            v_imp_name,
            v_product,
            v_carrier_name
          )
        else
          format(
            '%s marcó %s como en tránsito. Va en camino a su taller.',
            v_imp_name,
            v_product
          )
      end
      else 'Hay un cambio de estado en su pedido.'
    end;

  elsif new.status = 'entregado'::text then
    v_target := new.importador_id;
    v_title := 'Pedido recibido';
    v_body := format(
      'La tienda confirmó la recepción de %s. Durante 7 días puede registrar una devolución o una queja.',
      v_product
    );
    v_aliado_title := 'Pedido recibido';
    v_aliado_body := format(
      'Confirmó la recepción de %s. El pedido queda registrado. Durante 7 días puede pedir una devolución o presentar una queja desde el detalle del pedido.',
      v_product
    );

  elsif new.status = 'rechazado'::text then
    v_target := new.aliado_id;
    v_title := 'Pedido rechazado';
    v_body := format(
      'Su solicitud de %s fue rechazada. Revísela en Pedidos.',
      v_product
    );

  else
    return new;
  end if;

  if v_target is not null
     and not exists (
       select 1
       from public.notifications n
       where n.user_id = v_target
         and n.type = 'pedido'
         and n.related_id = v_anchor
         and n.title = v_title
         and n.created_at > now () - interval '3 minutes'
     ) then
    insert into public.notifications (user_id, title, body, type, related_id)
    values (
      v_target,
      v_title,
      coalesce(nullif(trim(v_body), ''), v_title),
      'pedido',
      v_anchor
    );
  end if;

  if v_aliado_title is not null
     and new.aliado_id is not null
     and not exists (
       select 1
       from public.notifications n
       where n.user_id = new.aliado_id
         and n.type = 'pedido'
         and n.related_id = v_anchor
         and n.title = v_aliado_title
         and n.created_at > now () - interval '3 minutes'
     ) then
    insert into public.notifications (user_id, title, body, type, related_id)
    values (
      new.aliado_id,
      v_aliado_title,
      v_aliado_body,
      'pedido',
      v_anchor
    );
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Transportista / flete / recolección
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_tr_carrier_y_flete ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp_name text;
  v_aliado_name text;
  v_carrier_name text;
  v_anchor text;
  v_pickup_line text;
  v_product text;
begin
  perform set_config ('row_security', 'off', true);

  if tg_op <> 'update' then
    return new;
  end if;

  v_imp_name := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');

  select nullif(trim(p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  select nullif(trim(ic.company_name), '')
    into v_carrier_name
  from public.importer_carriers ic
  where ic.id = new.importer_carrier_id;

  v_anchor := public.mc_tr_notif_anchor_id (new)::text;
  v_product := public.mc_tr_product_label (new);

  if new.importer_carrier_id is not null
     and (
       old.importer_carrier_id is null
       or old.importer_carrier_id is distinct from new.importer_carrier_id
     )
     and new.carrier_selected_at is not null
     and (
       old.carrier_selected_at is null
       or old.carrier_selected_at is distinct from new.carrier_selected_at
     ) then
    perform public.mc_insert_notification (
      new.importador_id,
      'Transportista elegido',
      format(
        '%s eligió %s para el despacho de %s.',
        coalesce(v_aliado_name, 'El aliado'),
        coalesce(v_carrier_name, 'un transportista'),
        v_product
      ),
      'pedido',
      v_anchor
    );

    if public.mc_tr_is_notification_anchor_row (new, 'aliado_importador') then
      perform public.mc_insert_notification (
        new.aliado_id,
        'Transportista confirmado',
        case coalesce(new.carrier_flete_pago_modo_snapshot, '')
          when 'pago_separado' then format(
            'Seleccionó %s con factura de flete aparte. Cuando el almacén la adjunte podrá registrar el pago del transporte.',
            coalesce(v_carrier_name, 'el transportista')
          )
          else format(
            'Seleccionó %s. El flete irá incluido en la factura del almacén.',
            coalesce(v_carrier_name, 'el transportista')
          )
        end,
        'pedido',
        v_anchor
      );
    end if;
  end if;

  if new.carrier_decision = 'skipped'
     and old.carrier_decision is distinct from 'skipped' then
    perform public.mc_insert_notification (
      new.importador_id,
      'Entrega a elección del importador',
      format(
        '%s dejó la entrega de %s a su criterio. Confirme el punto de recolección.',
        coalesce(v_aliado_name, 'El aliado'),
        v_product
      ),
      'pedido',
      v_anchor
    );
  end if;

  if new.pickup_confirmed_at is not null
     and old.pickup_confirmed_at is null then
    v_pickup_line := coalesce(
      nullif(trim(concat_ws(', ', new.pickup_ciudad, new.pickup_estado)), ''),
      nullif(trim(new.pickup_label), ''),
      'ubicación confirmada'
    );

    perform public.mc_insert_notification (
      new.aliado_id,
      'Punto de recolección confirmado',
      format(
        '%s confirmó el punto de recolección de %s: %s.',
        v_imp_name,
        v_product,
        v_pickup_line
      ),
      'pedido',
      v_anchor
    );
  end if;

  if new.flete_factura_storage_path is not null
     and length(trim(new.flete_factura_storage_path)) > 0
     and (
       old.flete_factura_storage_path is null
       or length(trim(old.flete_factura_storage_path)) = 0
       or old.flete_factura_storage_path is distinct from new.flete_factura_storage_path
     )
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador') then
    perform public.mc_insert_notification (
      new.aliado_id,
      case
        when old.flete_factura_storage_path is not null
             and length(trim(old.flete_factura_storage_path)) > 0
          then 'Factura del flete actualizada'
        else 'Factura del flete disponible'
      end,
      format(
        '%s adjuntó la factura del transporte de %s. Revise el monto y registre el pago del flete.',
        v_imp_name,
        v_product
      ),
      'pedido',
      v_anchor
    );
  end if;

  if new.flete_comprobante_pago_storage_path is not null
     and length(trim(new.flete_comprobante_pago_storage_path)) > 0
     and (
       old.flete_comprobante_pago_storage_path is null
       or length(trim(old.flete_comprobante_pago_storage_path)) = 0
       or old.flete_comprobante_pago_storage_path is distinct from new.flete_comprobante_pago_storage_path
     ) then
    perform public.mc_insert_notification (
      new.importador_id,
      'Comprobante de pago del flete',
      format(
        '%s registró el pago del flete de %s. Revíselo en Pedidos.',
        coalesce(v_aliado_name, 'El aliado'),
        v_product
      ),
      'pedido',
      v_anchor
    );
  end if;

  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Pago y factura → copy al aliado con almacén
-- ---------------------------------------------------------------------------
create or replace function public.mc_notify_tr_pago_y_factura ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_imp_name text;
  v_aliado_name text;
  v_anchor text;
  v_nota text;
begin
  perform set_config ('row_security', 'off', true);

  v_imp_name := coalesce(public.mc_warehouse_label(new.importador_id), 'Almacén');

  select nullif(trim(p.business_name), '')
    into v_aliado_name
  from public.profiles p
  where p.id = new.aliado_id;

  v_anchor := public.mc_tr_notif_anchor_id (new)::text;

  if new.proveedor_factura_storage_path is not null
     and length(trim(new.proveedor_factura_storage_path)) > 0
     and (
       old.proveedor_factura_storage_path is null
       or length(trim(old.proveedor_factura_storage_path)) = 0
       or old.proveedor_factura_storage_path is distinct from new.proveedor_factura_storage_path
     )
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador') then
    perform public.mc_insert_notification (
      new.aliado_id,
      case
        when old.proveedor_factura_storage_path is not null
             and length(trim(old.proveedor_factura_storage_path)) > 0
          then 'Factura del almacén actualizada'
        else 'Factura del almacén disponible'
      end,
      format(
        '%s adjuntó su factura%s. Revise el monto y registre su pago en Pedidos.',
        v_imp_name,
        case
          when new.checkout_group_id is not null then ' para su bloque en este carrito'
          else ''
        end
      ),
      'pago',
      v_anchor
    );
  end if;

  if new.pago_estado_revision = 'en_revision'
     and old.pago_estado_revision is distinct from 'en_revision'
     and public.mc_tr_is_notification_anchor_row (new, 'importador_comprobante') then
    if new.comprobante_pago_storage_path is not null
       and length(trim(new.comprobante_pago_storage_path)) > 0 then
      perform public.mc_insert_notification (
        new.importador_id,
        'Comprobante de pago recibido',
        format(
          '%s adjuntó un comprobante para revisar%s.',
          coalesce(v_aliado_name, 'El aliado'),
          case
            when new.checkout_group_id is not null then ' (varias líneas del mismo carrito)'
            else ''
          end
        ),
        'pago',
        new.id::text
      );
    elsif trim(coalesce(new.pago_metodo, '')) = 'efectivo' then
      perform public.mc_insert_notification (
        new.importador_id,
        'Pago en efectivo declarado',
        format(
          '%s declaró pago en efectivo%s. Confirme cuando haya recibido el dinero.',
          coalesce(v_aliado_name, 'El aliado'),
          case
            when new.checkout_group_id is not null then ' (varias líneas del mismo carrito)'
            else ''
          end
        ),
        'pago',
        new.id::text
      );
    end if;
  end if;

  if new.pago_estado_revision is distinct from old.pago_estado_revision
     and new.pago_estado_revision in ('aprobado', 'rechazado')
     and public.mc_tr_is_notification_anchor_row (new, 'aliado_importador') then
    v_nota := nullif(trim(new.pago_comprobante_rechazo_nota), '');

    if new.pago_estado_revision = 'aprobado' then
      perform public.mc_insert_notification (
        new.aliado_id,
        'Pago confirmado por el almacén',
        format(
          case
            when trim(coalesce(new.pago_metodo, '')) = 'efectivo'
              then '%s confirmó la recepción del pago en efectivo.'
            else '%s confirmó su comprobante de pago.'
          end,
          v_imp_name
        ),
        'pago',
        v_anchor
      );
    else
      perform public.mc_insert_notification (
        new.aliado_id,
        'Comprobante de pago rechazado',
        format(
          '%s no aprobó su comprobante.%s',
          v_imp_name,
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

-- ---------------------------------------------------------------------------
-- Cambio / reposición: tránsito → aliado ve almacén; entrega → importador ve tienda
-- ---------------------------------------------------------------------------
create or replace function public.advance_replacement_order (
  p_caso_id uuid,
  p_status text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_row public.replacement_orders%rowtype;
  v_next text := lower(btrim(coalesce(p_status, '')));
  v_tr public.transaction_requests%rowtype;
  v_name text;
  v_notify uuid;
  v_title text;
  v_body text;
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

  if v_next = 'en_transito' then
    v_name := coalesce(public.mc_warehouse_label(v_tr.importador_id), 'Almacén');
    v_notify := v_tr.aliado_id;
    v_title := v_name || ' · Cambio en tránsito';
    v_body := v_name || ': el cambio de producto va en camino.';
  else
    select coalesce(nullif(btrim(p.business_name), ''), 'La tienda')
      into v_name
    from public.profiles p
    where p.id = v_tr.aliado_id;
    if v_name is null or btrim(v_name) = '' then
      v_name := 'La tienda';
    end if;
    v_notify := v_tr.importador_id;
    v_title := v_name || ' · Cambio recibido';
    v_body := v_name || ' confirmó la recepción del cambio de producto.';
  end if;

  if v_notify is not null then
    perform public.mc_insert_notification (
      v_notify,
      v_title,
      v_body,
      'pedido',
      public.mc_tr_notif_anchor_id (v_tr)::text
    );
  end if;

  return jsonb_build_object('id', v_row.id, 'status', v_next);
end;
$$;

revoke all on function public.advance_replacement_order (uuid, text) from public;
grant execute on function public.advance_replacement_order (uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Historial: reescribe nombres comerciales ya guardados en avisos a aliados.
-- Solo sustituye business_name de importadores (longitud ≥ 4) por Almacén [Estado].
-- ---------------------------------------------------------------------------
update public.notifications n
set
  title = replace(n.title, btrim(imp.business_name), public.mc_warehouse_label(imp.id)),
  body = replace(n.body, btrim(imp.business_name), public.mc_warehouse_label(imp.id))
from public.profiles recip
join public.profiles imp on true
where n.user_id = recip.id
  and recip.role = 'aliado'
  and imp.role = 'importador'
  and nullif(btrim(imp.business_name), '') is not null
  and char_length(btrim(imp.business_name)) >= 4
  and (
    position(btrim(imp.business_name) in n.title) > 0
    or position(btrim(imp.business_name) in coalesce(n.body, '')) > 0
  );

-- Frases genéricas residuales en avisos a minoristas (sin nombre comercial).
update public.notifications n
set
  title = replace(
    replace(
      replace(
        replace(n.title, 'Factura del proveedor', 'Factura del almacén'),
        'Pago confirmado por el importador',
        'Pago confirmado por el almacén'
      ),
      'Su proveedor',
      'Almacén'
    ),
    'del proveedor',
    'del almacén'
  ),
  body = replace(
    replace(
      replace(
        replace(
          replace(
            replace(coalesce(n.body, ''), 'El importador', 'El almacén'),
            'el importador',
            'el almacén'
          ),
          'El proveedor',
          'El almacén'
        ),
        'el proveedor',
        'el almacén'
      ),
      'Su proveedor',
      'Almacén'
    ),
    'del proveedor',
    'del almacén'
  )
from public.profiles recip
where n.user_id = recip.id
  and recip.role = 'aliado'
  and (
    n.title ilike '%proveedor%'
    or n.title ilike '%importador%'
    or coalesce(n.body, '') ilike '%proveedor%'
    or coalesce(n.body, '') ilike '%importador%'
  );
