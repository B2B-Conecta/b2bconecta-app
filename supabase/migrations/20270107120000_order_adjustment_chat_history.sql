-- La propuesta del pedido completo y la respuesta de la tienda quedan en el
-- chat del pedido, igual que el ajuste de una sola línea. El aviso existente
-- no cambia. Una propuesta ya pendiente se registra una sola vez.

create or replace function public.order_adjustment_proposal_chat_body(
  p_proposal_id uuid,
  p_note text,
  p_quote jsonb
)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select 'Propuesta de ajuste del pedido.' || E'\n' ||
    coalesce((
      select string_agg(
        format('• %s: %s → %s',
          coalesce(nullif(btrim(pr.name), ''), 'Producto'),
          tr.qty_adjustment_solicitada_snapshot,
          case
            when tr.qty_adjustment_offered = 0 then 'sin disponibilidad'
            else tr.qty_adjustment_offered::text || ' uds.'
          end),
        E'\n' order by pr.name)
      from public.transaction_requests tr
      left join public.products pr on pr.id = tr.product_id
      where tr.qty_adjustment_proposal_id = p_proposal_id
        and tr.qty_adjustment_offered is distinct from
          coalesce(tr.qty_adjustment_solicitada_snapshot, tr.cantidad)
    ) || E'\n', '') ||
    coalesce((
      select string_agg(
        format('• %s (%s): %s uds.',
          coalesce(nullif(btrim(x->>'name'), ''), 'Producto'),
          case when x->>'kind' = 'substitute' then 'sustitución' else 'complemento' end,
          x->>'qty'),
        E'\n' order by x->>'name')
      from jsonb_array_elements(coalesce(p_quote->'items', '[]'::jsonb)) x
    ) || E'\n', '') ||
    case
      when nullif(btrim(coalesce(p_note, '')), '') is null then ''
      else format(E'Nota: %s\n', btrim(p_note))
    end ||
    format('Subtotal de productos: %s %s',
      coalesce(p_quote->>'subtotal', '—'),
      case when exists (
        select 1 from public.transaction_requests t
        where t.qty_adjustment_proposal_id = p_proposal_id
          and t.metodo_pago_moneda = 'DIVISAS'
      ) then 'USD' else 'REF' end);
$$;

revoke all on function public.order_adjustment_proposal_chat_body(uuid, text, jsonb)
  from public, anon, authenticated;

create or replace function public.chat_history_for_catalog_adjustment()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_line public.transaction_requests%rowtype;
  v_body text;
begin
  if new.type is distinct from 'envio' or new.related_id is null then
    return new;
  end if;

  if new.title = 'Propuesta de ajuste del pedido' then
    select * into v_line
    from public.transaction_requests
    where id = new.related_id::uuid;
    if v_line.id is null
       or v_line.proposal_catalog_summary is null
       or v_line.qty_adjustment_proposal_id is null then
      return new;
    end if;
    v_body := public.order_adjustment_proposal_chat_body(
      v_line.qty_adjustment_proposal_id,
      v_line.qty_adjustment_note,
      v_line.proposal_catalog_summary
    );
    insert into public.transaction_request_messages (
      transaction_request_id, author_id, author_role, body
    ) values (
      v_line.id, v_line.importador_id, 'importador', v_body
    );
  elsif new.title in ('Propuesta aceptada', 'Propuesta rechazada') then
    select * into v_line
    from public.transaction_requests
    where id = new.related_id::uuid;
    if v_line.id is null or nullif(btrim(new.body), '') is null then
      return new;
    end if;
    insert into public.transaction_request_messages (
      transaction_request_id, author_id, author_role, body
    ) values (
      v_line.id, v_line.aliado_id, 'aliado', btrim(new.body)
    );
  end if;
  return new;
end;
$$;

drop trigger if exists chat_history_for_catalog_adjustment on public.notifications;
create trigger chat_history_for_catalog_adjustment
after insert on public.notifications
for each row
execute function public.chat_history_for_catalog_adjustment();

insert into public.transaction_request_messages (
  transaction_request_id, author_id, author_role, body
)
select tr.id,
  tr.importador_id,
  'importador',
  public.order_adjustment_proposal_chat_body(
    tr.qty_adjustment_proposal_id,
    tr.qty_adjustment_note,
    tr.proposal_catalog_summary)
from public.transaction_requests tr
where tr.qty_adjustment_status = 'pendiente_aliado'
  and tr.proposal_catalog_summary is not null
  and tr.qty_adjustment_proposal_id is not null
  and tr.id = (
    select t2.id
    from public.transaction_requests t2
    where t2.qty_adjustment_proposal_id = tr.qty_adjustment_proposal_id
    order by t2.id
    limit 1
  )
  and not exists (
    select 1
    from public.transaction_request_messages m
    where m.transaction_request_id in (
      select t3.id
      from public.transaction_requests t3
      where t3.qty_adjustment_proposal_id = tr.qty_adjustment_proposal_id
    )
      and m.body like 'Propuesta de ajuste del pedido.%'
  );
