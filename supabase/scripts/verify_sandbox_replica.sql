-- Read-only checks after an authorized DEV to sandbox data import.
do $verify$
declare r record;condition text;nonnull text;bad bigint;
begin
for r in
select k.oid,k.conname,k.conrelid,k.confrelid,k.conkey,k.confkey from pg_constraint k join pg_class c on c.oid=k.conrelid join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and k.contype='f'
loop
select string_agg(format('p.%I=c.%I',pa.attname,ca.attname),' and '),string_agg(format('c.%I is not null',ca.attname),' and ')
into condition,nonnull from unnest(r.conkey,r.confkey) keys(ca,pa)
join pg_attribute ca on ca.attrelid=r.conrelid and ca.attnum=keys.ca
join pg_attribute pa on pa.attrelid=r.confrelid and pa.attnum=keys.pa;
execute format('select count(*) from %s c where %s and not exists(select 1 from %s p where %s)',r.conrelid::regclass,nonnull,r.confrelid::regclass,condition) into bad;
if bad>0 then raise exception 'Orphan rows in %: %',r.conname,bad;end if;
end loop;
end;
$verify$;
select (select count(*) from public.products) products,(select count(*) from public.transaction_requests) orders,(select count(*) from public.profiles) profiles,(select count(*) from auth.users) auth_users,(select count(*) from auth.identities) identities,(select count(*) from public.device_push_tokens) device_tokens,(select count(*) from public.web_push_subscriptions) web_push_destinations;
