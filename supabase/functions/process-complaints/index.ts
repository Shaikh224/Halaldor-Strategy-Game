import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type' }
Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers })
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
  try { const { data: complaints } = await db.from('complaints').select('id,reason,game_events(*)').eq('status', 'open'); let escalated = 0; for (const complaint of complaints ?? []) { const { count } = await db.from('complaint_seconds').select('id', { count: 'exact', head: true }).eq('complaint_id', complaint.id); if ((count ?? 0) >= 3) { await db.from('complaints').update({ status: 'escalated', escalated_at: new Date().toISOString() }).eq('id', complaint.id); escalated++ } } return new Response(JSON.stringify({ escalated }), { headers: { ...headers, 'Content-Type': 'application/json' } }) } catch (error) { return new Response(JSON.stringify({ error: String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})
