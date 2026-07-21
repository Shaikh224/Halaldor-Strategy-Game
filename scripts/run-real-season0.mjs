import fs from 'node:fs'

const env = Object.fromEntries(fs.readFileSync('.env', 'utf8').split(/\r?\n/).filter(line => line && line.includes('=')).map(line => { const i = line.indexOf('='); return [line.slice(0, i), line.slice(i + 1).trim()] }))
const url = env.SUPABASE_URL || env.VITE_SUPABASE_URL
const anon = env.SUPABASE_ANON_KEY || env.VITE_SUPABASE_ANON_KEY
const service = env.SUPABASE_SERVICE_ROLE_KEY || env.VITE_SUPABASE_SERVICE_ROLE_KEY
const serviceHeaders = { apikey: service, Authorization: `Bearer ${service}`, 'Content-Type': 'application/json' }
const anonHeaders = { apikey: anon, 'Content-Type': 'application/json' }
const playersSpec = [['ammar', 'Ammar Holdings', 'AMM'], ['ayaan', 'Ayaan Capital', 'AYA'], ['faris', 'Faris Ventures', 'FAR'], ['hasan', 'Hasan Group', 'HAS'], ['ibrahim', 'Ibrahim Works', 'IBR'], ['jassim', 'Jassim Trading', 'JAS'], ['suhaib', 'Suhaib Labs', 'SUH'], ['zuhaib', 'Zuhaib Industries', 'ZUH']]

