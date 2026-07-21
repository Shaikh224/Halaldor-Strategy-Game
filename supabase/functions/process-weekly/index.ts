import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
  try {
    const { data: season } = await db.from('season_config').select('current_week,is_finale').eq('id', 1).single(); const week = season?.current_week ?? 1; const period = `week-${week}`
    const { data: claimed, error } = await db.rpc('claim_job', { p_job: 'weekly', p_period: period }); if (error) throw error; if (!claimed) return new Response(JSON.stringify({ ok: true, skipped: true }), { headers })
    const { error: rivalryCloseError } = await db.rpc('resolve_weekly_rivalry', { p_week: week }); if (rivalryCloseError) throw rivalryCloseError
    const { data: influence } = await db.from('game_config').select('value').eq('key', 'influence_weekly_base').single(); const { data: evidence } = await db.from('game_config').select('value').eq('key', 'evidence_weekly_base').single()
    await db.from('players').update({ influence: Number(influence?.value ?? 100), evidence: Number(evidence?.value ?? 3) }).neq('id', '00000000-0000-0000-0000-000000000000')
    const { error: governanceError } = await db.rpc('close_weekly_governance', { p_week: week }); if (governanceError) throw governanceError
    const next = week + 1
    const serviceHeaders = { Authorization: 'Bearer ' + (Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''), 'Content-Type': 'application/json' }
    const { data: finance } = await db.from('institution_terms').select('holder_id').eq('week', next).eq('institution', 'finance').maybeSingle(); const { data: events } = await db.from('world_event_definitions').select('event_key,name'); if (next <= 8 && finance?.holder_id && events?.length) { const options = [...events].sort(() => Math.random() - 0.5).slice(0, 3).map(e => e.event_key); const worldEvent = await db.from('world_events').insert({ event_key: null, week: next, chosen_by: finance.holder_id, offered_options: options, metadata: { pending_finance_selection: true } }); if (worldEvent.error) throw worldEvent.error }
    const treasury = await db.rpc('redistribute_treasury', { p_week: week }); if (treasury.error) throw treasury.error
    if (next <= 8) { const prediction = await db.from('predictions').insert({ week: next, prompt: `Which ticker tops the Index at the close of week ${next}?`, resolves_at: new Date(Date.now() + 6 * 86400000).toISOString() }); if (prediction.error) throw prediction.error }
    if (next > 8) {
      // Finale: force-resolve everything mid-flight before freezing the Index.
      await db.from('rumors').update({ resolves_at: new Date().toISOString() }).eq('resolved', false)
      await db.from('investigations').update({ resolve_after: new Date().toISOString() }).eq('status', 'active')
      await db.from('predictions').update({ resolves_at: new Date().toISOString() }).eq('resolved', false)
      await db.from('votes').update({ closes_at: new Date().toISOString() }).is('result', null)
      for (const [job, body] of [['resolve-rumors', { force: true }], ['resolve-investigations', {}], ['resolve-predictions', {}], ['resolve-votes', {}]] as const) { const response = await fetch((Deno.env.get('SUPABASE_URL') ?? '') + '/functions/v1/' + job, { method: 'POST', headers: serviceHeaders, body: JSON.stringify(body) }); if (!response.ok) throw new Error(job + ' failed during finale') }
      const bankruptcy = await db.rpc('sweep_bankruptcy', { p_force_finale: true }); if (bankruptcy.error) throw bankruptcy.error
      const finale = await db.rpc('finalize_season', { p_week: week }); if (finale.error) throw finale.error
    }
    const seasonUpdate = await db.from('season_config').update({ current_week: next, is_finale: next > 8 }).eq('id', 1); if (seasonUpdate.error) throw seasonUpdate.error
    if (next <= 8) { const { error: rivalryOpenError } = await db.rpc('create_weekly_rivalry', { p_week: next }); if (rivalryOpenError) throw rivalryOpenError }
    const baseUrl = Deno.env.get('SUPABASE_URL') ?? ''
    // Publish the closed week's edition (Media's pick, or option 0 if they never chose),
    // then draft the incoming week's edition for the new Media holder to curate.
    const { data: closingDraft } = await db.from('halaldor_times_drafts').select('week,status').eq('week', week).maybeSingle()
    if (closingDraft && closingDraft.status !== 'finalized') { const finalized = await fetch(baseUrl + '/functions/v1/finalize-halaldor-times', { method: 'POST', headers: serviceHeaders, body: JSON.stringify({ week, default_to_first: true }) }); if (!finalized.ok) throw new Error('Times finalization failed') }
    const generated = await fetch(baseUrl + '/functions/v1/generate-halaldor-times', { method: 'POST', headers: serviceHeaders, body: JSON.stringify({ week: next, finale: next > 8 }) }); if (!generated.ok) throw new Error('Times generation failed')
    await db.from('job_runs').update({ completed_at: new Date().toISOString(), status: 'complete' }).eq('job_key', 'weekly').eq('period_key', period)
    return new Response(JSON.stringify({ ok: true, completed_week: week, next_week: next }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) { return new Response(JSON.stringify({ error: String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})
