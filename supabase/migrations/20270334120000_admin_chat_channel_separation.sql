-- Separación de canales privados Admin ↔ Minorista / Mayorista en Centro de Mensajes:
-- 1) notifications.channel_audience: separa no leídos, marcado leído y deep-link por canal.
-- 2) order_message_attachment_puede_acceder: exige coincidencia de audience en adjuntos.
-- 3) fetch_order_chat_previews_by_audience: vista previa por (pedido, canal) respetando RLS.

alter table public.notifications
  add column if not exists channel_audience text;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'notifications_channel_audience_check'
  ) then
    alter table public.notifications
      add constraint notifications_channel_audience_check
      check (
        channel_audience is null
        or channel_audience in ('shared', 'admin_aliado', 'admin_importador')
      );
  end if;
end $$;

-- Backfill seguro de notificaciones existentes de mensajes de pedido y directos.
update public.notifications n
set channel_audience = case
  when tr.aliado_id = n.user_id then 'admin_aliado'
  when tr.importador_id = n.user_id then 'admin_importador'
  when lower(btrim(coalesce(n.title, ''))) = lower(btrim(coalesce(pa.business_name, '')))
    then 'admin_aliado'
  when lower(btrim(coalesce(n.title, ''))) = lower(btrim(coalesce(pi.business_name, '')))
    then 'admin_importador'
  else null
end
from public.transaction_requests tr
left join public.profiles pa on pa.id = tr.aliado_id
left join public.profiles pi on pi.id = tr.importador_id
where n.type = 'mensaje'
  and n.channel_audience is null
  and n.related_id = tr.id::text;

update public.notifications n
set channel_audience = case t.merchant_role
  when 'aliado' then 'admin_aliado'
  when 'importador' then 'admin_importador'
  else null
end
from public.direct_admin_threads t
where n.type = 'admin_directo'
  and n.channel_audience is null
  and n.related_id = t.id::text;

