import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Access-Control-Max-Age': '86400', 'Vary': 'Origin' }
Deno.serve(async (request) => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors })
  try {
    const authHeader = request.headers.get('Authorization')
    if (!authHeader) throw new Error('Authentication required')
    const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!)
    const { data: { user }, error: userError } = await admin.auth.getUser(authHeader.replace('Bearer ', ''))
    if (userError || !user) throw new Error('Authentication required')
    const { display_name, ticker } = await request.json()
    if (!display_name || !/^[A-Za-z0-9]{3}$/.test(ticker ?? '')) throw new Error('Display name and a 3-character ticker are required')
    const { data: config } = await admin.from('game_config').select('key,value').in('key', ['ap_daily_allowance', 'evidence_weekly_base', 'max_players'])
    const values = Object.fromEntries((config ?? []).map(row => [row.key, row.value]))
    const { data: existing } = await admin.from('players').select('id,ticker').eq('auth_user_id', user.id).maybeSingle()
    if (existing) return new Response(JSON.stringify({ player_id: existing.id, ticker: existing.ticker, created: false }), { headers: { ...cors, 'Content-Type': 'application/json' } })
    const maxPlayers = Number(values.max_players ?? 8)
    const { count } = await admin.from('players').select('id', { count: 'exact', head: true })
    if ((count ?? 0) >= maxPlayers) throw new Error(`This season already has ${maxPlayers} players`)
    const { data: player, error: playerError } = await admin.from('players').insert({ auth_user_id: user.id, display_name, ticker: ticker.toUpperCase(), ap_remaining_today: Number(values.ap_daily_allowance ?? 8), evidence: Number(values.evidence_weekly_base ?? 3) }).select('id,ticker').single()
    if (playerError) throw playerError
    const { error: stockError } = await admin.from('stocks').insert({ player_id: player.id })
    if (stockError) throw stockError
    const { error: holdingError } = await admin.from('shareholdings').insert({ holder_id: player.id, stock_player_id: player.id, shares: 100, avg_buy_price: 100 })
    if (holdingError) throw holdingError
    const { data: season } = await admin.from('season_config').select('current_week').eq('id', 1).maybeSingle()
    const newsWeek = Math.max(1, Number(season?.current_week ?? 1))
    await admin.from('game_events').insert({ event_type: 'player_onboarded', actor_id: player.id, metadata: { title: `${ticker.toUpperCase()} joined Halaldor`, detail: `${display_name} entered the market. The chairs are now officially uncomfortable.`, player_name: display_name, ticker: ticker.toUpperCase(), onboarding: true }, week: newsWeek, visible_publicly: true })
    const baseUrl = Deno.env.get('SUPABASE_URL') ?? ''
    const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
    if (baseUrl && serviceKey) { try { const newsroom = await fetch(baseUrl + '/functions/v1/generate-halaldor-times', { method: 'POST', headers: { Authorization: 'Bearer ' + serviceKey, 'Content-Type': 'application/json' }, body: JSON.stringify({ week: newsWeek, finale: false }) }); if (!newsroom.ok) console.error('Times draft generation failed after onboarding:', newsroom.status, await newsroom.text()) } catch (error) { console.error('Times draft generation request failed after onboarding:', error) } }
    return new Response(JSON.stringify({ player_id: player.id, ticker: player.ticker, created: true }), { headers: { ...cors, 'Content-Type': 'application/json' } })
  } catch (error) { const details = error && typeof error === 'object' ? error as { message?: string; details?: string; hint?: string; code?: string } : null; const message = error instanceof Error ? error.message : details?.message ?? details?.details ?? details?.hint ?? (details?.code ? 'Database error ' + details.code : String(error)); return new Response(JSON.stringify({ error: message, code: details?.code, details: details?.details, hint: details?.hint }), { status: 400, headers: { ...cors, 'Content-Type': 'application/json' } }) }
})




