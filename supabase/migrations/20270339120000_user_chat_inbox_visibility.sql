-- Visibilidad por usuario en el Centro de Mensajes B2B («Quitar de mi bandeja» / «Restaurar conversación»).
-- Conserva intactos historial, adjuntos, acuerdos y visibilidad de la contraparte.
-- Al llegar un mensaje nuevo, el hilo vuelve a mostrarse automáticamente en la bandeja del destinatario.

create table if not exists public.user_chat_inbox_visibility (
  user_id uuid not null references public.profiles (id) on delete cascade,
  thread_kind text not null
    check (thread_kind in ('direct_admin', 'order', 'consultation')),
  thread_key text not null
    check (length(btrim(thread_key)) > 0 and length(thread_key) <= 240),
  hidden_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (user_id, thread_kind, thread_key)
);

create index if not exists user_chat_inbox_visibility_user_kind_idx
  on public.user_chat_inbox_visibility (user_id, thread_kind);

alter table public.user_chat_inbox_visibility enable row level security;

revoke all on public.user_chat_inbox_visibility from public, anon;
grant select, insert, update, delete on public.user_chat_inbox_visibility to authenticated;

drop policy if exists user_chat_inbox_visibility_select_own on public.user_chat_inbox_visibility;
create policy user_chat_inbox_visibility_select_own
  on public.user_chat_inbox_visibility
  for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists user_chat_inbox_visibility_insert_own on public.user_chat_inbox_visibility;
create policy user_chat_inbox_visibility_insert_own
  on public.user_chat_inbox_visibility
  for insert
  to authenticated
  with check (user_id = auth.uid());

drop policy if exists user_chat_inbox_visibility_update_own on public.user_chat_inbox_visibility;
create policy user_chat_inbox_visibility_update_own
  on public.user_chat_inbox_visibility
  for update
  to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists user_chat_inbox_visibility_delete_own on public.user_chat_inbox_visibility;
create policy user_chat_inbox_visibility_delete_own
  on public.user_chat_inbox_visibility
  for delete
  to authenticated
  using (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- 1) Chat directo Admin ↔ contraparte: reaparece en la bandeja del destinatario
-- ---------------------------------------------------------------------------
create or replace function public.mc_unhide_direct_admin_chat_on_message ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recipient uuid;
begin
  perform set_config('row_security', 'off', true);

  select case
    when new.sender_id = t.admin_id then t.merchant_id
    else t.admin_id
  end
    into v_recipient
  from public.direct_admin_threads t
  where t.id = new.thread_id;

  if v_recipient is not null then
    delete from public.user_chat_inbox_visibility
    where user_id = v_recipient
      and thread_kind = 'direct_admin'
      and thread_key = new.thread_id::text;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_unhide_direct_admin_chat_on_message on public.direct_admin_messages;
create trigger trg_unhide_direct_admin_chat_on_message
  after insert on public.direct_admin_messages
  for each row
  execute function public.mc_unhide_direct_admin_chat_on_message ();

-- ---------------------------------------------------------------------------
-- 2) Hilos privados de pedidos: reaparece en la bandeja del destinatario exacto
--    (incluye contraparte exacta cuando el pedido tiene múltiples proveedores)
-- ---------------------------------------------------------------------------
create or replace function public.mc_unhide_order_chat_on_message ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_aliado uuid;
  v_imp uuid;
  v_status text;
  v_order_key text;
  v_audience text;
