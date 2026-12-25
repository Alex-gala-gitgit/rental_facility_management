-- A device can post an older workspace after another device uploads a file.
-- Only retain links for the same owner, property, tenant and record.
create or replace function private.preserve_private_attachment_links()
returns trigger language plpgsql security invoker set search_path = ''
as $$
declare
  spec record;
  item record;
  old_path text;
  new_path text;
  saved jsonb;
begin
  if new.owner_id is distinct from old.owner_id then return new; end if;
  for spec in select * from (values
    ('bills', 'utilityEvidencePath', 'utilityEvidenceFileName', 'rentflow-test-files'),
    ('tenancies', 'agreementStoragePath', 'agreementFileName', 'tenancy-agreements'),
    ('tenantRequests', 'attachmentBase64', 'attachmentFileName', null)
  ) as fields(section, ref, filename, bucket)
  loop
    if jsonb_typeof(old.payload->spec.section) is distinct from 'array'
       or jsonb_typeof(new.payload->spec.section) is distinct from 'array'
       or old.payload->spec.section = new.payload->spec.section then
      continue;
    end if;
    for item in
      select prior.j as prev, incoming.j as curr, incoming.n-1 as idx
      from jsonb_array_elements(old.payload->spec.section) prior(j)
      join jsonb_array_elements(new.payload->spec.section) with ordinality incoming(j,n)
        on prior.j->>'id' = incoming.j->>'id'
       and prior.j->>'tenantId' = incoming.j->>'tenantId'
       and prior.j->>'facilityId' = incoming.j->>'facilityId'
      where nullif(prior.j->>spec.ref, '') is not null
        and prior.j->>spec.ref is distinct from incoming.j->>spec.ref
    loop
      old_path := item.prev->>spec.ref;
      new_path := nullif(item.curr->>spec.ref, '');
      if spec.bucket is null then
        if new_path is not null then continue; end if;
      else
        if split_part(old_path, '/', 1) <> new.owner_id::text then continue; end if;
        -- Only compare storage versions when two different links compete.
        if new_path is not null and exists (
          select 1 from storage.objects candidate
          left join storage.objects existing
            on existing.bucket_id = spec.bucket and existing.name = old_path
          where candidate.bucket_id = spec.bucket and candidate.name = new_path
            and split_part(candidate.name, '/', 1) = new.owner_id::text
            and (existing.id is null or candidate.created_at >= existing.created_at)
        ) then continue; end if;
      end if;
      saved := jsonb_build_object(spec.ref, old_path, spec.filename, item.prev->spec.filename);
      if spec.section = 'tenancies' then
        saved := saved || jsonb_build_object('agreementUploadedAt', item.prev->'agreementUploadedAt');
      elsif spec.section = 'tenantRequests' then
        saved := saved || jsonb_build_object('attachmentSizeBytes', item.prev->'attachmentSizeBytes');
      end if;
      new.payload := jsonb_set(new.payload, array[spec.section, item.idx::text], item.curr || saved);
    end loop;
  end loop;
  return new;
end;
$$;
revoke execute on function private.preserve_private_attachment_links() from public, anon, authenticated;
create trigger preserve_private_attachment_links
before update of payload on public.workspace_snapshots
for each row execute function private.preserve_private_attachment_links();
