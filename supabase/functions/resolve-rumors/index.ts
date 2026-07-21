import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type' }
async function buildDossier(db: any, targetId: string | null) {
  if (!targetId) return { note: 'No named target. Judge only whether the claim describes plausible, verifiable game activity; without a target, unverifiable claims lean false.' }
  const since = new Date(Date.now() - 7 * 86400000).toISOString()
  const [player, season, trades, events, seats, council, laws, breaches, complaints, syndicate, bankruptcies] = await Promise.all([
    db.from('players').select('display_name,ticker,credibility,is_bankrupt,npc_mode').eq('id', targetId).maybeSingle(),
    db.from('season_config').select('current_week').eq('id', 1).single(),
    db.from('game_events').select('id', { count: 'exact', head: true }).eq('actor_id', targetId).eq('event_type', 'trade').gte('created_at', since),
    db.from('game_events').select('event_type,metadata,created_at').or(`actor_id.eq.${targetId},target_id.eq.${targetId}`).gte('created_at', since).order('created_at', { ascending: false }).limit(25),
    db.from('institution_terms').select('week,institution').eq('holder_id', targetId).order('week', { ascending: false }).limit(3),
    db.from('council_terms').select('week,seat_number').eq('holder_id', targetId).order('week', { ascending: false }).limit(3),
    db.from('council_laws').select('law_key,week,status').eq('target_id', targetId).eq('status', 'enacted').order('week', { ascending: false }).limit(5),
    db.from('trade_contracts').select('status,responded_at').eq('status', 'breached').or(`offerer_id.eq.${targetId},recipient_id.eq.${targetId}`).limit(5),
    db.from('complaints').select('status,reason').eq('status', 'escalated').limit(10),
    db.from('syndicate_members').select('syndicate_id,syndicates(is_exposed)').eq('player_id', targetId),
    db.from('bankruptcy_events').select('status,triggered_at').eq('player_id', targetId).order('triggered_at', { ascending: false }).limit(2)
  ])
  return {
    target: player.data ? { name: player.data.display_name, ticker: player.data.ticker, credibility: player.data.credibility, bankrupt: player.data.is_bankrupt, inactive_npc: player.data.npc_mode } : null,
    current_week: season.data?.current_week ?? 0,
    trades_last_7_days: trades.count ?? 0,
    institution_seats_held: seats.data ?? [],
    council_seats_held: council.data ?? [],
    laws_enacted_against_target: laws.data ?? [],
    breached_contracts: (breaches.data ?? []).length,
    escalated_complaints_in_game: (complaints.data ?? []).map((row: any) => row.reason).slice(0, 5),
    member_of_syndicate: (syndicate.data ?? []).map((row: any) => ({ exposed: row.syndicates?.is_exposed ?? false })),
    bankruptcy_history: bankruptcies.data ?? [],
    recent_events: (events.data ?? []).map((row: any) => ({ type: row.event_type, title: row.metadata?.title ?? null, at: row.created_at }))
  }
}
async function classify(content: string, evidenceLevel: string, dossier: unknown) {
  const key = Deno.env.get('GEMINI_API_KEY')
  if (!key) return 'partially_true'
  const prompt = 'You are the impartial truth engine of the strategy game Halaldor. A player published a rumor; below is a dossier of the accused player\'s VERIFIED recent game activity. Classify the rumor as exactly one of: true, false, partially_true.\n' +
    '- true: the dossier clearly and specifically supports the claim.\n' +
    '- partially_true: the dossier somewhat, indirectly, or only partially supports it.\n' +
    '- false: the dossier contradicts the claim or contains nothing that supports it.\n' +
    'Be strict: dramatic claims with no supporting activity in the dossier are false, regardless of the claimed evidence level. Return only the label.\n' +
    `Claimed evidence level: ${evidenceLevel}\nRumor: ${content}\nDossier: ${JSON.stringify(dossier)}`
  const response = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-flash-lite:generateContent?key=${key}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ contents: [{ parts: [{ text: prompt }] }], generationConfig: { temperature: 0, maxOutputTokens: 5 } }) })
  const json = await response.json(); const value = json.candidates?.[0]?.content?.parts?.[0]?.text?.trim().toLowerCase(); return ['true', 'false', 'partially_true'].includes(value) ? value : 'partially_true'
}
Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers })
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
  try {
    let force = false; try { const body = await request.json(); force = Boolean(body?.force) } catch { /* empty body is valid */ }
    const period = new Date().toISOString().slice(0, 13); if (!force) { const { data: claimed, error } = await db.rpc('claim_job', { p_job: 'resolve-rumors', p_period: period }); if (error) throw error; if (!claimed) return new Response(JSON.stringify({ skipped: true }), { headers }) }
    const { data: rumors } = await db.from('rumors').select('*').eq('resolved', false).lte('resolves_at', new Date().toISOString()).limit(100)
   const [{ data: trueBonus }, { data: falsePenalty }, { data: highPenalty }, { data: impactConfig }] = await Promise.all([
      db.from('game_config').select('value').eq('key', 'rumor_true_credibility_bonus').single(),
      db.from('game_config').select('value').eq('key', 'rumor_false_credibility_penalty').single(),
      db.from('game_config').select('value').eq('key', 'rumor_high_evidence_extra_penalty').single(),
      db.from('game_config').select('value').eq('key', 'rumor_price_impact').single(),
    ])
    for (const rumor of rumors ?? []) {
      const { data: serum } = await db.from('modifiers').select('id').eq('target_type', 'player').eq('target_id', rumor.publisher_id).eq('modifier_type', 'council_law').gt('expires_at', new Date().toISOString()).contains('value_json', { truthful_next_rumor: true }).maybeSingle()
      const classification = serum ? 'true' : await classify(rumor.content, rumor.claimed_evidence_level ?? 'low', await buildDossier(db, rumor.target_id))
      if (serum) await db.from('modifiers').delete().eq('id', serum.id)
      const publisher = await db.from('players').select('credibility').eq('id', rumor.publisher_id).single()
      const basePenalty = Number(falsePenalty?.value ?? 10) + (classification === 'false' && rumor.claimed_evidence_level === 'high' ? Number(highPenalty?.value ?? 5) : 0)
      const delta = classification === 'false' ? -basePenalty : Number(trueBonus?.value ?? 5)
      const credibility = Number(publisher.data?.credibility ?? 0)
      const priceImpact = Number(impactConfig?.value ?? 0.05) * (credibility < 30 ? 0.1 : 1)
      const resolvedUpdate = await db.from('rumors').update({ resolved: true, system_classification: classification, price_impact: classification === 'false' ? -priceImpact : priceImpact }).eq('id', rumor.id); if (resolvedUpdate.error) throw resolvedUpdate.error
      await db.rpc('increment_credibility', { p_player: rumor.publisher_id, p_delta: delta })
      if (rumor.target_id) { const impact = await db.rpc('apply_rumor_price_impact', { p_rumor: rumor.id }); if (impact.error) throw impact.error }
      await db.from('game_events').insert({ event_type: 'rumor_resolved', actor_id: rumor.publisher_id, target_id: rumor.target_id, metadata: { title: `Rumor resolved: ${classification}`, detail: 'Credibility and price effects applied at resolution' }, week: rumor.week, visible_publicly: true })
    }    await db.from('job_runs').update({ status: 'complete', completed_at: new Date().toISOString() }).eq('job_key', 'resolve-rumors').eq('period_key', period)
    return new Response(JSON.stringify({ resolved: rumors?.length ?? 0 }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) { return new Response(JSON.stringify({ error: String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})




