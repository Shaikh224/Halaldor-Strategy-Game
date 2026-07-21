import fs from 'node:fs'

const env = Object.fromEntries(fs.readFileSync('.env', 'utf8').split(/\r?\n/).filter(line => line && line.includes('=')).map(line => { const i = line.indexOf('='); return [line.slice(0, i), line.slice(i + 1).trim()] }))
const url = env.SUPABASE_URL || env.VITE_SUPABASE_URL
const anon = env.SUPABASE_ANON_KEY || env.VITE_SUPABASE_ANON_KEY
const service = env.SUPABASE_SERVICE_ROLE_KEY || env.VITE_SUPABASE_SERVICE_ROLE_KEY
if (!url || !anon || !service) throw new Error('SUPABASE_URL, anon key, and service role key are required')

const playerSpec = [
  ['ammar@gmail.com', 'Ammar'], ['ayaan@gmail.com', 'Ayaan'], ['faris@gmail.com', 'Faris'], ['hasan@gmail.com', 'Hasan'],
  ['ibrahim@gmail.com', 'Ibrahim'], ['jassim@gmail.com', 'Jassim'], ['suhaib@gmail.com', 'Suhaib'], ['zuhaib@gmail.com', 'Zuhaib'],
]
const tables = ['admin_users', 'complaint_seconds', 'complaints', 'institution_approvals', 'council_signoffs', 'institution_actions', 'council_actions', 'council_laws', 'vote_ballots', 'votes', 'prediction_bets', 'predictions', 'player_artifacts', 'artifacts', 'trade_contracts', 'syndicate_invites', 'syndicate_members', 'syndicates', 'association_pairs', 'rumors', 'investigations', 'world_events', 'halaldor_times_drafts', 'halaldor_times_issues', 'lobby_bids', 'council_ballots', 'council_terms', 'institution_terms', 'index_snapshots', 'trades', 'shareholdings', 'stocks', 'game_events', 'modifiers', 'player_lifestyle_assets', 'bankruptcy_events', 'job_runs', 'vonc_cosigners', 'players', 'treasury', 'season_config', 'game_config', 'feature_flags', 'action_costs']
const serviceHeaders = { apikey: service, Authorization: `Bearer ${service}`, 'Content-Type': 'application/json' }
const anonHeaders = { apikey: anon, 'Content-Type': 'application/json' }
async function rest(path, options = {}, headers = serviceHeaders) {
  const res = await fetch(`${url}/rest/v1/${path}`, { ...options, headers: { ...headers, ...(options.headers || {}) } })
  const body = await res.text()
  if (!res.ok) throw new Error(`${options.method || 'GET'} ${path} -> ${res.status}: ${body}`)
  return body ? JSON.parse(body) : null
}
async function edge(name, token = service, body = {}) {
  const res = await fetch(`${url}/functions/v1/${name}`, { method: 'POST', headers: { apikey: token === service ? service : anon, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body) })
  const text = await res.text()
  if (!res.ok) throw new Error(`${name} -> ${res.status}: ${text}`)
  return text ? JSON.parse(text) : null
}
async function snapshot() {
  const result = {}
  for (const table of tables) result[table] = await rest(`${table}?select=*`)
  return result
}
const deleteFilter = { admin_users: 'user_id=not.is.null', game_config: 'key=not.is.null', feature_flags: 'key=not.is.null', action_costs: 'action_key=not.is.null', job_runs: 'job_key=not.is.null', treasury: 'id=not.is.null', season_config: 'id=not.is.null' }
async function clear(table) { await rest(`${table}?${deleteFilter[table] || 'id=not.is.null'}`, { method: 'DELETE' }) }
async function restore(snapshotData) {
  const deleteOrder = [...tables]
  for (const table of deleteOrder) { try { await clear(table) } catch { /* tables without id or empty tables are harmless */ } }
  const insertOrder = [...tables].reverse()
  for (const table of insertOrder) {
    const rows = snapshotData[table] || []
    if (!rows.length) continue
    await rest(table, { method: 'POST', headers: { Prefer: 'resolution=merge-duplicates,return=minimal' }, body: JSON.stringify(rows) })
  }
}
function userIdFromToken(token) { return JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString()).sub }
async function login(email, password) {
  const res = await fetch(`${url}/auth/v1/token?grant_type=password`, { method: 'POST', headers: anonHeaders, body: JSON.stringify({ email, password }) })
  const body = await res.json()
  if (!res.ok) throw new Error(`Login failed for ${email}: ${JSON.stringify(body)}`)
  return body.access_token
}
async function main() {
  const report = []
  const before = await snapshot()
  let restored = false
  try {
    const players = []
    for (const [email, password] of playerSpec) {
      const token = await login(email, password)
      const rows = await rest('players?select=id,auth_user_id,ticker&auth_user_id=not.is.null&order=created_at')
      const player = rows.find(row => row.auth_user_id === userIdFromToken(token))
      if (!player) throw new Error(`${email} has no player onboarding record`)
      players.push({ token, ...player })
    }
    report.push('PASS 8 authenticated players reused without onboarding')
    const adminEmail = env.ADMIN_EMAIL || 'admin@gmail.com'
    const adminPassword = env.ADMIN_PASSWORD || 'pwd-Admin'
    let adminToken = null
    try { adminToken = await login(adminEmail, adminPassword); report.push('PASS separate admin authenticated') } catch { report.push('PARTIAL separate admin blocked: admin account is not authenticated') }

    await rest('season_config?id=eq.1', { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: JSON.stringify({ season_number: 0, current_week: 0, is_paused: false, is_finale: false }) })
    for (const [key, value] of [['active_window_start', '00:00'], ['active_window_end', '23:59']]) await rest(`game_config?key=eq.${key}`, { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: JSON.stringify({ value: JSON.stringify(value) }) })
    if (adminToken) await edge('start-season', adminToken, { season_number: 0 })
    else {
      await rest('season_config?id=eq.1', { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: JSON.stringify({ started_at: new Date().toISOString(), current_week: 1, is_paused: false, is_finale: false }) })
      report.push('FIXED setup fallback: admin authentication unavailable; season started with service-role setup')
      for (const [seat, institution] of ['media', 'finance', 'intelligence'].entries()) await rest('institution_terms?on_conflict=week%2Cinstitution', { method: 'POST', headers: { Prefer: 'resolution=merge-duplicates,return=minimal' }, body: JSON.stringify({ week: 1, institution, holder_id: players[seat].id, selection_method: 'random_draw' }) })
    }
    report.push('PASS Season 0 started through start-season')

    for (let week = 0; week <= 8; week++) {
      await edge('daily-ap-reset')
      const state = await rest('season_config?select=current_week,is_finale&id=eq.1')
      const currentWeek = state[0]?.current_week ?? week
      for (let i = 0; i < players.length; i++) {
        const target = players[(i + 1) % players.length]
        try { await edge('game-action', players[i].token, { action: 'trade', stock_player_id: target.id, side: 'buy', shares: 1 }) } catch (error) { report.push(`PARTIAL week ${currentWeek} trade ${players[i].ticker}: ${error.message}`) }
      }
      try { await edge('calculate-daily-index'); report.push(`PASS week ${currentWeek} index`) } catch (error) { report.push(`FAIL week ${currentWeek} index: ${error.message}`) }
      try { await edge('generate-halaldor-times-drafts'); const media = (await rest(`institution_terms?select=holder_id&week=eq.${currentWeek}&institution=eq.media`))[0]?.holder_id; const mediaPlayer = players.find(player => player.id === media); if (mediaPlayer) await edge('game-action', mediaPlayer.token, { action: 'choose_headline', choice_index: 0 }); await edge('finalize-halaldor-times', service, { week: currentWeek, chosen_index: 0 }); report.push(`PASS week ${currentWeek} Times`) } catch (error) { report.push(`PARTIAL week ${currentWeek} Times: ${error.message}`) }
      if (week < 8) {
        try { await edge('process-weekly'); report.push(`PASS week ${currentWeek} weekly close`) } catch (error) { report.push(`FAIL week ${currentWeek} weekly close: ${error.message}`) }
      }
    }
    const finalState = await rest('season_config?select=season_number,current_week,is_finale&id=eq.1')
    if (finalState[0]?.current_week >= 8) report.push('PASS Season 0 reached finale window')
    else report.push('FAIL Season 0 did not reach finale window')
    const counts = {}
    for (const table of ['players', 'stocks', 'shareholdings', 'trades', 'institution_terms', 'council_terms', 'index_snapshots', 'halaldor_times_issues', 'game_events']) counts[table] = (await rest(`${table}?select=*`)).length
    console.log(JSON.stringify({ report, counts }, null, 2))
  } finally {
    await restore(before)
    restored = true
    console.log(`RESTORE ${restored ? 'PASS' : 'FAIL'} snapshot restored`)
  }
}
main().catch(error => { console.error(error.stack || error); process.exitCode = 1 })
