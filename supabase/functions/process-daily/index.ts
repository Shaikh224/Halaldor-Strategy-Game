import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type' }
Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers })
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!); const period = new Date().toISOString().slice(0, 10)
  try {
    const { data: claimed, error } = await db.rpc('claim_job', { p_job: 'daily', p_period: period }); if (error) throw error; if (!claimed) return new Response(JSON.stringify({ ok: true, skipped: true }), { headers })
    const { data: allowance } = await db.from('game_config').select('value').eq('key', 'ap_daily_allowance').single(); const ap = Number(allowance?.value ?? 8)
    const { data: resetPlayers } = await db.from('players').select('id'); for (const player of resetPlayers ?? []) { const { data: arrest } = await db.from('modifiers').select('value_json').eq('target_type','player').eq('target_id',player.id).gt('expires_at',new Date().toISOString()).eq('modifier_type','council_law').contains('value_json',{ ap_multiplier: 0.5 }).maybeSingle(); const allowanceForPlayer = arrest ? Math.floor(ap * Number(arrest.value_json?.ap_multiplier ?? 0.5)) : ap; await db.from('players').update({ ap_remaining_today: allowanceForPlayer, ap_last_reset: new Date().toISOString() }).eq('id',player.id) }
    await db.from('game_events').insert({ event_type: 'daily_ap_reset', metadata: { title: 'Action Points reset', detail: `${ap} AP available for the new day` }, week: 0, visible_publicly: true })
    await db.from('modifiers').delete().lt('expires_at', new Date().toISOString())
    const now = new Date().toISOString(); const lapsed = await db.from('council_laws').update({ status: 'lapsed' }).eq('status', 'proposed').lt('cosign_deadline', now); if (lapsed.error) throw lapsed.error; const expired = await db.from('council_laws').update({ status: 'expired' }).eq('status', 'enacted').lt('expires_at', now); if (expired.error) throw expired.error
    await db.from('player_artifacts').delete().lt('expires_at', new Date().toISOString())
    const bankruptcy = await db.rpc('sweep_bankruptcy', { p_force_finale: false }); if (bankruptcy.error) throw bankruptcy.error
    const { error: breachError } = await db.rpc('enforce_contract_breaches'); if (breachError) throw breachError
    const bountySweep = await db.rpc('sweep_expired_bounties'); if (bountySweep.error) throw bountySweep.error
    const association = await db.rpc('update_association_indicators'); if (association.error) throw association.error
    const votesResponse = await fetch((Deno.env.get('SUPABASE_URL') ?? '') + '/functions/v1/resolve-votes', { method: 'POST', headers: { Authorization: 'Bearer ' + (Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''), 'Content-Type': 'application/json' } }); if (!votesResponse.ok) throw new Error('Community vote resolution failed')
    for (const job of ['resolve-rumors','resolve-investigations','resolve-predictions','process-complaints','sweep-inactivity']) { const response = await fetch((Deno.env.get('SUPABASE_URL') ?? '') + '/functions/v1/' + job, { method: 'POST', headers: { Authorization: 'Bearer ' + (Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''), 'Content-Type': 'application/json' } }); if (!response.ok) throw new Error(job + ' failed') }
    await db.from('job_runs').update({ completed_at: new Date().toISOString(), status: 'complete' }).eq('job_key', 'daily').eq('period_key', period)
    return new Response(JSON.stringify({ ok: true, period }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) { await db.from('job_runs').update({ status: 'failed', completed_at: new Date().toISOString(), metadata: { error: String(error) } }).eq('job_key', 'daily').eq('period_key', period); return new Response(JSON.stringify({ error: String(error) }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})
