import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  try {
    const token = request.headers.get('Authorization')?.replace('Bearer ', '')
    if (!token) throw new Error('Authentication required')
    const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
    const { data: { user } } = await db.auth.getUser(token)
    if (!user) throw new Error('Authentication required')
    const body = await request.json()
    const lawId = body.law_id ?? body.id
    if (!lawId) throw new Error('law_id is required')
    const { data: player } = await db.from('players').select('id').eq('auth_user_id', user.id).maybeSingle()
    if (!player) throw new Error('Player profile required')
    const { data, error } = await db.rpc('cosign_council_law', { p_law_id: lawId, p_actor: player.id })
    if (error) throw error
    return new Response(JSON.stringify(data), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) {
    return new Response(JSON.stringify({ error: error instanceof Error ? error.message : String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } })
  }
})