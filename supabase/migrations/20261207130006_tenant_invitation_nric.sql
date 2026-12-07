alter table public.tenant_profile_invitations
  add column nric_document_set uuid;

-- Only the invitation Edge Function can access these objects. Keep client
-- access blocked even if a general Storage policy is added in future.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('tenant-nric', 'tenant-nric', false, 1572864, array['image/jpeg']);

create policy "block clients from tenant NRIC objects"
on storage.objects as restrictive
for all to anon, authenticated
using (bucket_id <> 'tenant-nric')
with check (bucket_id <> 'tenant-nric');
