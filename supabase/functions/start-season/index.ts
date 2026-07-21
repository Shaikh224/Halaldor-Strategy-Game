import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'
const headers = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type' }
Deno.serve(async request => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers })
  try {
    const token = request.headers.get('Authorization')?.replace('Bearer ', ''); if (!token) throw new Error('Authentication required')
    const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!); const { data: { user } } = await db.auth.getUser(token); if (!user) throw new Error('Authentication required')
    const { data: admin } = await db.from('admin_users').select('user_id').eq('user_id', user.id).maybeSingle(); if (!admin) throw new Error('Admin access required')
    const { data: limits } = await db.from('game_config').select('key,value').in('key', ['min_players', 'max_players']); const limitValues = Object.fromEntries((limits ?? []).map(row => [row.key, Number(row.value)])); const minPlayers = limitValues.min_players || 4; const maxPlayers = limitValues.max_players || 8
    const { count } = await db.from('players').select('id', { count: 'exact', head: true }); if ((count ?? 0) < minPlayers || (count ?? 0) > maxPlayers) throw new Error(`Between ${minPlayers} and ${maxPlayers} players are required before starting a season (currently ${count ?? 0})`)
    const { data: season } = await db.from('season_config').update({ started_at: new Date().toISOString(), current_week: 1, is_paused: false, is_finale: false }).eq('id', 1).select().single()
    const { data: roster } = await db.from('players').select('id').order('created_at')
    for (const institution of ['media', 'finance', 'intelligence']) { const holder = roster?.[Math.floor(Math.random() * (roster?.length ?? 1))]?.id; await db.from('institution_terms').upsert({ week: 1, institution, holder_id: holder, selection_method: 'random_draw' }, { onConflict: 'week,institution' }) }
    const openingCouncil = [...(roster ?? [])].sort(() => Math.random() - 0.5).slice(0, 2)
    for (const [index, member] of openingCouncil.entries()) {
      const { error: councilError } = await db.from('council_terms').upsert({ week: 1, seat_number: index + 1, holder_id: member.id, vote_count: 0 }, { onConflict: 'week,seat_number' })
      if (councilError) throw councilError
    }
    const { error: rivalryError } = await db.rpc('create_weekly_rivalry', { p_week: 1 }); if (rivalryError) throw rivalryError
    await db.from('halaldor_times_issues').upsert({ week: 1, sections_json: { headline: 'Welcome to Halaldor', body: 'Season 01 is live. Eight companies enter the first week.' } }, { onConflict: 'week' })
    await db.from('game_events').insert({ event_type: 'season_started', actor_id: null, metadata: { title: 'Season 01 started', detail: 'Eight players entered the first week; two random Council seats were appointed for Week 1' }, week: 1, visible_publicly: true })
    return new Response(JSON.stringify({ ok: true, season }), { headers: { ...headers, 'Content-Type': 'application/json' } })
  } catch (error) { return new Response(JSON.stringify({ error: error instanceof Error ? error.message : 'Season start failed' }), { status: 400, headers: { ...headers, 'Content-Type': 'application/json' } }) }
})
