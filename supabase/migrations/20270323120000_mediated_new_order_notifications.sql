-- Notificaciones de nuevo pedido alineadas al flujo intermediado:
-- 1) Admin primero (supervisión / gestión).
-- 2) Proveedor con copy de que B2B Conecta gestiona el pedido (no marketplace directo).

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

  -- 1) Administración: dueña operativa del pedido intermediado.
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

  -- 2) Proveedor: aviso operativo; B2B Conecta gestiona el fulfillment.
  perform public.mc_insert_notification (
    new.importador_id,
    'Nuevo pedido vía B2B Conecta',
    format (
      'B2B Conecta gestiona el pedido «%s» de %s — %s uds · %s REF. '
      'Conserve disponibilidad; Administración coordinará reserva, factura y retiro.',
      v_product,
      coalesce (v_aliado_name, 'una tienda minorista'),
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
  'Al crear pedido: notifica primero a Admin (intermediación) y luego al proveedor con copy B2B gestiona.';

notify pgrst, 'reload schema';
