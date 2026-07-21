import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type' }
Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers })
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
  try {
    const { data: rows } = await db.from('investigations').select('*').eq('status', 'active').lte('resolve_after', new Date().toISOString()).limit(100)
   for (const item of rows ?? []) {
      const { data: result, error } = await db.rpc('resolve_investigation', { p_investigation: item.id })
      if (error) throw error
      if (result?.resolved) await db.from('game_events').insert({ event_type: 'investigation_resolved', actor_id: item.investigator_id, target_id: item.target_id, metadata: { title: `Investigation ${result.success ? 'succeeded' : 'failed'}`, detail: 'Investigation result published', artifact_id: result.artifact_id ?? null }, week: item.week_opened, visible_publicly: true })
    }    return new Response(JSON.stringify({ resolved: rows?.length ?? 0 }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) { return new Response(JSON.stringify({ error: String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})
