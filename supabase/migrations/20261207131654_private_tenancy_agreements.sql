insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'tenancy-agreements', 'tenancy-agreements', false, 10485760,
  array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/gif']
)
on conflict (id) do nothing;

create schema if not exists agreement_private;
grant usage on schema agreement_private to authenticated;

-- The owner snapshot is the source of truth. A tenant's editable snapshot
-- cannot grant access by adding another tenancy ID or attachment path.
create or replace function agreement_private.can_read_agreement(object_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.tenant_workspace_snapshots as assignment
    join public.workspace_snapshots as workspace
      on workspace.owner_id = assignment.owner_id
    cross join lateral jsonb_array_elements(workspace.payload->'tenancies') as tenancy
    cross join lateral jsonb_array_elements(workspace.payload->'users') as tenant
    where assignment.tenant_id = (select auth.uid())
      and assignment.owner_id::text = split_part(object_name, '/', 1)
      and tenancy->>'agreementStoragePath' = object_name
      and tenant->>'id' = tenancy->>'tenantId'
      and lower(tenant->>'email') = lower(assignment.tenant_email)
  );
$$;

revoke all on function agreement_private.can_read_agreement(text) from public;
grant execute on function agreement_private.can_read_agreement(text) to authenticated;

drop policy if exists "agreement owners upload files" on storage.objects;
create policy "agreement owners upload files"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'tenancy-agreements'
  and (storage.foldername(name))[1] = (select auth.uid())::text
  and exists (select 1 from public.profiles
    where id = (select auth.uid()) and role = 'owner')
);

drop policy if exists "agreement owners and assigned tenants read files" on storage.objects;
create policy "agreement owners and assigned tenants read files"
on storage.objects for select to authenticated
using (
  bucket_id = 'tenancy-agreements'
  and (
    (storage.foldername(name))[1] = (select auth.uid())::text
    or agreement_private.can_read_agreement(name)
  )
);
