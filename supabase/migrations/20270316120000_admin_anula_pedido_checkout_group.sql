-- Admin «Anular pedido»: anula todas las partidas activas del mismo checkout
-- (o carrito original), no solo la línea ancla. Evita P0001 en pedidos multi-partida.

create or replace function public.admin_anula_pedido_por_motolink (
  p_request_id uuid,
  p_motivo text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_checkout_id uuid;
  v_original_checkout_id uuid;
  v_ids uuid[];
  v_id uuid;
begin
  perform public._assert_administrador ();

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  select tr.checkout_group_id, tr.original_checkout_group_id
    into v_checkout_id, v_original_checkout_id
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update of tr;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  -- Sin vínculo de carrito: anulación de una sola partida (comportamiento previo).
  if v_checkout_id is null and v_original_checkout_id is null then
    perform public._admin_anula_pedido_por_motolink_interno (p_request_id, p_motivo);
    return;
  end if;

  -- Todas las partidas del mismo pedido (checkout o carrito original) aún anulables.
  select coalesce(
    array_agg(tr.id order by tr.created_at nulls last, tr.id),
    array[]::uuid[]
  )
    into v_ids
  from public.transaction_requests tr
  where (
      tr.id = p_request_id
      or (
        v_checkout_id is not null
        and (
          tr.checkout_group_id = v_checkout_id
          or tr.original_checkout_group_id = v_checkout_id
        )
      )
      or (
        v_original_checkout_id is not null
        and (
          tr.checkout_group_id = v_original_checkout_id
          or tr.original_checkout_group_id = v_original_checkout_id
        )
      )
    )
    and tr.status in (
      'aprobado_admin',
      'en_preparacion',
      'pedido_listo',
      'en_transito',
      'enviado'
    );

  if v_ids is null or cardinality(v_ids) = 0 then
    -- Delega el mensaje de estado al RPC interno sobre la línea pedida.
    perform public._admin_anula_pedido_por_motolink_interno (p_request_id, p_motivo);
    return;
  end if;

  if not (p_request_id = any (v_ids)) then
    raise exception
      'Solo se puede anular pedidos en curso (no pendientes de primera gestión, ni entregados ni ya cerrados)';
  end if;

  foreach v_id in array v_ids loop
    perform public._admin_anula_pedido_por_motolink_interno (v_id, p_motivo);
  end loop;
end;
$$;

comment on function public.admin_anula_pedido_por_motolink (uuid, text) is
  'Admin: anula la partida y el resto de partidas activas del mismo checkout/carrito.';

revoke all on function public.admin_anula_pedido_por_motolink (uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_anula_pedido_por_motolink (uuid, text)
  to authenticated;

notify pgrst, 'reload schema';
