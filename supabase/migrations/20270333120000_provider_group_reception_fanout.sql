-- Confirmación de recepción por partida: sincroniza hermanas del mismo
-- pedido × proveedor (checkout_group + importador_id). Sin cambio de esquema;
-- pedidos históricos con etapas contradictorias se conservan (solo lectura /
-- discrepancia en UI). El fan-out solo actualiza partidas aún confirmables.

create or replace function public.aliado_marca_pedido_entregado (p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado uuid;
  v_imp uuid;
  v_group uuid;
  v_n integer;
begin
  if auth.uid () is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  select tr.aliado_id,
         tr.importador_id,
         coalesce (tr.checkout_group_id, tr.original_checkout_group_id)
    into v_aliado, v_imp, v_group
  from public.transaction_requests tr
  where tr.id = p_request_id
  for update;

  if v_aliado is null or v_aliado is distinct from auth.uid () then
    raise exception 'No se puede confirmar la recepción (estado o permiso inválido).';
  end if;

  update public.transaction_requests tr
  set
    status = 'entregado',
    updated_at = now ()
  where tr.aliado_id = auth.uid ()
    and (
      tr.status in ('en_transito', 'enviado')
      or (
        tr.customer_delivery_mode = 'PICKUP'
        and tr.status = 'pedido_listo'
      )
    )
    and (
      tr.id = p_request_id
      or (
        v_group is not null
        and v_imp is not null
        and tr.importador_id = v_imp
        and (
          tr.checkout_group_id = v_group
          or tr.original_checkout_group_id = v_group
        )
      )
    );

  get diagnostics v_n = row_count;
  if v_n < 1 then
    raise exception 'No se puede confirmar la recepción (estado o permiso inválido).';
  end if;
  -- Cobro al minorista y pago al proveedor quedan intactos (hitos independientes).
end;
$$;

-- Asegura el mismo alcance en la ruta explícita por grupo (incluye original_checkout_group_id).
create or replace function public.aliado_marca_pedidos_entregados_importador_en_grupo (
  p_checkout_group_id uuid,
  p_importador_id uuid
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n integer;
begin
  if auth.uid () is null then
    raise exception 'No autenticado' using errcode = '42501';
  end if;

  update public.transaction_requests tr
  set
    status = 'entregado',
    updated_at = now ()
  where tr.importador_id = p_importador_id
    and tr.aliado_id = auth.uid ()
    and (
      tr.checkout_group_id = p_checkout_group_id
      or tr.original_checkout_group_id = p_checkout_group_id
    )
    and (
      tr.status in ('en_transito', 'enviado')
      or (
        tr.customer_delivery_mode = 'PICKUP'
        and tr.status = 'pedido_listo'
      )
    );

  get diagnostics v_n = row_count;
  if v_n < 1 then
    raise exception 'No se puede confirmar la recepción (estado o permiso inválido).';
  end if;
  return v_n;
end;
$$;

grant execute on function public.aliado_marca_pedido_entregado (uuid) to authenticated;
grant execute on function public.aliado_marca_pedidos_entregados_importador_en_grupo (uuid, uuid)
  to authenticated;
