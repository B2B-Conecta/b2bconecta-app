begin;

-- Optional routing override, managed by operations. Otherwise route to platform owner.
create table public.direct_admin_assignments (
  merchant_id uuid primary key references public.profiles on delete cascade,
  admin_id uuid not null references public.profiles on delete cascade,
  check (merchant_id <> admin_id)
);
create table public.direct_admin_threads (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null references public.profiles,
  merchant_id uuid not null references public.profiles,
  merchant_role text not null check (merchant_role in ('aliado','importador')),
  last_seq bigint not null default 0,
  updated_at timestamptz not null default now(),
  unique(admin_id,merchant_id,merchant_role),
  check(admin_id <> merchant_id)
);
create index direct_admin_threads_merchant on public.direct_admin_threads(merchant_id,updated_at desc);
create table public.direct_admin_messages (
  thread_id uuid not null references public.direct_admin_threads on delete cascade,
  seq bigint not null,
  sender_id uuid not null references public.profiles,
  client_id uuid not null,
  body text not null check (length(trim(body)) between 1 and 4000),
  order_request_id uuid references public.transaction_requests on delete set null,
  order_reference uuid,
  created_at timestamptz not null default now(),
  primary key(thread_id,seq),
  unique(thread_id,sender_id,client_id)
);
create table public.direct_admin_reads (
  thread_id uuid not null references public.direct_admin_threads on delete cascade,
  user_id uuid not null references public.profiles,
  last_read_seq bigint not null,
  primary key(thread_id,user_id)
);
alter table public.direct_admin_assignments enable row level security;
alter table public.direct_admin_threads enable row level security;
alter table public.direct_admin_messages enable row level security;
alter table public.direct_admin_reads enable row level security;
revoke all on public.direct_admin_assignments, public.direct_admin_threads,
  public.direct_admin_messages, public.direct_admin_reads from public,anon,authenticated;
grant select on public.direct_admin_messages to authenticated;

create function public.direct_admin_member(p_thread uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.direct_admin_threads t
    join public.profiles a on a.id=t.admin_id
    join public.profiles m on m.id=t.merchant_id
    where t.id=p_thread and auth.uid() in (t.admin_id,t.merchant_id)
      and a.role='administrador' and a.deactivated_at is null
      and a.account_access_status is distinct from 'rejected'
      and m.role=t.merchant_role and m.account_access_status='active' and m.deactivated_at is null
  )
$$;
create policy participant_reads_messages on public.direct_admin_messages
  for select to authenticated using (public.direct_admin_member(thread_id));

create function public.direct_admin_open(p_merchant uuid default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  a uuid;
  m uuid;
  r text;
  result uuid;
begin
  if p_merchant is null then
    m := auth.uid();
    select coalesce((select admin_id from public.direct_admin_assignments where merchant_id=m),
                    (select id from public.profiles where is_owner)) into a;
  else
    a := auth.uid();
    m := p_merchant;
  end if;
  select role into r from public.profiles where id=m and deactivated_at is null
    and account_access_status='active' and role in ('importador','aliado');
  if r is null or not exists(select 1 from public.profiles where id=a and role='administrador'
    and deactivated_at is null and account_access_status is distinct from 'rejected') then
    raise exception 'Contacto privado no disponible' using errcode='42501';
  end if;
  insert into public.direct_admin_threads(admin_id,merchant_id,merchant_role) values(a,m,r)
    on conflict (admin_id,merchant_id,merchant_role) do nothing;
  select id into strict result from public.direct_admin_threads where admin_id=a and merchant_id=m and merchant_role=r;
  return result;
end
$$;

create function public.direct_admin_inbox(p_thread uuid default null, p_offset integer default 0)
returns table(id uuid, name text, role text, viewer_role text, unread bigint, last_body text, updated_at timestamptz)
language sql stable security definer set search_path = '' as $$
 select t.id, coalesce(nullif(p.business_name,''),'Cuenta B2B'), p.role, case when t.admin_id=auth.uid() then 'administrador' else t.merchant_role end,
   (select count(*) from public.direct_admin_messages x where x.thread_id=t.id
     and x.seq>coalesce(r.last_read_seq,0) and x.sender_id<>auth.uid()),
   last_msg.body, t.updated_at
 from public.direct_admin_threads t
 join public.profiles p on p.id=case when t.admin_id=auth.uid() then t.merchant_id else t.admin_id end
 left join public.direct_admin_reads r on r.thread_id=t.id and r.user_id=auth.uid()
 left join public.direct_admin_messages last_msg on last_msg.thread_id=t.id and last_msg.seq=t.last_seq
 where auth.uid() in (t.admin_id,t.merchant_id) and public.direct_admin_member(t.id)
   and ((p_thread is null and t.last_seq>0) or t.id=p_thread)
 order by t.updated_at desc,t.id limit 50 offset greatest(p_offset,0)
$$;

create function public.direct_admin_unread() returns bigint
language sql stable security definer set search_path = '' as $$
 select count(*) from public.direct_admin_threads t join public.direct_admin_messages m on m.thread_id=t.id
 left join public.direct_admin_reads r on r.thread_id=t.id and r.user_id=auth.uid()
 where auth.uid() in (t.admin_id,t.merchant_id) and public.direct_admin_member(t.id)
   and m.sender_id<>auth.uid() and m.seq>coalesce(r.last_read_seq,0)
$$;

create function public.direct_admin_send(p_thread uuid,p_client uuid,p_body text,p_request uuid default null)
returns bigint language plpgsql security definer set search_path = '' as $$
declare
 t public.direct_admin_threads;
 old_msg public.direct_admin_messages;
 n bigint;
 ref uuid;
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
 insert into public.notifications(user_id,title,body,type,related_id)
 values(case when auth.uid()=t.admin_id then t.merchant_id else t.admin_id end,
 'Mensaje privado','Tienes un mensaje privado en B2B Conecta.','admin_directo',t.id::text);
 return n;
end
$$;

create function public.direct_admin_read(p_thread uuid,p_seq bigint) returns void
language plpgsql security definer set search_path = '' as $$
begin
 if not public.direct_admin_member(p_thread) then raise insufficient_privilege; end if;
 if not exists(select 1 from public.direct_admin_messages where thread_id=p_thread and seq=p_seq)
 then raise exception 'Mensaje desconocido'; end if;
 insert into public.direct_admin_reads values(p_thread,auth.uid(),p_seq)
 on conflict(thread_id,user_id) do update set last_read_seq=greatest(direct_admin_reads.last_read_seq,excluded.last_read_seq);
 -- Lock against sends before clearing notices, so a newer message stays unread.
 perform 1 from public.direct_admin_threads where id=p_thread and last_seq=p_seq for update;
 if found then
   update public.notifications set is_read=true where user_id=auth.uid() and type='admin_directo'
     and related_id=p_thread::text and not is_read;
 end if;
end
$$;
revoke all on function public.direct_admin_member(uuid),public.direct_admin_open(uuid),
 public.direct_admin_inbox(uuid,integer),public.direct_admin_unread(),
 public.direct_admin_send(uuid,uuid,text,uuid),public.direct_admin_read(uuid,bigint) from public,anon;
grant execute on function public.direct_admin_member(uuid),public.direct_admin_open(uuid),
 public.direct_admin_inbox(uuid,integer),public.direct_admin_unread(),
 public.direct_admin_send(uuid,uuid,text,uuid),public.direct_admin_read(uuid,bigint) to authenticated;
do $$
begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') and not exists(
   select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public'
     and tablename='direct_admin_messages') then
   alter publication supabase_realtime add table public.direct_admin_messages;
 end if;
end $$;
commit;