create or replace function public.mc_insert_notification_with_channel (
  p_user_id uuid,
  p_title text,
  p_body text,
  p_type text,
  p_related_id text,
  p_channel_audience text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_channel text;
begin
  if p_user_id is null then
    return;
  end if;
  if p_title is null or length(trim(p_title)) = 0 then
    return;
  end if;
  v_channel := nullif(btrim(coalesce(p_channel_audience, '')), '');
  if v_channel is not null and v_channel not in ('shared', 'admin_aliado', 'admin_importador') then
    v_channel := null;
  end if;
  perform set_config('row_security', 'off', true);
  insert into public.notifications (user_id, title, body, type, related_id, channel_audience)
  values (
    p_user_id,
    trim(p_title),
    coalesce(nullif(trim(p_body), ''), trim(p_title)),
    coalesce(nullif(trim(p_type), ''), 'pago'),
    nullif(trim(p_related_id), ''),
    v_channel
  );
end;
$$;

-- Trigger de mensajes de pedido: guarda channel_audience en cada notificación 'mensaje'.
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
  v_audience text;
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

  v_audience := coalesce(nullif(btrim(new.audience), ''), 'shared');
  v_preview := public.mc_message_preview(new.body, new.attachments);
  if v_product is not null then
    v_body := 'En el pedido de ' || v_product || ': ' || v_preview;
  else
    v_body := 'En tu pedido: ' || v_preview;
  end if;

  v_admin_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');

  if new.author_role = 'aliado' and v_imp is not null then
    v_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');
    if v_audience = 'shared' then
      perform public.mc_insert_notification_with_channel(
        v_imp, v_name, v_body, 'mensaje', new.transaction_request_id::text, 'shared'
      );
    elsif v_audience = 'admin_aliado' then
      for v_admin in
        select adm.id
        from public.profiles adm
        where adm.role = 'administrador'
          and adm.deactivated_at is null
          and adm.id is distinct from new.author_id
      loop
        perform public.mc_insert_notification_with_channel(
          v_admin, v_name, v_body, 'mensaje', new.transaction_request_id::text, 'admin_aliado'
        );
      end loop;
    end if;
  elsif new.author_role = 'importador' then
    v_name := coalesce(
      public.mc_actor_label_for_role(new.author_id, 'aliado'),
      'Almacén'
    );
    if v_audience = 'shared' then
      perform public.mc_insert_notification_with_channel(
        v_aliado, v_name, v_body, 'mensaje', new.transaction_request_id::text, 'shared'
      );
    elsif v_audience = 'admin_importador' then
      v_name := coalesce(public.mc_profile_label(new.author_id), 'Un usuario');
      for v_admin in
        select adm.id
        from public.profiles adm
        where adm.role = 'administrador'
          and adm.deactivated_at is null
          and adm.id is distinct from new.author_id
      loop
        perform public.mc_insert_notification_with_channel(
          v_admin, v_name, v_body, 'mensaje', new.transaction_request_id::text, 'admin_importador'
        );
      end loop;
    end if;
  elsif new.author_role = 'administrador' then
    if v_audience in ('shared', 'admin_aliado') then
      perform public.mc_insert_notification_with_channel(
        v_aliado, 'B2B Conecta', v_body, 'mensaje', new.transaction_request_id::text, v_audience
      );
    end if;
    if v_imp is not null and v_audience in ('shared', 'admin_importador') then
      perform public.mc_insert_notification_with_channel(
        v_imp, 'B2B Conecta', v_body, 'mensaje', new.transaction_request_id::text, v_audience
      );
    end if;
  end if;

  if new.author_role in ('aliado', 'importador')
     and v_status = 'entregado'
     and v_audience = 'shared' then
    for v_admin in
      select adm.id
      from public.profiles adm
      where adm.role = 'administrador'
        and adm.deactivated_at is null
        and adm.id is distinct from new.author_id
        and adm.id is distinct from v_aliado
        and adm.id is distinct from v_imp
    loop
      perform public.mc_insert_notification_with_channel(
        v_admin, v_admin_name, v_body, 'mensaje', new.transaction_request_id::text, 'shared'
      );
    end loop;
  end if;

  return new;
end;
$$;

-- Mensajes directos Admin ↔ contraparte: guardar channel_audience para deep-link de pastilla.
create or replace function public.direct_admin_send (
  p_thread uuid,
  p_client uuid,
  p_body text,
  p_request uuid default null::uuid
)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
 t public.direct_admin_threads;
 old_msg public.direct_admin_messages;
 n bigint;
 ref uuid;
 v_channel text;
begin
 if not public.direct_admin_member(p_thread) then raise insufficient_privilege; end if;
 select * into strict t from public.direct_admin_threads where id=p_thread for update;
 select * into old_msg from public.direct_admin_messages where thread_id=t.id
   and sender_id=auth.uid() and client_id=p_client;
 if found then
   if old_msg.body is distinct from trim(p_body) or old_msg.order_request_id is distinct from p_request then
     raise exception 'El identificador de envío ya se utilizó';
   end if;
   return old_msg.seq;
 end if;
 if p_request is not null then
   select coalesce(o.checkout_group_id,o.id) into ref from public.transaction_requests o
   where o.id=p_request and t.merchant_id=case t.merchant_role when 'aliado' then o.aliado_id else o.importador_id end;
   if not found then raise insufficient_privilege; end if;
 end if;
 n:=t.last_seq+1;
 insert into public.direct_admin_messages(thread_id,seq,sender_id,client_id,body,order_request_id,order_reference)
 values(t.id,n,auth.uid(),p_client,trim(p_body),p_request,ref);
 update public.direct_admin_threads set last_seq=n,updated_at=clock_timestamp() where id=t.id;
 v_channel := case t.merchant_role when 'aliado' then 'admin_aliado' else 'admin_importador' end;
 insert into public.notifications(user_id,title,body,type,related_id,channel_audience)
 values(case when auth.uid()=t.admin_id then t.merchant_id else t.admin_id end,
 'Mensaje privado','Tienes un mensaje privado en B2B Conecta.','admin_directo',t.id::text,v_channel);
 return n;
end
$$;

-- Aislamiento de adjuntos en Storage por audience del mensaje.
create or replace function public.order_message_attachment_puede_acceder (object_name text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_parts text[];
  v_order_id text;
  v_msg_id text;
  v_aliado uuid;
  v_imp uuid;
  v_is_admin boolean;
  v_audience text;
  v_obj_owner uuid;
begin
  if auth.uid() is null then
    return false;
  end if;

  v_parts := storage.foldername(object_name);
  v_order_id := v_parts[1];
  v_msg_id := v_parts[2];
  if v_order_id is null then
    return false;
  end if;

  select tr.aliado_id, tr.importador_id
    into v_aliado, v_imp
  from public.transaction_requests tr
  where tr.id::text = v_order_id;

  if v_aliado is null and v_imp is null then
    return false;
  end if;

  select exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.role = 'administrador'
      and p.deactivated_at is null
  ) into v_is_admin;

  if v_is_admin then
    return true;
  end if;

  if auth.uid() is distinct from v_aliado and auth.uid() is distinct from v_imp then
    return false;
  end if;

  -- Si ya existe el mensaje, restringir estrictamente por su audience.
  if v_msg_id is not null then
    select m.audience
      into v_audience
    from public.transaction_request_messages m
    where m.id::text = v_msg_id
      and m.transaction_request_id::text = v_order_id
    limit 1;

    if v_audience is not null then
      if auth.uid() = v_aliado then
        return v_audience in ('shared', 'admin_aliado');
      end if;
      if auth.uid() = v_imp then
        return v_audience in ('shared', 'admin_importador');
      end if;
      return false;
    end if;
  end if;

  -- Antes de insertar el mensaje (upload inicial): permitir al autor subir o leer su propio objeto.
  select o.owner
    into v_obj_owner
  from storage.objects o
  where o.bucket_id = 'order-message-attachments'
    and o.name = object_name
  limit 1;

  if v_obj_owner is null then
    return true;
  end if;
  return v_obj_owner = auth.uid();
end;
$$;

-- Vista previa más reciente por (transaction_request_id, audience), respetando RLS (SECURITY INVOKER).
create or replace function public.fetch_order_chat_previews_by_audience (
  p_request_ids uuid[]
)
returns table (
  id uuid,
  transaction_request_id uuid,
  author_id uuid,
  author_role text,
  body text,
  attachments jsonb,
  audience text,
  created_at timestamptz
)
language sql
stable
security invoker
set search_path = public
as $$
  select distinct on (m.transaction_request_id, m.audience)
    m.id,
    m.transaction_request_id,
    m.author_id,
    m.author_role,
    m.body,
    m.attachments,
    m.audience,
    m.created_at
  from public.transaction_request_messages m
  where m.transaction_request_id = any(p_request_ids)
  order by m.transaction_request_id, m.audience, m.created_at desc, m.id desc;
$$;

revoke all on function public.fetch_order_chat_previews_by_audience (uuid[]) from public;
grant execute on function public.fetch_order_chat_previews_by_audience (uuid[]) to authenticated;
