begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('direct-admin-media','direct-admin-media',false,52428800,
 array['image/jpeg','image/png','image/webp','video/mp4','video/quicktime']);

alter table public.direct_admin_messages add column media jsonb;

-- Use a guarded conversion: Storage evaluates policies across different buckets.
create function public.direct_media_thread(path text) returns uuid
language sql immutable set search_path='' as $$
 select case when split_part(path,'/',1) ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'
 then split_part(path,'/',1)::uuid end
$$;
create policy direct_media_upload on storage.objects for insert to authenticated
with check(bucket_id='direct-admin-media' and public.direct_admin_member(public.direct_media_thread(name))
 and split_part(name,'/',2)=auth.uid()::text and array_length(string_to_array(name,'/'),1)=4);
create policy direct_media_download on storage.objects for select to authenticated
using(bucket_id='direct-admin-media' and public.direct_admin_member(public.direct_media_thread(name))
 and (split_part(name,'/',2)=auth.uid()::text or exists(
 select 1 from public.direct_admin_messages m where m.thread_id=public.direct_media_thread(name)
 and m.media->>'path'=name)));

-- Preserve isolation even alongside permissive policies for other buckets.
create policy direct_media_read_boundary on storage.objects as restrictive for select to authenticated
using (bucket_id <> 'direct-admin-media' or (
 public.direct_admin_member(public.direct_media_thread(name))
 and (split_part(name,'/',2)=auth.uid()::text or exists(
   select 1 from public.direct_admin_messages m where m.thread_id=public.direct_media_thread(name)
   and m.media->>'path'=storage.objects.name))));
create policy direct_media_anon_boundary on storage.objects as restrictive for all to anon
using (bucket_id <> 'direct-admin-media') with check (bucket_id <> 'direct-admin-media');
create policy direct_media_insert_boundary on storage.objects as restrictive for insert to authenticated
with check (bucket_id <> 'direct-admin-media' or (
 public.direct_admin_member(public.direct_media_thread(name)) and split_part(name,'/',2)=auth.uid()::text
 and array_length(string_to_array(name,'/'),1)=4));
create policy direct_media_immutable on storage.objects as restrictive for update to authenticated
using (bucket_id <> 'direct-admin-media') with check (bucket_id <> 'direct-admin-media');
create policy direct_media_keep on storage.objects as restrictive for delete to authenticated
using (bucket_id <> 'direct-admin-media');

create function public.direct_admin_send_media(p_thread uuid,p_client uuid,p_body text,p_request uuid,p_file text)
returns bigint language plpgsql security definer set search_path='' as $$
declare
 path text;
 meta jsonb;
 mime text;
 kind text;
 n bigint;
 prior jsonb;
begin
 if not public.direct_admin_member(p_thread) then raise insufficient_privilege; end if;
 mime:=case p_file when 'foto.jpeg' then 'image/jpeg' when 'foto.jpg' then 'image/jpeg'
   when 'foto.png' then 'image/png' when 'foto.webp' then 'image/webp'
   when 'video.mp4' then 'video/mp4' when 'video.mov' then 'video/quicktime' end;
 if mime is null then raise exception 'Formato no permitido'; end if;
 kind:=split_part(mime,'/',1);
 path:=p_thread::text||'/'||auth.uid()::text||'/'||p_client::text||'/'||p_file;
 select metadata into meta from storage.objects where bucket_id='direct-admin-media' and name=path;
 if meta is null or meta->>'mimetype' is distinct from mime
 or coalesce((meta->>'size')::bigint,0) not between 1 and
 (case kind when 'image' then 8388608 else 52428800 end) then
   raise exception 'Archivo ausente o fuera de los límites'; end if;
 perform 1 from public.direct_admin_threads where id=p_thread for update;
 select media into prior from public.direct_admin_messages where thread_id=p_thread and sender_id=auth.uid() and client_id=p_client;
 if found and prior->>'path' is distinct from path then raise exception 'Envío ya utilizado'; end if;
 n:=public.direct_admin_send(p_thread,p_client,coalesce(nullif(trim(p_body),''),
   case kind when 'image' then 'Foto' else 'Video' end),p_request);
 update public.direct_admin_messages set media=jsonb_build_object('path',path,'mime',mime,'kind',kind,'name',p_file)
 where thread_id=p_thread and seq=n and media is null;
 return n;
end
$$;
revoke all on function public.direct_admin_send_media(uuid,uuid,text,uuid,text) from public,anon;
grant execute on function public.direct_admin_send_media(uuid,uuid,text,uuid,text) to authenticated;
commit;
