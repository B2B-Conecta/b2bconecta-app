-- Determina qué notificaciones de un administrador siguen vinculadas a una tarea
-- pendiente con estado real persistido en BD (vista «Requieren acción»).
-- Leer la notificación (is_read = true) no la retira; resolver la tarea en su módulo sí.

create or replace function public.admin_pending_action_notification_ids (
  p_notification_ids uuid[]
)
returns uuid[]
language plpgsql
stable
security definer
set search_path = public
as $$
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
  )
  select coalesce(array_agg(c.id), '{}'::uuid[])
    into v_result
  from candidates c
  where c.rel_uuid is not null
    and (
      -- 1) KYC / cuentas pendientes de revisión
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
      -- 2) Tickets de soporte abiertos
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
      -- 3) Incidencias de pedido sin resolver
      or (
        c.ntype = 'incidencia_pedido'
        and exists (
          select 1
          from public.order_admin_incidents inc
          where inc.transaction_request_id = c.rel_uuid
            and inc.resolved_at is null
            and lower(btrim(coalesce(inc.status, ''))) not in ('resuelta', 'cerrada', 'resolved')
        )
      )
      -- 4) Factura de proveedor recibida pendiente de revisión / liberación B2B
      or (
        c.ntype = 'factura_proveedor_recibida'
        and exists (
          select 1
          from public.transaction_requests tr
          where tr.id = c.rel_uuid
            and tr.status not in ('entregado', 'rechazado')
            and nullif(btrim(coalesce(tr.proveedor_factura_storage_path, '')), '') is not null
            and tr.proveedor_factura_revisada_at is null
            and tr.factura_b2b_liberada_at is null
        )
      )
      -- 5) Comprobantes de pago o flete pendientes de revisión
      or (
        c.ntype = 'pago'
        and exists (
          select 1
          from public.transaction_requests tr
          where tr.id = c.rel_uuid
            and tr.status <> 'rechazado'
            and (
              lower(btrim(coalesce(tr.pago_estado_revision, ''))) = 'pendiente'
              or lower(btrim(coalesce(tr.flete_pago_estado_revision, ''))) = 'pendiente'
            )
        )
      )
      -- 6) Diferencia reportada en pago al proveedor aún sin confirmar
      or (
        c.ntype = 'pago_proveedor_diferencia'
        and exists (
          select 1
          from public.transaction_requests tr
          where tr.id = c.rel_uuid
            and tr.status <> 'rechazado'
            and lower(btrim(coalesce(tr.proveedor_pago_revision_estado, ''))) = 'rechazado'
            and tr.proveedor_pago_confirmado_at is null
        )
      )
      -- 7) Respuesta de reserva rechazada por proveedor en pedido activo
      or (
        c.ntype = 'reserva_respuesta'
        and exists (
          select 1
          from public.transaction_requests tr
          where tr.id = c.rel_uuid
            and tr.status not in ('entregado', 'rechazado')
            and lower(btrim(coalesce(tr.reserva_propuesta_estado, ''))) = 'rechazada'
        )
      )
      -- 8) Pedidos en estado inicial pendiente de gestión / validación Admin
      or (
        c.ntype in ('supervision', 'validacion')
        and exists (
          select 1
          from public.transaction_requests tr
          where tr.id = c.rel_uuid
            and tr.status = 'pendiente'
        )
      )
    );

  return coalesce(v_result, '{}'::uuid[]);
end;
$$;

revoke all on function public.admin_pending_action_notification_ids (uuid[]) from public;
grant execute on function public.admin_pending_action_notification_ids (uuid[]) to authenticated;

comment on function public.admin_pending_action_notification_ids (uuid[]) is
  'Devuelve los IDs de notificaciones del administrador autenticado cuya tarea vinculada sigue pendiente en BD.';
