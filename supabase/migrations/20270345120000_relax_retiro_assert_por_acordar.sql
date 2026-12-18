-- Relaja mc_assert_pedido_retiro_autorizado: «Por acordar» / sin condición ya no
-- bloquea el paso a en_transito (UI de condición retirada del flujo activo).
-- Conserva: reserva vigente + acuerdo histórico «Antes del retiro» sin pago.

create or replace function public.mc_assert_pedido_retiro_autorizado (p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cond text;
  v_pago_at timestamptz;
begin
  select
    nullif (btrim (coalesce (tr.proveedor_pago_condicion, '')), ''),
    tr.proveedor_pago_confirmado_at
  into v_cond, v_pago_at
  from public.transaction_requests tr
  where tr.id = p_request_id;

  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  -- Reserva vencida (si hubo registro).
  perform public.mc_assert_pedido_reserva_vigente (p_request_id);

  -- Sin condición o «Por acordar»: no bloquea (no convierte el pago en prepago).
  if v_cond is null or v_cond = 'por_acordar' then
    return;
  end if;

  -- Acuerdo histórico «Antes del retiro»: exige pago al proveedor confirmado.
  if v_cond = 'antes_del_retiro' then
    if v_pago_at is null then
      raise exception
        'Condición histórica «Antes del retiro»: confirme el pago al proveedor antes de autorizar el retiro.'
        using errcode = 'P0001';
    end if;
    return;
  end if;

  -- «Después de la entrega» (e hitos incompletos): no bloquea el tránsito.
  if v_cond = 'despues_de_entrega' then
    return;
  end if;

  raise exception 'Condición de pago al proveedor no reconocida.';
end;
$$;

revoke all on function public.mc_assert_pedido_retiro_autorizado (uuid) from public;
grant execute on function public.mc_assert_pedido_retiro_autorizado (uuid) to authenticated;

comment on function public.mc_assert_pedido_retiro_autorizado (uuid) is
  'Antes de en_transito: reserva vigente; solo bloquea acuerdo histórico Antes del retiro sin pago. Por acordar no bloquea.';

notify pgrst, 'reload schema';
