Deno.serve(async request => {
  const headers = { 'Content-Type': 'application/json' }
  const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
  if (request.method !== 'POST' || request.headers.get('Authorization') !== 'Bearer ' + key) return new Response(JSON.stringify({ error: 'Service authorization required' }), { status: 401, headers })
  const base = Deno.env.get('SUPABASE_URL')!
  const body = await request.text()
  const response = await fetch(base + '/functions/v1/generate-halaldor-times', { method: 'POST', headers: { Authorization: 'Bearer ' + key, 'Content-Type': 'application/json' }, body })
  return new Response(await response.text(), { status: response.status, headers })
})