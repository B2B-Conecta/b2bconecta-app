-- Importadores conservan acceso a sus propios archivos, pero no al
-- expediente de otra cuenta, ni siquiera si existe un pedido o KYC aprobado.
create policy profile_documents_hide_from_other_importers
  on public.profile_documents
  as restrictive
  for select
  to authenticated
  using (
    profile_id = (select auth.uid())
    or not exists (
      select 1
      from public.profiles p
      where p.id = (select auth.uid()) and p.role = 'importador'
    )
  );

create policy profile_documents_storage_hide_from_other_importers
  on storage.objects
  as restrictive
  for select
  to authenticated
  using (
    bucket_id <> 'profile-documents'
    or (storage.foldername(name))[1] = (select auth.uid())::text
    or not exists (
      select 1
      from public.profiles p
      where p.id = (select auth.uid()) and p.role = 'importador'
    )
  );