begin
  perform set_config('row_security', 'off', true);

  select
    tr.aliado_id,
    tr.importador_id,
    tr.status,
    coalesce(tr.checkout_group_id, tr.original_checkout_group_id, tr.id)::text
    into v_aliado, v_imp, v_status, v_order_key
  from public.transaction_requests tr
  where tr.id = new.transaction_request_id;

  if v_order_key is null then
    return new;
  end if;

  v_audience := coalesce(nullif(btrim(new.audience), ''), 'shared');

  if new.author_role = 'aliado' then
    if v_audience = 'admin_aliado' and v_aliado is not null then
      delete from public.user_chat_inbox_visibility v
      using public.profiles adm
      where v.user_id = adm.id
        and adm.role = 'administrador'
        and adm.deactivated_at is null
        and adm.id is distinct from new.author_id
        and v.thread_kind = 'order'
        and v.thread_key = v_order_key || '|admin_aliado|' || v_aliado::text;
    elsif v_audience = 'shared' and v_imp is not null then
      delete from public.user_chat_inbox_visibility
      where user_id = v_imp
        and thread_kind = 'order'
        and thread_key = v_order_key || '|importador|' || v_imp::text;
    end if;
  elsif new.author_role = 'importador' then
    if v_audience = 'admin_importador' and v_imp is not null then
      delete from public.user_chat_inbox_visibility v
      using public.profiles adm
      where v.user_id = adm.id
        and adm.role = 'administrador'
        and adm.deactivated_at is null
        and adm.id is distinct from new.author_id
        and v.thread_kind = 'order'
        and v.thread_key = v_order_key || '|admin_importador|' || v_imp::text;
    elsif v_audience = 'shared' and v_aliado is not null and v_imp is not null then
      delete from public.user_chat_inbox_visibility
      where user_id = v_aliado
        and thread_kind = 'order'
        and thread_key = v_order_key || '|aliado|' || v_imp::text;
    end if;
  elsif new.author_role = 'administrador' then
    if v_aliado is not null and v_imp is not null and v_audience in ('shared', 'admin_aliado') then
      delete from public.user_chat_inbox_visibility
      where user_id = v_aliado
        and thread_kind = 'order'
        and thread_key = v_order_key || '|aliado|' || v_imp::text;
    end if;
    if v_imp is not null and v_audience in ('shared', 'admin_importador') then
      delete from public.user_chat_inbox_visibility
      where user_id = v_imp
        and thread_kind = 'order'
        and thread_key = v_order_key || '|importador|' || v_imp::text;
    end if;
  end if;

  if new.author_role in ('aliado', 'importador')
     and v_status = 'entregado'
     and v_audience = 'shared' then
    delete from public.user_chat_inbox_visibility v
    using public.profiles adm
    where v.user_id = adm.id
      and adm.role = 'administrador'
      and adm.deactivated_at is null
      and adm.id is distinct from new.author_id
      and adm.id is distinct from v_aliado
      and adm.id is distinct from v_imp
      and v.thread_kind = 'order'
      and v.thread_key in (
        v_order_key || '|admin_aliado|' || coalesce(v_aliado::text, ''),
        v_order_key || '|admin_importador|' || coalesce(v_imp::text, '')
      );
  end if;

  return new;
end;
$$;

drop trigger if exists trg_unhide_order_chat_on_message on public.transaction_request_messages;
create trigger trg_unhide_order_chat_on_message
  after insert on public.transaction_request_messages
  for each row
  execute function public.mc_unhide_order_chat_on_message ();

-- ---------------------------------------------------------------------------
-- 3) Consultas de catálogo: reaparece en la bandeja del destinatario
-- ---------------------------------------------------------------------------
create or replace function public.mc_unhide_store_supplier_chat_on_message ()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_recipient uuid;
begin
  perform set_config('row_security', 'off', true);

  select case
    when new.author_id = t.aliado_id then t.importador_id
    else t.aliado_id
  end
    into v_recipient
  from public.store_supplier_threads t
  where t.id = new.thread_id;

  if v_recipient is not null then
    delete from public.user_chat_inbox_visibility
    where user_id = v_recipient
      and thread_kind = 'consultation'
      and thread_key = new.thread_id::text;
  end if;

  return new;
end;
$$;

drop trigger if exists trg_unhide_store_supplier_chat_on_message on public.store_supplier_messages;
create trigger trg_unhide_store_supplier_chat_on_message
  after insert on public.store_supplier_messages
  for each row
  execute function public.mc_unhide_store_supplier_chat_on_message ();
