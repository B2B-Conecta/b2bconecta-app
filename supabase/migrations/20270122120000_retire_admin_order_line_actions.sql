-- Retira el borrado definitivo de pedidos y la anulación de partidas desde Admin.
-- Las anulaciones previas y su auditoría siguen en las tablas existentes.
drop function if exists public.admin_delete_pedido (uuid, boolean);
drop function if exists public.admin_delete_pedido (uuid, boolean, text);

alter function public.admin_anula_pedido_por_motolink (uuid, text)
  rename to _admin_anula_pedido_por_motolink_interno;

revoke all on function public._admin_anula_pedido_por_motolink_interno (uuid, text)
  from public, anon, authenticated, service_role;

create function public.admin_anula_pedido_por_motolink (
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
begin
  perform public._assert_administrador ();

  if p_request_id is null then
    raise exception 'Pedido inválido';
  end if;

  select checkout_group_id, original_checkout_group_id
    into v_checkout_id, v_original_checkout_id
  from public.transaction_requests
  where id = p_request_id
  for update;

  if not found then
    raise exception 'Pedido no encontrado';
  end if;

  if (v_checkout_id is not null or v_original_checkout_id is not null)
     and exists (
       select 1
       from public.transaction_requests tr
       where tr.id <> p_request_id
         and (
           tr.checkout_group_id in (v_checkout_id, v_original_checkout_id)
           or tr.original_checkout_group_id in (v_checkout_id, v_original_checkout_id)
         )
     ) then
    raise exception 'Los pedidos con varias partidas no admiten anulación individual.';
  end if;

  perform public._admin_anula_pedido_por_motolink_interno (p_request_id, p_motivo);
end;
$$;

revoke all on function public.admin_anula_pedido_por_motolink (uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_anula_pedido_por_motolink (uuid, text)
  to authenticated;

notify pgrst, 'reload schema';