async function rest(path, options = {}, headers = serviceHeaders) {
  const response = await fetch(`${url}/rest/v1/${path}`, { ...options, headers: { ...headers, ...(options.headers || {}) } })
  const text = await response.text()
  if (!response.ok) throw new Error(`${options.method || 'GET'} ${path} -> ${response.status}: ${text}`)
  return text ? JSON.parse(text) : null
}
async function edge(name, token = service, body = {}) {
  const response = await fetch(`${url}/functions/v1/${name}`, { method: 'POST', headers: { apikey: token === service ? service : anon, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body) })
  const text = await response.text()
  if (!response.ok) throw new Error(`${name} -> ${response.status}: ${text}`)
  return text ? JSON.parse(text) : null
}
async function clear(table, filter = 'id=not.is.null') { await rest(`${table}?${filter}`, { method: 'DELETE' }) }
async function action(index, name, payload, tokens) { return edge('game-action', tokens[index], { action: name, ...payload }) }
async function main() {
  const resetTables = [['complaint_seconds'], ['complaints'], ['institution_approvals'], ['council_signoffs'], ['institution_actions'], ['council_actions'], ['council_laws'], ['vote_ballots'], ['votes'], ['prediction_bets'], ['predictions'], ['player_artifacts'], ['trade_contracts'], ['syndicate_invites'], ['syndicate_members', 'player_id=not.is.null'], ['syndicates'], ['association_pairs'], ['rumors'], ['investigations'], ['world_events'], ['halaldor_times_drafts'], ['halaldor_times_issues'], ['lobby_bids'], ['council_ballots'], ['council_terms'], ['institution_terms'], ['index_snapshots'], ['trades'], ['shareholdings'], ['stocks', 'player_id=not.is.null'], ['game_events'], ['modifiers'], ['player_lifestyle_assets'], ['bankruptcy_events'], ['job_runs', 'job_key=not.is.null'], ['vonc_cosigners'], ['players', 'auth_user_id=not.is.null']]
  for (const [table, filter] of resetTables) await clear(table, filter)
  await rest('treasury?id=eq.1', { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: JSON.stringify({ balance: 0 }) })
  await rest('season_config', { method: 'POST', headers: { Prefer: 'resolution=merge-duplicates,return=minimal' }, body: JSON.stringify({ id: 1, season_number: 0, current_week: 0, is_paused: false, is_finale: false, started_at: null }) })
  for (const [key, value] of [['active_window_start', '00:00'], ['active_window_end', '23:59']]) await rest(`game_config?key=eq.${key}`, { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: JSON.stringify({ value: JSON.stringify(value) }) })
  const tokens = []
  for (const [login, display, ticker] of playersSpec) {
    const loginResponse = await fetch(`${url}/auth/v1/token?grant_type=password`, { method: 'POST', headers: anonHeaders, body: JSON.stringify({ email: `${login}@gmail.com`, password: login[0].toUpperCase() + login.slice(1) }) })
    const loginBody = await loginResponse.json()
    if (!loginResponse.ok) throw new Error(`${login} login failed`)
    tokens.push(loginBody.access_token)
    await edge('onboard-player', loginBody.access_token, { display_name: display, ticker })
  }
  console.log('ONBOARDING 8/8 PASS')
  await rest('season_config?id=eq.1', { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: JSON.stringify({ started_at: new Date().toISOString(), current_week: 1 }) })
  const getPlayers = () => rest('players?select=id,ticker&order=created_at')
  const run = name => edge(name)
  let players = await getPlayers()
  for (let i = 0; i < 8; i++) await action(i, 'trade', { stock_player_id: players[(i + 1) % 8].id, side: 'buy', shares: 1 }, tokens)
  for (let i = 0; i < 4; i++) await action(i, 'lobby', { institution: 'finance', influence_bid: 20 + i * 10 }, tokens)
  for (let i = 0; i < 8; i++) await action(i, 'council_ballot', { candidate_id: players[i % 2].id }, tokens)
  await action(0, 'publish_rumor', { target_id: players[1].id, content: 'AMM is quietly controlling the market.', evidence_level: 'medium' }, tokens)
  await action(1, 'investigate', { target_id: players[2].id, investigation_type: 'market_activity', evidence_spent: 1 }, tokens)
  await action(2, 'negotiate', { recipient_id: players[3].id, contract_json: { gives: [{ type: 'coins', amount: 25 }], receives: [] }, message: 'Real Season 0 offer' }, tokens)
  await action(4, 'create_syndicate', { name: 'Real Season 0 Syndicate' }, tokens)
  const syndicate = (await rest('syndicates?select=id&order=formed_at.desc&limit=1'))[0]
  players = await getPlayers()
  await action(4, 'invite_syndicate', { syndicate_id: syndicate.id, invitee_id: players[5].id }, tokens)
  console.log('WEEK 1 PLAYER ACTIONS PASS')
  for (let week = 1; week <= 8; week++) {
    await clear('job_runs', 'job_key=in.(daily,calculate-index)')
    await run('process-daily')
    if (week > 1) {
      players = await getPlayers()
      for (let i = 0; i < 8; i++) await action(i, 'trade', { stock_player_id: players[(i + 1) % 8].id, side: 'buy', shares: 1 }, tokens)
    }
    await clear('job_runs', 'job_key=eq.calculate-index')
    await run('calculate-index')
    await run('process-weekly')
    console.log(`WEEK ${week} PASS`)
  }
  for (const [key, value] of [['active_window_start', '18:00'], ['active_window_end', '23:59']]) await rest(`game_config?key=eq.${key}`, { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: JSON.stringify({ value: JSON.stringify(value) }) })
  const season = await rest('season_config?select=season_number,current_week,is_finale,is_paused')
  const counts = {}
  for (const table of ['players', 'stocks', 'shareholdings', 'trades', 'trade_contracts', 'rumors', 'investigations', 'syndicates', 'syndicate_invites', 'lobby_bids', 'council_ballots', 'institution_terms', 'council_terms', 'player_artifacts', 'halaldor_times_drafts', 'halaldor_times_issues']) counts[table] = (await rest(`${table}?select=*`)).length
  console.log(JSON.stringify({ season, counts }, null, 2))
}
main().catch(error => { console.error(error.stack || error); process.exitCode = 1 })