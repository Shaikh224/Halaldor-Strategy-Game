import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
type NewsSections = { headline: string; headline_options: string[]; lede: string; market_watch: unknown[]; political_desk: unknown[]; event_log: unknown[] }
type AiResult = { sections: NewsSections | null; reason?: string }

function asShortStrings(value: unknown, limit: number) {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string' && item.trim().length > 0).map(item => item.trim().slice(0, 220)).slice(0, limit) : []
}

function normalizeEdition(value: unknown): NewsSections | null {
  if (!value || typeof value !== 'object') return null
  const parsed = value as Record<string, unknown>
  const options = asShortStrings(parsed.headline_options, 3)
  const lede = typeof parsed.lede === 'string' ? parsed.lede.trim().slice(0, 420) : ''
  if (options.length !== 3 || !lede) return null
  return { headline: options[0], headline_options: options, lede, market_watch: asShortStrings(parsed.market_watch, 4), political_desk: asShortStrings(parsed.political_desk, 4), event_log: asShortStrings(parsed.event_log, 5) }
}

async function generateAiEdition(events: unknown[], finale: boolean): Promise<AiResult> {
  const key = Deno.env.get('GEMINI_API_KEY')
  if (!key) return { sections: null, reason: 'GEMINI_API_KEY is not configured' }
  const model = Deno.env.get('GEMINI_MODEL') || 'gemini-3.1-flash-lite'
  const prompt = 'You are the server-side editor of the fictional strategy game Halaldor. Return only valid JSON with keys headline_options, headline, lede, market_watch, political_desk, event_log. headline_options must contain exactly 3 concise alternative headlines; headline must equal the first option; lede is a string; the three remaining keys are arrays of short strings. Summarize only the supplied game events; do not invent player resources or outcomes. Keep every headline and lede concise. Use a dry, playful financial-newspaper tone. When event_type is player_onboarded, make the join story funny but kind, punchy, and no more than 12 words per headline. ' + (finale ? 'This is the season finale: emphasize the final reckoning and winner context when supported by events. ' : '') + 'Events: ' + JSON.stringify(events)
  let reason = 'Gemini returned no usable newsroom JSON'
  for (let attempt = 0; attempt < 2; attempt += 1) {
    try {
      const response = await fetch('https://generativelanguage.googleapis.com/v1beta/models/' + encodeURIComponent(model) + ':generateContent?key=' + encodeURIComponent(key), { method: 'POST', headers: { 'Content-Type': 'application/json' }, signal: AbortSignal.timeout(10000), body: JSON.stringify({ contents: [{ parts: [{ text: prompt }] }], generationConfig: { responseMimeType: 'application/json', temperature: 0.2, maxOutputTokens: 350 } }) })
      if (!response.ok) {
        reason = 'Gemini request failed (HTTP ' + response.status + ')'
        if (response.status === 429 || response.status >= 500) { await new Promise(resolve => setTimeout(resolve, 350)); continue }
        break
      }
      const json = await response.json(); const raw = json.candidates?.[0]?.content?.parts?.[0]?.text
      if (!raw || typeof raw !== 'string') { reason = 'Gemini returned an empty response'; continue }
      const cleaned = raw.trim().replace(/^```json\s*/i, '').replace(/^```\s*/, '').replace(/```$/, '').trim()
      const sections = normalizeEdition(JSON.parse(cleaned))
      if (sections) return { sections }
      reason = 'Gemini response did not match the newsroom format'
    } catch (error) { reason = error instanceof Error && error.name === 'TimeoutError' ? 'Gemini request timed out' : 'Gemini response could not be read' }
  }
  return { sections: null, reason }
}

Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
  if (request.method !== 'POST' || request.headers.get('Authorization') !== 'Bearer ' + serviceKey) return new Response(JSON.stringify({ error: 'Service authorization required' }), { status: 401, headers: { ...headers, 'Content-Type': 'application/json' } })
  const db = createClient(Deno.env.get('SUPABASE_URL')!, serviceKey)
  try {
    let requestedWeek: number | null = null; let requestedFinale: boolean | null = null
    try { const body = await request.json(); requestedWeek = body?.week ? Number(body.week) : null; requestedFinale = typeof body?.finale === 'boolean' ? body.finale : null } catch { /* empty body is valid */ }
    const { data: season } = await db.from('season_config').select('current_week,is_finale').eq('id', 1).single()
    const week = requestedWeek ?? season?.current_week ?? 1; const finale = requestedFinale ?? Boolean(season?.is_finale)
    const { data: currentEvents } = await db.from('game_events').select('event_type,metadata').eq('week', week).order('created_at', { ascending: false }).limit(50)
    let events = currentEvents ?? []
    if (!events.some(event => event.event_type === 'player_onboarded')) { const { data: recentJoin } = await db.from('game_events').select('event_type,metadata').eq('event_type', 'player_onboarded').order('created_at', { ascending: false }).limit(1).maybeSingle(); if (recentJoin) events = [recentJoin, ...events] }
    const { data: rumorCandidates } = await db.from('rumors').select('id,target_id,content,claimed_evidence_level').eq('resolved', false).order('created_at', { ascending: false }).limit(5)
    const joinEvent = (events ?? []).find(e => e.event_type === 'player_onboarded')
    const joinTicker = String(joinEvent?.metadata?.ticker ?? 'A NEW PLAYER')
    const fallbackTitle = joinEvent ? `${joinTicker} joins Halaldor, immediately asks where the snacks are` : finale ? 'The Halaldor season reaches its finale' : 'A new week opens across Halaldor'
    const fallback: NewsSections = { headline: fallbackTitle, headline_options: [fallbackTitle, joinEvent ? `${joinTicker} enters the market with suspiciously good posture` : finale ? 'The final reckoning arrives in Halaldor' : 'Markets and institutions reset for a new week', joinEvent ? 'Another company joins. The chairs remain inadequate.' : finale ? 'One Index, one winner, one last edition' : 'The political floor prepares its next move'], lede: joinEvent ? `${joinTicker} has joined the market. Confidence is high; furniture is not.` : 'The newsroom is tracking the latest movements across the market and political floor.', market_watch: (events ?? []).filter(e => e.event_type === 'trade').slice(0, 3), political_desk: (events ?? []).filter(e => e.event_type.includes('lobby') || e.event_type.includes('council') || e.event_type.includes('law')).slice(0, 3), event_log: events ?? [] }
    const ai = await generateAiEdition(events ?? [], finale)
    const sections = ai.sections ?? fallback
    const storedSections = { ...sections, generation: { source: ai.sections ? 'ai' : 'fallback', model: ai.sections ? (Deno.env.get('GEMINI_MODEL') || 'gemini-3.1-flash-lite') : null, generated_at: new Date().toISOString(), reason: ai.sections ? null : ai.reason } }
    const { error: draftError } = await db.from('halaldor_times_drafts').upsert({ week, breaking_news_options: sections.headline_options, rumor_mill_candidates: rumorCandidates ?? [], other_sections: storedSections, status: finale ? 'finalized' : 'pending_media' }, { onConflict: 'week' })
    if (draftError) throw draftError
    if (finale) { const { error } = await db.from('halaldor_times_issues').upsert({ week, sections_json: storedSections }, { onConflict: 'week' }); if (error) throw error }
    return new Response(JSON.stringify({ week, finale, generation: ai.sections ? 'ai' : 'fallback', reason: ai.sections ? undefined : ai.reason, headline_options: sections.headline_options.length }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) { return new Response(JSON.stringify({ error: String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})