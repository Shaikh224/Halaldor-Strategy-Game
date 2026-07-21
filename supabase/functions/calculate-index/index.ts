import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
const clamp = (value: number) => Math.max(0, Math.min(100, value))
const normalize = (value: number, values: number[]) => {
  const min = Math.min(...values); const max = Math.max(...values)
  return max === min ? 50 : clamp(((value - min) / (max - min)) * 100)
}

Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers })
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
  try {
    const day = new Date().toISOString().slice(0, 10)
    const { data: claimed, error: claimError } = await db.rpc('claim_job', { p_job: 'calculate-index', p_period: day })
    if (claimError) throw claimError
    if (!claimed) return new Response(JSON.stringify({ skipped: true }), { headers: { ...headers, 'Content-Type': 'application/json' } })

    const [{ data: players, error: playersError }, { data: stocks, error: stocksError }, { data: holdings, error: holdingsError }, { data: config, error: configError }, { data: season, error: seasonError }, { data: predictions, error: predictionsError }, { data: bets, error: betsError }, { data: investigations, error: investigationsError }, { data: terms, error: termsError }, { data: institutionActions, error: actionsError }, { data: indexModifiers, error: modifiersError }] = await Promise.all([
      db.from('players').select('id,credibility,created_at'),
      db.from('stocks').select('player_id,price'),
      db.from('shareholdings').select('holder_id,stock_player_id,shares'),
      db.from('game_config').select('value').eq('key', 'index_weights').single(),
      db.from('season_config').select('current_week,is_finale').eq('id', 1).single(),
      db.from('predictions').select('id,correct_answer,resolved'),
      db.from('prediction_bets').select('prediction_id,bettor_id,answer'),
      db.from('investigations').select('investigator_id,status'),
      db.from('institution_terms').select('holder_id,week'),
      db.from('institution_actions').select('actor_id,institution_term_id,approval_status'),
      db.from('modifiers').select('target_id,value_json').eq('modifier_type','investigation_penalty').gt('expires_at', new Date().toISOString())
    ])
    for (const error of [playersError, stocksError, holdingsError, configError, seasonError, predictionsError, betsError, investigationsError, termsError, actionsError, modifiersError]) if (error) throw error
    if (season?.is_finale) {
      await db.from('job_runs').update({ status: 'complete', completed_at: new Date().toISOString(), metadata: { frozen: true } }).eq('job_key', 'calculate-index').eq('period_key', day)
      return new Response(JSON.stringify({ ok: true, frozen: true }), { headers: { ...headers, 'Content-Type': 'application/json' } })
    }

    const weights = (config?.value ?? { valuation: 30, portfolio: 20, reputation: 20, prediction: 10, institution: 10, investigation: 10 }) as Record<string, number>
    const prices = new Map((stocks ?? []).map(row => [row.player_id, Number(row.price)]))
    const portfolios = new Map<string, number>()
    for (const holding of holdings ?? []) portfolios.set(holding.holder_id, (portfolios.get(holding.holder_id) ?? 0) + Number(holding.shares) * (prices.get(holding.stock_player_id) ?? 0))
    const valuationValues = (players ?? []).map(player => prices.get(player.id) ?? 100)
    const portfolioValues = (players ?? []).map(player => portfolios.get(player.id) ?? 0)
    const predictionStats = new Map<string, { total: number; correct: number }>()
    const resolvedAnswers = new Map((predictions ?? []).filter(row => row.resolved && row.correct_answer !== null).map(row => [row.id, row.correct_answer]))
    for (const bet of bets ?? []) if (resolvedAnswers.has(bet.prediction_id)) { const stat = predictionStats.get(bet.bettor_id) ?? { total: 0, correct: 0 }; stat.total++; if (bet.answer === resolvedAnswers.get(bet.prediction_id)) stat.correct++; predictionStats.set(bet.bettor_id, stat) }
    const investigationStats = new Map<string, { total: number; successes: number }>()
    for (const row of investigations ?? []) if (row.status === 'resolved_success' || row.status === 'resolved_fail') { const stat = investigationStats.get(row.investigator_id) ?? { total: 0, successes: 0 }; stat.total++; if (row.status === 'resolved_success') stat.successes++; investigationStats.set(row.investigator_id, stat) }
    const termIds = new Set((terms ?? []).filter(row => row.week === (season?.current_week ?? 0)).map(row => row.holder_id))
    const actionCounts = new Map<string, number>()
    const indexPenalties = new Map<string, number>((indexModifiers ?? []).map(row => [row.target_id, Number(row.value_json?.index_penalty ?? 0)]))
    for (const row of institutionActions ?? []) if (row.approval_status === 'approved') actionCounts.set(row.actor_id, (actionCounts.get(row.actor_id) ?? 0) + 1)
    const scores = (players ?? []).map(player => {
      const prediction = predictionStats.get(player.id); const investigation = investigationStats.get(player.id)
      const components = {
        valuation: normalize(prices.get(player.id) ?? 100, valuationValues),
        portfolio: normalize(portfolios.get(player.id) ?? 0, portfolioValues),
        reputation: clamp(Number(player.credibility)),
        prediction: prediction?.total ? (prediction.correct / prediction.total) * 100 : 0,
        institution: termIds.has(player.id) ? clamp(25 + (actionCounts.get(player.id) ?? 0) * 25) : 0,
        investigation: investigation?.total ? (investigation.successes / investigation.total) * 100 : 0
      }
      const raw = Math.max(0, Object.entries(components).reduce((sum, [key, value]) => sum + value * Number(weights[key] ?? 0), 0) - (indexPenalties.get(player.id) ?? 0))
      return { ...player, raw, components }
    }).sort((a, b) => b.raw - a.raw || Number(b.credibility) - Number(a.credibility) || new Date(a.created_at).getTime() - new Date(b.created_at).getTime())

    for (let i = 0; i < scores.length; i++) {
      const item = scores[i]
      const { data: previous } = await db.from('index_snapshots').select('rank').eq('player_id', item.id).lt('day', day).order('day', { ascending: false }).limit(1).maybeSingle()
      const moved = previous ? Number(previous.rank) - (i + 1) : 0
      const { error } = await db.from('index_snapshots').upsert({ player_id: item.id, week: season?.current_week ?? 0, day, raw_score: item.raw, rank: i + 1, up_factors: moved >= 0 ? [{ factor: 'daily component movement', magnitude: moved }] : [{ factor: 'current position', magnitude: 0 }], down_factors: moved <= 0 ? [{ factor: 'daily component movement', magnitude: Math.abs(moved) }] : [{ factor: 'current position', magnitude: 0 }], calculated_at: new Date().toISOString() }, { onConflict: 'player_id,day' })
      if (error) throw error
    }
    const event = await db.from('game_events').insert({ event_type: 'index_updated', metadata: { title: 'Halaldor Index updated', detail: 'Public ranks recalculated across all configured Index categories' }, week: season?.current_week ?? 0, visible_publicly: true }); if (event.error) throw event.error
    await db.from('job_runs').update({ status: 'complete', completed_at: new Date().toISOString() }).eq('job_key', 'calculate-index').eq('period_key', day)
    return new Response(JSON.stringify({ ok: true, players: scores.length }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) {
    return new Response(JSON.stringify({ error: String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } })
  }
})