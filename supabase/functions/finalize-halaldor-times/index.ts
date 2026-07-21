import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
  if (request.method !== 'POST' || request.headers.get('Authorization') !== 'Bearer ' + serviceKey) return new Response(JSON.stringify({ error: 'Service authorization required' }), { status: 401, headers: { ...headers, 'Content-Type': 'application/json' } })
  const db = createClient(Deno.env.get('SUPABASE_URL')!, serviceKey)
  try {
    let requestedWeek: number | null = null; let requestedRumor: string | null = null; let defaultToFirst = false
    try { const body = await request.json(); requestedWeek = body?.week ? Number(body.week) : null; requestedRumor = body?.rumor_id ?? null; defaultToFirst = Boolean(body?.default_to_first) } catch { /* no body is valid */ }
    const { data: season } = await db.from('season_config').select('current_week,is_finale').eq('id', 1).single()
    const week = requestedWeek ?? season?.current_week ?? 1
    const { data: draft, error: draftError } = await db.from('halaldor_times_drafts').select('week,breaking_news_options,rumor_mill_candidates,other_sections,chosen_breaking_news_index,chosen_rumor_id,status').eq('week', week).maybeSingle()
    if (draftError) throw draftError
    if (!draft) throw new Error('No Times draft exists for week ' + week)
const options = Array.isArray(draft.breaking_news_options) ? draft.breaking_news_options : []
    let chosenIndex = Number.isInteger(draft.chosen_breaking_news_index) ? Number(draft.chosen_breaking_news_index) : (season?.is_finale || defaultToFirst ? 0 : -1); if (chosenIndex < 0 && !season?.is_finale) { const { data: media } = await db.from('institution_terms').select('holder_id').eq('week', week).eq('institution', 'media').maybeSingle(); const { data: cfg } = await db.from('game_config').select('value').eq('key', 'inactivity_days').single(); const cutoff = new Date(Date.now() - Number(cfg?.value ?? 3) * 86400000).toISOString(); const { data: holder } = media?.holder_id ? await db.from('players').select('last_active_at,npc_mode').eq('id', media.holder_id).maybeSingle() : { data: null }; if (!holder || holder.npc_mode || String(holder.last_active_at) < cutoff) chosenIndex = 0 }
    if (chosenIndex < 0 || chosenIndex >= options.length) throw new Error('The Media holder must choose a Times headline before publication')
    const { data: propaganda } = await db.from('modifiers').select('value_json').eq('target_type','global').eq('modifier_type','council_law').gt('expires_at', new Date().toISOString()).contains('value_json', { headline_multiplier: 2 }).maybeSingle()
    const rumorId = requestedRumor ?? draft.chosen_rumor_id ?? (Array.isArray(draft.rumor_mill_candidates) ? draft.rumor_mill_candidates[0]?.id ?? null : null)
    const { data: rivalryEvent } = await db.from('game_events').select('metadata').eq('week', week).eq('event_type', 'rivalry_resolved').order('created_at', { ascending: false }).limit(1).maybeSingle()
    const currentLog = Array.isArray(draft.other_sections?.event_log) ? draft.other_sections.event_log : []
    const rivalryLine = rivalryEvent?.metadata?.title ? `${rivalryEvent.metadata.title}: ${rivalryEvent.metadata.detail ?? 'The ledger has spoken.'}` : null
    const sections = { ...(draft.other_sections ?? {}), headline_options: options, headline: options[chosenIndex] ?? draft.other_sections?.headline ?? 'The Halaldor Times', featured_rumor_id: rumorId, headline_price_multiplier: Number(propaganda?.value_json?.headline_multiplier ?? 1), event_log: rivalryLine ? [rivalryLine, ...currentLog].slice(0, 5) : currentLog }
    const { error: issueError } = await db.from('halaldor_times_issues').upsert({ week, sections_json: sections }, { onConflict: 'week' })
    if (issueError) throw issueError
    const { error: updateError } = await db.from('halaldor_times_drafts').update({ status: 'finalized', chosen_breaking_news_index: chosenIndex, chosen_rumor_id: rumorId }).eq('week', week)
    if (updateError) throw updateError
    return new Response(JSON.stringify({ ok: true, week, finalized: true }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) { return new Response(JSON.stringify({ error: error instanceof Error ? error.message : String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})
