export function canExportAttachments(founder, membership) {
  return founder === true && membership?.membership_tier === 'diamond' &&
    membership.subscription_status === 'active'
}

// Snapshot paths are user input. Only sign objects inside the selected owner's
// folder and the expected bucket. Reject encoded separators and dot segments.
function allowedPath(owner, path, prefix) {
  if (typeof path !== 'string' || !path.startsWith(owner + '/' + prefix)) return false
  try {
    return path.split('/').every(part => {
      const decoded = decodeURIComponent(part)
      return decoded && decoded !== '.' && decoded !== '..' &&
        !/[\\/%?#\x00-\x1f]/.test(decoded)
    })
  } catch {
    return false
  }
}

const rows = value => Array.isArray(value) ? value.filter(row => row && typeof row === 'object') : []

export function collectAttachments(owner, snapshot, invoices, attempts, settlements) {
  const facilities = new Map(rows(snapshot.facilities).map(f => [f.id, f.name]))
  const tenants = new Map(rows(snapshot.users).map(t => [t.id, t.name]))
  const bills = new Map(rows(snapshot.bills).map(b => ['INV-' + String(b.id).toUpperCase(), b]))
  const portal = new Map(invoices.map(i => [i.id, i]))
  const files = []
  const seen = new Set()
  const rent = 'rentflow-test-files'
  function location(row, fallback = {}) {
    return {
      propertyId: row.facilityId, tenantId: row.tenantId,
      property: facilities.get(row.facilityId) || fallback.property_name || row.facilityId,
      tenant: tenants.get(row.tenantId) || fallback.tenant_name || row.tenantId,
      month: row.month || fallback.period,
    }
  }
  function add(place, kind, name, path, bytes, prefix, bucket = rent) {
    if (!path && !bytes && !name) return
    const file = { ...place, kind, name: name || String(path || '').split('/').pop() || kind }
    if (allowedPath(owner, path, prefix)) {
      const key = bucket + '/' + path
      if (seen.has(key)) return
      seen.add(key)
      file.bucket = bucket
      file.path = path
    }
    if (typeof bytes === 'string' && bytes) file.bytes = bytes
    files.push(file)
  }
  for (const t of rows(snapshot.tenancies)) {
    add({ ...location(t), leaseStart: t.leaseStart, leaseEnd: t.lastActiveDate || t.leaseEnd,
      uploadedAt: t.agreementUploadedAt }, 'agreement', t.agreementFileName, t.agreementStoragePath,
      t.agreementBytesBase64, '', 'tenancy-agreements')
  }
  const invoiceLocation = id => location(bills.get(id) || { tenantId: portal.get(id)?.tenant_id }, portal.get(id))
  for (const id of new Set([...bills.keys(), ...portal.keys()])) {
    const b = bills.get(id) || {}
    const i = portal.get(id) || {}
    const place = invoiceLocation(id)
    add(place, 'invoice', b.invoicePdfFileName || (i.pdf_path && id + '.pdf'),
      i.pdf_path, b.invoicePdfBytesBase64, 'invoices/')
    add(place, 'payslip', i.slip_name || b.slipFileName, i.slip_path, b.slipBytesBase64, 'slips/')
    // A replacement can be saved before the owner republishes the invoice.
    const current = allowedPath(owner, b.utilityEvidencePath, 'meter/')
    add(place, 'meter', b.utilityEvidenceFileName || (i.evidence_path && i.evidence_name),
      current ? b.utilityEvidencePath : i.evidence_path, b.utilityEvidenceBytesBase64, 'meter/')
    if (current && i.evidence_path && i.evidence_path !== b.utilityEvidencePath) {
      add(place, 'meter', i.evidence_name, i.evidence_path, null, 'meter/')
    }
  }
  for (const a of attempts) {
    add(invoiceLocation(a.invoice_id), 'payslip', a.slip_name, a.slip_path, null, 'slips/')
  }
  for (const h of rows(snapshot.paymentReviewHistory)) {
    if (h.slipPath || h.slipBytesBase64) {
      add(invoiceLocation('INV-' + String(h.billId).toUpperCase()), 'payslip',
        h.slipFileName, h.slipPath, h.slipBytesBase64, 'slips/')
    }
  }
  for (const s of settlements) {
    const p = s.payload || {}
    const place = location({ facilityId: s.facility_id, tenantId: s.tenant_id, month: p.moveOutDate },
      { property_name: p.propertyName, tenant_name: p.tenantName })
    add(place, 'settlement', 'move-out-settlement.pdf', s.pdf_path, null, '', 'move-out-settlements')
    if (p.payslip) add(place, 'settlement_proof', p.payslip.name, null, p.payslip.bytes)
    if (p.meter) add(place, 'meter', p.meter.name, null, p.meter.bytes)
  }
  for (const r of rows(snapshot.tenantRequests)) {
    const place = location({ ...r, month: r.requestedMoveOutDate || r.createdAt })
    add(place, 'request', r.attachmentFileName, null, r.attachmentBase64)
    if (r.moveOutInvoiceBase64) add(place, 'settlement', r.moveOutInvoiceFileName, null, r.moveOutInvoiceBase64)
  }
  return files
}

// A short-lived page can change between requests. Match inline content by
// digest so a reordered page never supplies another tenant's file.
export async function inlinePage(files, requested) {
  for (const file of files) {
    if (!file.bytes) continue
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(file.bytes))
    const key = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('')
    if (key === requested) return { bytes: file.bytes }
    file.inlineKey = key
    delete file.bytes
  }
  return requested ? { bytes: null } : null
}

