do $test$
declare
  k uuid := gen_random_uuid();
  original jsonb;
  incoming jsonb;
  result jsonb;
begin
  create temporary table attachment_guard_test(owner_id uuid, payload jsonb) on commit drop;
  create trigger attachment_test before update of payload on attachment_guard_test
    for each row execute function private.preserve_private_attachment_links();
  original := jsonb_build_object(
    'bills', jsonb_build_array(jsonb_build_object('id','b','tenantId','t','facilityId','p',
      'utilityEvidenceFileName','photo.jpg','utilityEvidencePath',k::text||'/meter/b/photo.jpg')),
    'tenancies', jsonb_build_array(jsonb_build_object('id','lease','tenantId','t','facilityId','p',
      'agreementFileName','lease.pdf','agreementStoragePath',k::text||'/lease/file.pdf')),
    'tenantRequests', '[{"id":"r","tenantId":"t","facilityId":"p","attachmentBase64":"YWJj","attachmentFileName":"test.png"}]'::jsonb
  );
  insert into attachment_guard_test values (k, original);
  incoming := '{"bills":[{"id":"b","tenantId":"t","facilityId":"p","water":25,"utilityEvidencePath":null}],
    "tenancies":[{"id":"lease","tenantId":"t","facilityId":"p"}],
    "tenantRequests":[{"id":"r","tenantId":"t","facilityId":"p","attachmentBase64":null}]}'::jsonb;
  update attachment_guard_test set payload=incoming returning payload into result;
  if result#>>'{bills,0,utilityEvidencePath}' is distinct from original#>>'{bills,0,utilityEvidencePath}'
    or result#>>'{bills,0,water}' is distinct from '25'
    or result#>>'{tenancies,0,agreementStoragePath}' is distinct from original#>>'{tenancies,0,agreementStoragePath}'
    or result#>>'{tenantRequests,0,attachmentBase64}' is distinct from 'YWJj'
    then raise exception 'Stale update lost an attachment or a bill change'; end if;
  update attachment_guard_test set payload=jsonb_set(incoming,'{tenancies,0,tenantId}','"other"')
    returning payload into result;
  if result#>>'{tenancies,0,agreementStoragePath}' is not null then
    raise exception 'Attachment transferred to another tenant';
  end if;
  update attachment_guard_test set payload='{"bills":[]}' returning payload into result;
  if result <> '{"bills":[]}'::jsonb then raise exception 'Removed record restored'; end if;
end $test$;
