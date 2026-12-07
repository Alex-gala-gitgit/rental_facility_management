// Run with: deno test --node-modules-dir=none --no-lock --allow-env supabase/tests/tenant_nric_edge_test.ts
Deno.test('NRIC submission requires both images and review is owner-scoped', async () => {
  const originalServe = Deno.serve
  const originalFetch = globalThis.fetch
  const environment = {
    SUPABASE_URL: 'https://tenant-nric-test.example',
    SUPABASE_ANON_KEY: 'test-public-key',
    SUPABASE_SERVICE_ROLE_KEY: 'test-server-key',
  }
  const previousEnvironment = Object.fromEntries(
    Object.keys(environment).map((name) => [name, Deno.env.get(name)]),
  )
  type Handler = (request: Request) => Response | Promise<Response>
  let handler: Handler | undefined
  let storageReads = 0
  const uploaded: string[] = []
  let savedDraft: Record<string, unknown> | undefined
  let caller = 'owner'
  const invitation = {
    id: 'invitation',
    owner_id: 'owner',
    tenant_id: 'tenant',
    tenant_email: 'test@example.com',
    expires_at: '2100-01-01T00:00:00Z',
    updated_at: '2026-12-01T00:00:00Z',
    status: 'pending',
    nric_document_set: 'registered-set',
  }
  // Small standalone JPEG header and scan markers for request validation.
  const jpeg = Uint8Array.of(
    255, 216, 255, 192, 0, 11, 8, 0, 1, 0, 1, 1, 1, 17, 0,
    255, 218, 0, 8, 1, 1, 0, 0, 63, 0, 1, 255, 217,
  )
  const encoded = btoa(String.fromCharCode(...jpeg))
  const draft = {
    fullName: 'Test Tenant', email: 'test@example.com', phoneNumber: '0123456789',
    addressLine1: '10 Test Street', state: 'Kuala Lumpur', city: 'Kuala Lumpur',
    postcode: '50450', dateOfBirth: '2000-01-01', sex: 'Female',
  }

  try {
    for (const [name, value] of Object.entries(environment)) Deno.env.set(name, value)
    Deno.serve = ((callback: Handler) => { handler = callback }) as typeof Deno.serve
    globalThis.fetch = async (input, init) => {
      const request = new Request(input, init)
      const url = new URL(request.url)
      const path = url.pathname
      if (path === '/auth/v1/user') return Promise.resolve(Response.json({ id: caller }))
      if (path === '/rest/v1/profiles') {
        if (url.searchParams.has('email')) return Response.json(null)
        return Promise.resolve(Response.json({ role: caller === 'tenant' ? 'tenant' : 'owner' }))
      }
      if (path === '/auth/v1/admin/users' && request.method === 'POST') {
        return Response.json({ id: 'new-tenant' })
      }
      if (path === '/rest/v1/tenant_workspace_snapshots') {
        return request.method === 'POST'
          ? new Response(null, { status: 201 })
          : Response.json(null)
      }
      if (path === '/rest/v1/workspace_snapshots') {
        if (request.method === 'PATCH') return new Response(null, { status: 204 })
        const assigned = url.searchParams.get('owner_id') === 'eq.owner'
        return Promise.resolve(Response.json({
          payload: {
            tenancies: assigned ? [{ id: 'tenancy', tenantId: 'tenant' }] : [],
            users: assigned ? [{ id: 'tenant', role: 'tenant' }] : [],
          },
        }))
      }
      if (path === '/rest/v1/tenant_profile_invitations') {
        if (request.method === 'PATCH') {
          const update = await request.json()
          savedDraft = update.draft
          if (!uploaded.every((object) => object.includes(`/${update.nric_document_set}/`))) {
            throw new Error('Images and invitation refer to different document sets')
          }
          return Response.json({ ...invitation, ...update })
        }
        return Promise.resolve(Response.json(invitation))
      }
      if (path === '/rest/v1/api_request_logs' || path === '/rest/v1/owner_notifications') {
        return new Response(null, { status: 201 })
      }
      if (path.startsWith('/storage/v1/object/tenant-nric') && request.method === 'POST') {
        uploaded.push(path)
        return Response.json({ Key: path })
      }
      if (path === '/storage/v1/object/tenant-nric' && request.method === 'DELETE') {
        return Response.json([])
      }
      if (path === '/storage/v1/object/tenant-nric/invitation/registered-set/front.jpg' ||
          path === '/storage/v1/object/authenticated/tenant-nric/invitation/registered-set/front.jpg') {
        storageReads++
        return Promise.resolve(new Response(jpeg, { headers: { 'Content-Type': 'image/jpeg' } }))
      }
      throw new Error(`Unexpected upstream request: ${path}`)
    }
    await import('../functions/tenant-profile-invitation/index.ts')
    if (!handler) throw new Error('Invitation handler did not initialize')
    const invoke = (body: unknown) => handler!(new Request(environment.SUPABASE_URL, {
      method: 'POST',
      headers: { Authorization: 'Bearer test-user' },
      body: JSON.stringify(body),
    }))

    const submit = { action: 'submit', token: 'test-invitation-token-long-enough', draft }
    for (const [side, images] of [['front', { nricBack: encoded }], ['back', { nricFront: encoded }]] as const) {
      const response = await invoke({ ...submit, ...images })
      const result = await response.json()
      if (response.status !== 400 || !result.error.includes(`(${side})`)) {
        throw new Error(`Expected a missing ${side} image to block submission: ${JSON.stringify(result)}`)
      }
    }

    const read = { action: 'readNric', tenantId: 'tenant', tenancyId: 'tenancy', side: 'front' }
    for (const [user, tenancyId] of [['other-owner', 'tenancy'], ['tenant', 'tenancy'], ['owner', 'other-tenancy']]) {
      caller = user
      if ((await invoke({ ...read, tenancyId })).status !== 403 || storageReads !== 0) {
        throw new Error('An unassigned caller or tenancy reached private storage')
      }
    }
    caller = 'owner'
    const response = await invoke(read)
    if (response.status !== 200 || response.headers.get('Cache-Control') !== 'no-store' ||
        (await response.json()).image !== encoded) {
      throw new Error('The assigned owner did not receive an uncached image')
    }

    const completion = await invoke({
      ...submit,
      password: 'Orbit-Fresh9!Cloud',
      draft: { ...draft, nricFront: encoded },
      nricFront: encoded,
      nricBack: encoded,
    })
    const completed = await completion.json()
    if (completion.status !== 200 || completed.status !== 'granted' ||
        uploaded.length !== 2 || !uploaded[0].endsWith('/front.jpg') ||
        !uploaded[1].endsWith('/back.jpg') || !savedDraft ||
        'nricFront' in savedDraft || 'nric_document_set' in completed) {
      throw new Error(`Expected both private uploads and a granted invitation: ${JSON.stringify(completed)}`)
    }
  } finally {
    Deno.serve = originalServe
    globalThis.fetch = originalFetch
    for (const [name, value] of Object.entries(previousEnvironment)) {
      if (value === undefined) Deno.env.delete(name)
      else Deno.env.set(name, value)
    }
  }
})