export async function ownerAttachments(client, owner, after = null, options = {}) {
  const { data, error } = await client.from('workspace_snapshots').select('payload')
    .eq('owner_id', owner).maybeSingle()
  if (error) throw error
  async function read(table, columns, order = 'id', size = 500) {
    const result = []
    for (;;) {
      const { data, error } = await client.from(table).select(columns).eq('owner_id', owner)
        .order(order).range(result.length, result.length + size - 1)
      if (error) throw error
      result.push(...data)
      if (data.length < size) return result
    }
  }
  // Settlement payloads include base64 photos. Keep only a small page in memory.
  let query = client.from('move_out_settlements')
    .select('record_key,facility_id,tenant_id,pdf_path,payload')
    .eq('owner_id', owner).order('record_key').limit(2)
  if (after !== null) query = query.gt('record_key', after)
  const { data: settlements, error: settlementError } = await query
  if (settlementError) throw settlementError
  const snapshot = data?.payload || {}
  const files = after === null
    ? collectAttachments(owner, snapshot,
      await read('rentflow_test_invoices', 'id,tenant_id,tenant_name,property_name,period,pdf_path,slip_name,slip_path,evidence_name,evidence_path'),
      await read('rentflow_payment_attempts', 'id,invoice_id,slip_name,slip_path'), settlements)
    : collectAttachments(owner, { users: snapshot.users, facilities: snapshot.facilities }, [], [], settlements)
  if (options.metadataOnly || options.inlineKey) {
    const inline = await inlinePage(files, options.inlineKey)
    if (inline) return inline
  }
  for (const bucket of new Set(files.map(file => file.bucket).filter(Boolean))) {
    const group = files.filter(file => file.bucket === bucket)
    for (let offset = 0; offset < group.length; offset += 100) {
      const batch = group.slice(offset, offset + 100)
      const { data, error } = await client.storage.from(bucket)
        .createSignedUrls(batch.map(file => file.path), 600)
      if (error) throw error
      const urls = new Map(data.map(item => [item.path, item.signedUrl]))
      for (const file of batch) {
        file.url = urls.get(file.path)
        delete file.path
        delete file.bucket
      }
    }
  }
  return { files, next: settlements.length === 2 ? settlements[1].record_key : null }
}
