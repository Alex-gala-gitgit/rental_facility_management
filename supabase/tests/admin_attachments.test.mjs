import test from 'node:test'
import assert from 'node:assert/strict'
import { webcrypto } from 'node:crypto'
import { canExportAttachments, collectAttachments, ownerAttachments, inlinePage } from '../functions/admin-console/attachments.mjs'

test('listing omits inline files until requested and preserves lease dates', async () => {
  globalThis.crypto ??= webcrypto
  const lease = {leaseStart:'2025-12-10',leaseEnd:'2026-10-10',agreementBytesBase64:'YWJj'}
  const list = () => collectAttachments('o',{tenancies:[lease]},[],[],[])
  const page = list()
  assert.equal(await inlinePage(page), null)
  assert.equal(page[0].leaseStart, lease.leaseStart)
  assert.equal(page[0].leaseEnd, lease.leaseEnd)
  assert.ok(!('bytes' in page[0]))
  assert.equal((await inlinePage(list(), page[0].inlineKey)).bytes, 'YWJj')
  assert.equal((await inlinePage([], page[0].inlineKey)).bytes, null)
})

test('pages private settlement files without repeating agreements', async () => {
  const client = {
    from(table) {
      return {
        select() { return this },
        eq(key, value) {
          assert.equal(key, 'owner_id')
          assert.equal(value, 'o')
          return this
        },
        order() { return this },
        maybeSingle() {
          return { data: { payload: { tenancies: [{ agreementStoragePath: 'o/a/lease.pdf' }] } } }
        },
        range() { return { data: [] } },
        limit(size) {
          assert.equal(table, 'move_out_settlements')
          const records = ['a','b','c'].map(record_key => ({ record_key, pdf_path: 'o/' + record_key + '.pdf' }))
          return {
            data: records.slice(0, size),
            gt(key, after) { return { data: records.filter(r => r[key] > after).slice(0, size) } },
          }
        },
      }
    },
    storage: { from: bucket => ({
      createSignedUrls: paths => ({ data: paths.map(path => ({ path, signedUrl: bucket + '/' + path })) }),
    }) },
  }
  const first = await ownerAttachments(client, 'o')
  assert.equal(first.next, 'b')
  assert.equal(first.files.length, 3)
  assert.equal(first.files[0].url, 'tenancy-agreements/o/a/lease.pdf')
  const last = await ownerAttachments(client, 'o', first.next)
  assert.equal(last.next, null)
  assert.deepEqual(last.files.map(f => f.url), ['move-out-settlements/o/c.pdf'])
})

test('only an active Diamond founder has export access', () => {
  const active = { membership_tier: 'diamond', subscription_status: 'active' }
  assert.equal(canExportAttachments(true, active), true)
  assert.equal(canExportAttachments(false, active), false)
  assert.equal(canExportAttachments(true, null), false)
  assert.equal(canExportAttachments(true, { ...active, membership_tier: 'premium' }), false)
  assert.equal(canExportAttachments(true, { ...active, subscription_status: 'expired' }), false)
})

test('owner snapshot joins portal invoices, payment history and settlement proof', () => {
  const ids = { facilityId: 'p', tenantId: 't' }
  const slip = { slip_name: 'proof.jpg', slip_path: 'o/slips/INV-B/file.jpg' }
  const files = collectAttachments('o', {
    users: [{id:'t',name:'Alex'}], facilities: [{id:'p',name:'Home'}],
    tenancies: [{...ids, active:false, agreementStoragePath:'o/lease/1.pdf'}],
    bills: [{...ids, id:'b', month:'2026-10-01'}],
  }, [{id:'INV-B',pdf_path:'o/invoices/INV-B.pdf', ...slip}],
  [{invoice_id:'INV-B', ...slip}, {invoice_id:'INV-B',slip_path:'o/slips/INV-B/old.jpg'}],
  [{facility_id:'p', tenant_id:'t', pdf_path:'o/s/1.pdf', payload:{
    moveOutDate:'2026-11-02', payslip:{name:'refund.png',bytes:'YWJj'}, bankAccountNumber:'secret'
  }}])
  assert.deepEqual(files.map(f => f.kind), ['agreement','invoice','payslip','payslip','settlement','settlement_proof'])
  assert.ok(files.every(f => f.tenant === 'Alex' && f.property === 'Home'))
  assert.equal(files[3].month, '2026-10-01')
  assert.equal(files[5].month, '2026-11-02')
  assert.equal(files[5].bytes, 'YWJj')
  assert.ok(!JSON.stringify(files).includes('secret'))
})

test('exports current meter photo and retains distinct published evidence', () => {
  const bill = { id: 'b', utilityEvidenceFileName: 'reading.jpg', utilityEvidencePath: 'o/meter/b/new.jpg' }
  const invoice = { id: 'INV-B', evidence_name: 'reading.jpg', evidence_path: 'o/meter/b/old.jpg' }
  const files = collectAttachments('o', { bills: [bill] }, [invoice], [], [])
  assert.deepEqual(files.map(f => f.path), [bill.utilityEvidencePath, invoice.evidence_path])
  invoice.evidence_path = bill.utilityEvidencePath
  assert.equal(collectAttachments('o', { bills: [bill] }, [invoice], [], []).length, 1)
})

test('untrusted references cannot sign outside the owner folder', () => {
  for (const path of ['other/s/a.pdf','o/../other/a.pdf','o/%2e%2e/a','o/%252f/a','o/a?x']) {
    const files = collectAttachments('o', {tenancies:[{agreementStoragePath:path}]}, [], [], [])
    assert.equal(files[0].path, undefined)
  }
})
