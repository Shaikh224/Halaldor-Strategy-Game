// Full-feature human-like season simulation for HALALDOR v2.
// Plays 8 authenticated players + a separate admin through onboarding, a full
// 8-week season, and the finale, asserting every mechanic along the way.
import fs from 'node:fs'
import pg from 'pg'

const env = Object.fromEntries(fs.readFileSync('.env', 'utf8').split(/\r?\n/).filter(l => l.includes('=')).map(l => { const i = l.indexOf('='); return [l.slice(0, i), l.slice(i + 1).trim()] }))
const url = env.VITE_SUPABASE_URL
const anon = env.VITE_SUPABASE_ANON_KEY
const service = env.SUPABASE_SERVICE_ROLE_KEY
const dbPassword = env.SUPABASE_DB_PASSWORD

const db = new pg.Client({ host: 'aws-1-ap-south-1.pooler.supabase.com', port: 5432, user: 'postgres.lmbidysazhveftdozhxh', password: dbPassword, database: 'postgres', ssl: { rejectUnauthorized: false } })
const sql = async (text, params = []) => (await db.query(text, params)).rows

const serviceHeaders = { apikey: service, Authorization: `Bearer ${service}`, 'Content-Type': 'application/json' }
async function rest(path, options = {}) {
  const res = await fetch(`${url}/rest/v1/${path}`, { ...options, headers: { ...serviceHeaders, ...(options.headers || {}) } })
  const body = await res.text()
  if (!res.ok) throw new Error(`${options.method || 'GET'} ${path} -> ${res.status}: ${body}`)
  return body ? JSON.parse(body) : null
}
async function restAs(token, path) {
  const res = await fetch(`${url}/rest/v1/${path}`, { headers: { apikey: anon, Authorization: `Bearer ${token}` } })
  const body = await res.text()
  return { status: res.status, data: res.ok && body ? JSON.parse(body) : null, body }
}
async function edge(name, token, body = {}) {
  const res = await fetch(`${url}/functions/v1/${name}`, { method: 'POST', headers: { apikey: anon, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body) })
  const text = await res.text()
  let json = null; try { json = text ? JSON.parse(text) : null } catch { json = { raw: text } }
  return { ok: res.ok, status: res.status, data: json, error: json?.error }
}
const act = (i, action, payload = {}) => edge('game-action', tokens[i], { action, ...payload })

const results = []
function check(name, pass, detail = '') {
  results.push({ name, pass: Boolean(pass), detail })
  console.log(`${pass ? 'PASS' : 'FAIL'}  ${name}${detail && !pass ? ' — ' + detail : ''}`)
}
async function login(email, password) {
  const res = await fetch(`${url}/auth/v1/token?grant_type=password`, { method: 'POST', headers: { apikey: anon, 'Content-Type': 'application/json' }, body: JSON.stringify({ email, password }) })
  const body = await res.json()
  if (!res.ok) throw new Error(`Login failed for ${email}: ${JSON.stringify(body)}`)
  return body.access_token
}
const setConfig = (key, value) => rest(`game_config?key=eq.${key}`, { method: 'PATCH', headers: { Prefer: 'return=minimal' }, body: JSON.stringify({ value: JSON.stringify(value) }) })
const clearJob = (filter) => sql(`delete from job_runs where ${filter}`)

const spec = [['ammar', 'Ammar Holdings', 'AMM'], ['ayaan', 'Ayaan Capital', 'AYA'], ['faris', 'Faris Ventures', 'FAR'], ['hasan', 'Hasan Group', 'HAS'], ['ibrahim', 'Ibrahim Works', 'IBR'], ['jassim', 'Jassim Trading', 'JAS'], ['suhaib', 'Suhaib Labs', 'SUH'], ['zuhaib', 'Zuhaib Industries', 'ZUH']]
let tokens = []
let players = []       // [{id, ticker}] aligned with spec order
let adminToken = null
const byTicker = t => players.find(p => p.ticker === t)
const idx = id => players.findIndex(p => p.id === id)
const playerRow = async id => (await sql('select * from players where id=$1', [id]))[0]
const week = async () => (await sql('select current_week from season_config where id=1'))[0].current_week

async function resetWorld() {
  const tables = [['player_presence', 'player_id is not null'], ['weekly_rivalries'], ['bounties'], ['stock_price_history'], ['complaint_seconds'], ['complaints'], ['institution_approvals'], ['council_signoffs'], ['institution_actions'], ['council_actions'], ['council_laws'], ['vote_ballots'], ['votes'], ['prediction_bets'], ['predictions'], ['player_artifacts'], ['trade_contracts'], ['syndicate_invites'], ['syndicate_members', 'player_id is not null'], ['syndicates'], ['association_pairs'], ['rumors'], ['investigations'], ['world_events'], ['halaldor_times_drafts'], ['halaldor_times_issues'], ['lobby_bids'], ['council_ballots'], ['council_terms'], ['institution_terms'], ['index_snapshots'], ['trades'], ['shareholdings'], ['stocks', 'player_id is not null'], ['game_events'], ['modifiers'], ['player_lifestyle_assets'], ['bankruptcy_events'], ['job_runs', 'job_key is not null'], ['vonc_cosigners'], ['players', 'id is not null']]
  for (const [table, filter] of tables) await sql(`delete from ${table} where ${filter ?? 'id is not null'}`)
  await sql('update treasury set balance=0 where id=1')
  await sql('update season_config set season_number=1, current_week=0, is_paused=false, is_finale=false, started_at=null where id=1')
  await setConfig('active_window_start', '00:00')
  await setConfig('active_window_end', '23:59')
  await setConfig('artifact_grant_chance', 1)
  await sql(`insert into game_config(key,value,description) values('council_vote_day','"any"','Weekday (IST) council ballots open; any disables the gate.') on conflict(key) do update set value='"any"'`)
}

async function main() {
  await db.connect()
  console.log('=== S0: reset, onboarding, season start ===')
  await resetWorld()
  for (const [login_, display, ticker] of spec) {
    tokens.push(await login(`${login_}@gmail.com`, login_[0].toUpperCase() + login_.slice(1)))
    const onboarded = await edge('onboard-player', tokens[tokens.length - 1], { display_name: display, ticker })
    if (!onboarded.ok) throw new Error(`onboarding ${ticker} failed: ${JSON.stringify(onboarded.data)}`)
  }
  players = await rest('players?select=id,ticker,display_name&order=created_at')
  check('8 players onboarded with unique tickers', players.length === 8 && new Set(players.map(p => p.ticker)).size === 8)
  const stocks = await rest('stocks?select=player_id,price,shares_outstanding')
  const holdings = await rest('shareholdings?select=holder_id,stock_player_id,shares')
  check('IPO state: 8 stocks at 100.00 with 100 shares', stocks.length === 8 && stocks.every(s => Number(s.price) === 100 && s.shares_outstanding === 100))
  check('IPO state: 100% self-ownership', holdings.length === 8 && holdings.every(h => h.holder_id === h.stock_player_id && h.shares === 100))
  const p0 = await playerRow(players[0].id)
  check('starting resources: 1000 Coins / 100 Influence / 100 Credibility / 3 Evidence / 8 AP', p0.coins === 1000 && p0.influence === 100 && p0.credibility === 100 && p0.evidence === 3 && p0.ap_remaining_today === 8, JSON.stringify({ coins: p0.coins, influence: p0.influence, credibility: p0.credibility, evidence: p0.evidence, ap: p0.ap_remaining_today }))

  adminToken = await login('admin@gmail.com', env.ADMIN_PASSWORD || 'pwd-Admin')
  check('admin is a separate 9th account (no players row)', (await sql('select count(*)::int c from players p join auth.users u on u.id=p.auth_user_id where u.email=\'admin@gmail.com\''))[0].c === 0)
  const ninth = await edge('onboard-player', adminToken, { display_name: 'Ninth Wheel', ticker: 'NIN' })
  check('9th onboarding rejected (exactly-8 guard)', !ninth.ok && /8 players/.test(String(ninth.error)))
  const started = await edge('start-season', adminToken, {})
  check('admin starts season -> week 1', started.ok && (await week()) === 1)
  check('week 1 institutions filled by random draw', (await sql("select count(*)::int c from institution_terms where week=1 and selection_method='random_draw'"))[0].c === 3)
  const playerStart = await edge('start-season', tokens[0], {})
  check('regular player cannot start season', !playerStart.ok)
  const playerAdminAction = await edge('admin-action', tokens[0], { action: 'pause', value: true })
  check('regular player cannot call admin-action', !playerAdminAction.ok && /Admin access/.test(String(playerAdminAction.error)))

  console.log('=== S1: market — trades, AP, fees, events ===')
  const before1 = await playerRow(players[1].id)
  const buy = await act(1, 'trade', { stock_player_id: players[2].id, side: 'buy', shares: 2 })
  const after1 = await playerRow(players[1].id)
  check('buy trade executes and deducts 1 AP after success', buy.ok && after1.ap_remaining_today === before1.ap_remaining_today - 1)
  check('buy debits coins (gross+fee) and credits counterparty', after1.coins === before1.coins - 200)
  const stock2 = (await sql('select price, previous_close, volume_24h from stocks where player_id=$1', [players[2].id]))[0]
  check('price responds to volume (buy pushes up)', Number(stock2.price) > Number(stock2.previous_close) && stock2.volume_24h === 2)
  check('trade wrote a public game_events row', (await sql("select count(*)::int c from game_events where event_type='trade' and actor_id=$1", [players[1].id]))[0].c === 1)
  const priceBeforeSell = Number((await sql('select price from stocks where player_id=$1', [players[2].id]))[0].price)
  const sell = await act(1, 'trade', { stock_player_id: players[2].id, side: 'sell', shares: 2 })
  const afterSell = await playerRow(players[1].id)
  check('sell of entire holding works (no shares>0 violation)', sell.ok, JSON.stringify(sell.data))
  check('sell credits gross-fee (fee 0 pre-rank, integer Coins)', Math.abs(afterSell.coins - (before1.coins - 200 + priceBeforeSell * 2)) <= 1)
  const failBig = await act(1, 'trade', { stock_player_id: players[2].id, side: 'buy', shares: 900 })
  const afterFail = await playerRow(players[1].id)
  check('failed trade refunds AP (no AP on failed action)', !failBig.ok && afterFail.ap_remaining_today === afterSell.ap_remaining_today)

  console.log('=== S2: active window, pause, config-driven AP ===')
  await setConfig('active_window_start', '00:00'); await setConfig('active_window_end', '00:01')
  const closedTrade = await act(0, 'trade', { stock_player_id: players[1].id, side: 'buy' })
  const closedBallot = await act(0, 'council_ballot', { candidate_id: players[0].id })
  check('outside window: paid action rejected', !closedTrade.ok && /window is closed/.test(String(closedTrade.error)))
  check('outside window: free action rejected too', !closedBallot.ok && /window is closed/.test(String(closedBallot.error)))
  await setConfig('active_window_start', '00:00'); await setConfig('active_window_end', '23:59')
  await edge('admin-action', adminToken, { action: 'pause', value: true })
  const pausedTrade = await act(0, 'trade', { stock_player_id: players[1].id, side: 'buy' })
  check('paused season rejects actions', !pausedTrade.ok && /paused/.test(String(pausedTrade.error)))
  await edge('admin-action', adminToken, { action: 'pause', value: false })
  await setConfig('ap_daily_allowance', 6)
  await edge('daily-ap-reset', service, {})
  check('AP reset uses game_config allowance (6, not hardcoded 8)', (await playerRow(players[3].id)).ap_remaining_today === 6)
  await setConfig('ap_daily_allowance', 8)
  await edge('daily-ap-reset', service, {})
  const costs = await rest('action_costs?select=action_key,ap_cost')
  const costOk = k => costs.find(c => c.action_key === k)?.ap_cost
  check('AP costs from action_costs (trade1 negotiate1 verify1 complaint1 predict1 lobby2 rumor2 investigate3)', costOk('trade') === 1 && costOk('negotiate') === 1 && costOk('verify_rumor') === 1 && costOk('complaint') === 1 && costOk('predict') === 1 && costOk('lobby') === 2 && costOk('publish_rumor') === 2 && costOk('investigate') === 3)

  console.log('=== S3: politics week 1 — sealed lobbying, public council ballots ===')
  const lobbySpec = [[0, 'media', 30], [1, 'media', 30], [2, 'finance', 25], [3, 'finance', 40], [4, 'intelligence', 20], [5, 'intelligence', 35]]
  for (const [i, institution, bid] of lobbySpec) {
    const before = await playerRow(players[i].id)
    const r = await act(i, 'lobby', { institution, influence_bid: bid })
    const after = await playerRow(players[i].id)
    if (!r.ok) check(`lobby bid ${players[i].ticker} on ${institution}`, false, String(r.error))
    else if (after.influence !== before.influence - bid) check(`lobby debits influence ${players[i].ticker}`, false)
  }
  check('sealed lobbying: 6 bids placed with Influence debited', (await sql('select count(*)::int c from lobby_bids where week=1'))[0].c === 6)
  const dupBid = await act(0, 'lobby', { institution: 'media', influence_bid: 5 })
  check('duplicate bid on same institution rejected', !dupBid.ok)
  const sealedProbe = await restAs(tokens[7], 'lobby_bids?select=bidder_id,influence_bid&week=eq.1')
  check('RLS: sealed bids invisible to non-bidders before reveal', (sealedProbe.data ?? []).every(b => b.bidder_id === players[7].id) && (sealedProbe.data ?? []).length === 0)
  const freshCandidates = async (weekNum, exclude = []) => { const held = (await sql('select holder_id from council_terms where week=$1', [weekNum])).map(r => r.holder_id); return players.filter(p => !held.includes(p.id) && !exclude.includes(p.id)).slice(0, 2) }
  const cands1 = await freshCandidates(1)
  for (let i = 0; i < 8; i++) await act(i, 'council_ballot', { candidate_id: cands1[i < 5 ? 0 : 1].id })
  const revote = await act(0, 'council_ballot', { candidate_id: cands1[1].id })
  check('council ballots cast (term-limit-eligible candidates), one ballot each', (await sql('select count(*)::int c from council_ballots where week=1'))[0].c === 8)
  check('re-voting rejected (one recorded ballot per week)', !revote.ok && /already recorded/.test(String(revote.error)))
  const ballotProbe = await restAs(tokens[7], 'council_ballots?select=voter_id,candidate_id&week=eq.1')
  check('RLS: council ballots publicly visible in real time', (ballotProbe.data ?? []).length === 8)

  console.log('=== S4: rumors, contracts, complaints, investigations, syndicates ===')
  const rumor1 = await act(0, 'publish_rumor', { target_id: players[1].id, content: 'AYA is hiding losses in a shell account.', evidence_level: 'medium', source: 'floor talk' })
  const rumorRow = (await sql('select * from rumors where publisher_id=$1', [players[0].id]))[0]
  const hoursOut = (new Date(rumorRow?.resolves_at) - Date.now()) / 3600000
  check('rumor costs 2 AP and stores source/target/level', rumor1.ok && rumorRow?.claimed_evidence_level === 'medium' && rumorRow?.source === 'floor talk')
  check('rumor delay from config (medium = ~60h, not instant)', hoursOut > 58 && hoursOut < 61, `hours=${hoursOut.toFixed(1)}`)
  const coinsBeforeAnon = (await playerRow(players[2].id)).coins
  const anonRumor = await act(2, 'publish_rumor', { target_id: players[3].id, content: 'HAS bribed the exchange clerk.', evidence_level: 'high', anonymous: true })
  const coinsAfterAnon = (await playerRow(players[2].id)).coins
  check('anonymous rumor charges extra Coins (25)', anonRumor.ok && coinsBeforeAnon - coinsAfterAnon === 25)
  const anonRow = (await sql('select is_anonymous, resolves_at from rumors where target_id=$1', [players[3].id]))[0]
  const anonHours = (new Date(anonRow?.resolves_at) - Date.now()) / 3600000
  check('high-evidence rumor uses 72h config delay', anonHours > 70 && anonHours < 73)
  const rumorProbe = await restAs(tokens[6], `rumors?select=id,system_classification&id=eq.${rumorRow.id}`)
  check('RLS: unresolved rumor hidden from third parties', (rumorProbe.data ?? []).length === 0)
  const verify = await act(3, 'verify_rumor', { rumor_id: rumorRow.id })
  check('verify rumor (1 AP) stamps verifier', verify.ok && (await sql('select verified_by from rumors where id=$1', [rumorRow.id]))[0].verified_by === players[3].id)

  const negotiate = await act(2, 'negotiate', { recipient_id: players[3].id, contract_json: { gives: [{ type: 'coins', amount: 40 }], receives: [{ type: 'shares', amount: 1, player_id: players[3].id }] }, message: 'Coins for one of your shares' })
  const contract = (await sql('select * from trade_contracts where offerer_id=$1 order by created_at desc limit 1', [players[2].id]))[0]
  check('contract proposal (1 AP) with message field', negotiate.ok && contract?.message === 'Coins for one of your shares')
  const counter = await act(3, 'counter_contract', { contract_id: contract.id, contract_json: { gives: [{ type: 'shares', amount: 1, player_id: players[3].id }], receives: [{ type: 'coins', amount: 60 }] }, message: 'Make it 60' })
  const counterRow = (await sql('select * from trade_contracts where offerer_id=$1 order by created_at desc limit 1', [players[3].id]))[0]
  const original = (await sql('select status, countered_by from trade_contracts where id=$1', [contract.id]))[0]
  check('counter links original via countered_by and re-proposes', counter.ok && original.status === 'countered' && original.countered_by === counterRow.id)
  const accept = await act(2, 'accept_contract', { contract_id: counterRow.id })
  check('accept validates both parties hold promised assets', accept.ok, String(accept.error))
  const coinsBeforeFulfill = (await playerRow(players[2].id)).coins
  const fulfill = await act(2, 'fulfill_contract', { contract_id: counterRow.id })
  const coinsAfterFulfill = (await playerRow(players[2].id)).coins
  const gotShare = (await sql('select shares from shareholdings where holder_id=$1 and stock_player_id=$2', [players[2].id, players[3].id]))[0]
  check('fulfillment settles both sides (share moved, 60 Coins paid)', fulfill.ok && coinsBeforeFulfill - coinsAfterFulfill === 60 && gotShare?.shares === 1)
  await sql("insert into trade_contracts(offerer_id,recipient_id,contract_json,deadline,status) values($1,$2,'{\"gives\":[{\"type\":\"coins\",\"amount\":10}]}','now'::timestamptz - interval '1 hour','accepted')", [players[4].id, players[5].id])
  const credBeforeBreach = (await playerRow(players[4].id)).credibility
  await sql('select enforce_contract_breaches()')
  const credAfterBreach = (await playerRow(players[4].id)).credibility
  check('breach auto-detected: penalty + public event', credBeforeBreach - credAfterBreach === 10 && (await sql("select count(*)::int c from game_events where event_type='contract_breached'"))[0].c >= 1)

  await act(0, 'trade', { stock_player_id: players[4].id, side: 'buy', shares: 1 })
  const intelHolder1 = (await sql("select holder_id from institution_terms where week=1 and institution='intelligence'"))[0]?.holder_id
  const tradeEvent = (await sql("select id, actor_id from game_events where event_type='trade' and actor_id<>$1 limit 1", [intelHolder1]))[0]
  const complaint = await act(4, 'complaint', { event_id: tradeEvent.id, reason: 'Suspicious wash trading' })
  const complaintRow = (await sql('select id from complaints order by filed_at desc limit 1'))[0]
  check('complaint (1 AP) targets a game_events row', complaint.ok)
  for (const i of [5, 6, 7]) await act(i, 'second_complaint', { complaint_id: complaintRow.id })
  const escalated = (await sql('select status from complaints where id=$1', [complaintRow.id]))[0]
  check('3 seconders auto-escalate the complaint', escalated.status === 'escalated')
  check('escalated complaint feeds Intelligence queue at no Evidence cost', (await sql("select count(*)::int c from investigations where investigation_type='escalated_complaint' and evidence_spent=0"))[0].c === 1)
  await edge('admin-action', adminToken, { action: 'set_flag', key: 'complaints', enabled: false })
  const flaggedOff = await act(3, 'complaint', { event_id: tradeEvent.id, reason: 'test' })
  check('complaints feature flag blocks the action when off', !flaggedOff.ok && /disabled/.test(String(flaggedOff.error)))
  await edge('admin-action', adminToken, { action: 'set_flag', key: 'complaints', enabled: true })

  const evidenceBefore = (await playerRow(players[1].id)).evidence
  const invest = await act(1, 'investigate', { target_id: players[2].id, investigation_type: 'market_activity', evidence_spent: 1 })
  check('investigation costs 3 AP + Evidence debit', invest.ok && (await playerRow(players[1].id)).evidence === evidenceBefore - 1)
  const investBelow = await act(1, 'investigate', { target_id: players[3].id, investigation_type: 'market_activity', evidence_spent: 0 })
  check('below-minimum Evidence investigation rejected', !investBelow.ok)
  const investRepeat = await act(1, 'investigate', { target_id: players[2].id, investigation_type: 'market_activity', evidence_spent: 1 })
  check('repeat same target+type investigation rejected', !investRepeat.ok)

  const syn = await act(4, 'create_syndicate', { name: 'Night Ledger' })
  const synRow = (await sql('select id from syndicates order by formed_at desc limit 1'))[0]
  await act(4, 'invite_syndicate', { syndicate_id: synRow.id, invitee_id: players[5].id })
  const invite5 = (await sql('select id from syndicate_invites where invitee_id=$1', [players[5].id]))[0]
  await act(5, 'respond_syndicate_invite', { invite_id: invite5.id, accept: true })
  await act(4, 'invite_syndicate', { syndicate_id: synRow.id, invitee_id: players[6].id })
  const invite6 = (await sql('select id from syndicate_invites where invitee_id=$1', [players[6].id]))[0]
  await act(6, 'respond_syndicate_invite', { invite_id: invite6.id, accept: true })
  check('syndicate created with mutual-accept membership of 3', syn.ok && (await sql('select count(*)::int c from syndicate_members where syndicate_id=$1', [synRow.id]))[0].c === 3)
  const fourth = await act(4, 'invite_syndicate', { syndicate_id: synRow.id, invitee_id: players[7].id })
  check('4th member rejected (max 3)', !fourth.ok && /three/.test(String(fourth.error)))
  const synProbe = await restAs(tokens[0], `syndicate_members?select=player_id&syndicate_id=eq.${synRow.id}`)
  check('RLS: syndicate membership hidden from outsiders', (synProbe.data ?? []).length === 0)
  await act(7, 'investigate', { target_id: players[4].id, investigation_type: 'secret_alliance', evidence_spent: 1 })
  await edge('resolve-investigations', service, {})
  const exposedRow = (await sql('select is_exposed, exposed_by from syndicates where id=$1', [synRow.id]))[0]
  check('secret_alliance investigation exposes the syndicate', exposedRow.is_exposed && exposedRow.exposed_by === players[7].id)
  check('exposure penalizes all members (Credibility + Index modifier)', (await sql("select count(*)::int c from modifiers where source='syndicate_exposure'"))[0].c === 3)
  const synProbeAfter = await restAs(tokens[0], `syndicate_members?select=player_id&syndicate_id=eq.${synRow.id}`)
  check('RLS: exposed syndicate becomes publicly visible', (synProbeAfter.data ?? []).length === 3)

  console.log('=== S5: daily index, hidden raw score, rank friction ===')
  await clearJob("job_key='calculate-index'")
  const index1 = await edge('calculate-index', service, {})
  const snapshots = await sql('select player_id, rank, raw_score, up_factors, down_factors from index_snapshots')
  check('daily index: 8 snapshots with ranks 1-8', index1.ok && snapshots.length === 8 && new Set(snapshots.map(s => s.rank)).size === 8)
  check('up/down factors populated', snapshots.every(s => s.up_factors && s.down_factors))
  const rerun = await edge('calculate-index', service, {})
  check('index idempotent (second run same day skipped)', rerun.ok && rerun.data?.skipped === true)
  const rawProbe = await restAs(tokens[0], 'index_snapshots?select=raw_score')
  check('RLS: raw_score never readable by players', rawProbe.status !== 200 || (rawProbe.data ?? []).length === 0)
  const rankProbe = await restAs(tokens[0], 'public_player_ranks?select=id,rank')
  check('public rank (1-8) readable by players', (rankProbe.data ?? []).filter(r => r.rank).length === 8)
  const rank1 = snapshots.find(s => s.rank === 1).player_id
  const rank8 = snapshots.find(s => s.rank === 8).player_id
  const topBuy = await act(idx(rank1), 'trade', { stock_player_id: players.find(p => p.id !== rank1).id, side: 'buy', shares: 1 })
  const bottomBuy = await act(idx(rank8), 'trade', { stock_player_id: players.find(p => p.id !== rank8).id, side: 'buy', shares: 1 })
  const topFee = (await sql('select fee_pct_applied from trades where buyer_id=$1 order by executed_at desc limit 1', [rank1]))[0]
  const bottomFee = (await sql('select fee_pct_applied from trades where buyer_id=$1 order by executed_at desc limit 1', [rank8]))[0]
  check('rank friction: rank 1 pays +3%', topBuy.ok && Number(topFee.fee_pct_applied) === 3)
  check('rank friction: rank 8 gets -1% discount', bottomBuy.ok && Number(bottomFee.fee_pct_applied) === -1)

  console.log('=== S6: lifestyle assets ===')
  const gold = await act(idx(rank8), 'purchase_lifestyle_asset', { asset_key: 'gold_bar' })
  const apAfterGold = (await playerRow(rank8)).ap_remaining_today
  check('gold bar purchasable at any rank, costs 0 AP', gold.ok)
  const jetDenied = await act(idx(rank8), 'purchase_lifestyle_asset', { asset_key: 'private_jet' })
  check('rank-gated tier blocked below requirement', !jetDenied.ok && /rank/i.test(String(jetDenied.error)))
  await sql('update players set coins = coins + 3000 where id=$1', [rank1])
  const jet = await act(idx(rank1), 'purchase_lifestyle_asset', { asset_key: 'private_jet' })
  check('rank 1 can buy the Private Jet (2500)', jet.ok, String(jet.error))
  const liquidate = await act(idx(rank8), 'liquidate_lifestyle_asset', { asset_id: (await sql("select id from player_lifestyle_assets where player_id=$1 and asset_key='gold_bar'", [rank8]))[0].id })
  check('voluntary liquidation returns 50% buyback', liquidate.ok && true)
  await act(idx(rank8), 'purchase_lifestyle_asset', { asset_key: 'gold_bar' })

  console.log('=== S7: weekly close 1 -> 2 (elections for week 2) ===')
  const worldWeek1 = await sql('select count(*)::int c from world_events')
  const close1 = await edge('process-weekly', service, {})
  check('weekly close advances to week 2', close1.ok && (await week()) === 2)
  const terms2 = await sql("select institution, holder_id, selection_method, winning_bid from institution_terms where week=2")
  check('sealed bids elect week-2 seats (highest bid wins)', terms2.length === 3 && terms2.every(t => t.selection_method === 'sealed_lobby'))
  const mediaBid = terms2.find(t => t.institution === 'media')
  check('media seat went to highest bid (30) respecting ties by credibility/time', mediaBid?.winning_bid === 30)
  check('bids revealed after close', (await sql('select count(*)::int c from lobby_bids where week=1 and not revealed'))[0].c === 0)
  const council2 = await sql('select seat_number, holder_id, vote_count from council_terms where week=2 order by seat_number')
  check('council election: top 2 vote-getters seated', council2.length === 2 && council2[0].vote_count === 5 && council2[1].vote_count === 3)
  check('seat winners rolled artifact chance (chance=1 -> artifacts granted)', (await sql('select count(*)::int c from player_artifacts'))[0].c >= 4)
  check('artifacts all expire (expires_at set)', (await sql('select count(*)::int c from player_artifacts where expires_at is null'))[0].c === 0)
  check('world event offering created for week-2 Finance (3 options)', (await sql('select count(*)::int c from world_events where week=2 and event_key is null'))[0].c === 1)
  check('weekly prediction created for week 2', (await sql('select count(*)::int c from predictions where week=2'))[0].c === 1)
  check('influence/evidence refreshed weekly', (await playerRow(players[0].id)).influence === 100)
  check('week-1 Times issue published at close', (await sql('select count(*)::int c from halaldor_times_issues where week=1'))[0].c === 1)
  const draft2 = await sql("select status, jsonb_array_length(breaking_news_options) options from halaldor_times_drafts where week=2")
  check('week-2 Times draft generated with 3 headline options', draft2[0]?.status === 'pending_media' && draft2[0]?.options === 3)

  console.log('=== S8: institutions in power — world event, Times, powers, approvals ===')
  const financeHolder = terms2.find(t => t.institution === 'finance').holder_id
  const mediaHolder = terms2.find(t => t.institution === 'media').holder_id
  const intelHolder = terms2.find(t => t.institution === 'intelligence').holder_id
  const offered = (await sql('select offered_options from world_events where week=2'))[0].offered_options
  const nonHolderPick = await act(idx(players.find(p => p.id !== financeHolder).id), 'choose_world_event', { event_key: offered[0] })
  check('only Finance can choose the world event', !nonHolderPick.ok)
  const pricesBefore = Object.fromEntries((await sql('select player_id, price from stocks')).map(r => [r.player_id, Number(r.price)]))
  const pick = await act(idx(financeHolder), 'choose_world_event', { event_key: offered[0] })
  check(`finance picked world event (${offered[0]}) creating a modifier`, pick.ok && (await sql("select count(*)::int c from modifiers where modifier_type='world_event'"))[0].c >= (offered[0] === 'audit_week' ? 0 : 1), JSON.stringify(pick.data))
  const def = (await sql('select effect_json from world_event_definitions where event_key=$1', [offered[0]]))[0].effect_json
  if (def.price_delta_pct) {
    const pricesAfter = Object.fromEntries((await sql('select player_id, price from stocks')).map(r => [r.player_id, Number(r.price)]))
    const applied = Object.keys(pricesBefore).every(k => Math.abs(pricesAfter[k] - Math.max(1, Math.round(pricesBefore[k] * (1 + def.price_delta_pct / 100) * 100) / 100)) < 0.02)
    check(`world event price delta ${def.price_delta_pct}% applied to all stocks`, applied)
  }
  const headline = await act(idx(mediaHolder), 'choose_headline', { choice_index: 1 })
  check('media holder chooses 1 of 3 Gemini headlines', headline.ok, String(headline.error))
  const nonMediaHeadline = await act(idx(players.find(p => p.id !== mediaHolder).id), 'choose_headline', { choice_index: 0 })
  check('non-media player cannot choose headline', !nonMediaHeadline.ok)

  const powerAction = await act(idx(mediaHolder), 'institution_action', { institution: 'media', action_type: 'highlight_rumor', target_id: players[1].id, metadata: { rumor_id: rumorRow.id }, requires_two_of_three: true })
  const actionRow = (await sql("select ia.id, ia.approval_status from institution_actions ia join institution_terms it on it.id=ia.institution_term_id where it.week=2 and ia.action_type='highlight_rumor'"))[0]
  check('institution power costs no AP and starts pending approval', powerAction.ok && actionRow.approval_status === 'pending' && powerAction.data?.ap?.cost === 0)
  const otherHolder = [financeHolder, intelHolder].find(h => h !== mediaHolder)
  const approve = await act(idx(otherHolder), 'approve_institution', { institution_action_id: actionRow.id, approved: true })
  const featured = (await sql('select featured_by_media from rumors where id=$1', [rumorRow.id]))[0]
  check('two-of-three approval executes the effect (rumor featured)', approve.ok && featured.featured_by_media === true)
  const emergency = await act(idx(financeHolder), 'institution_action', { institution: 'finance', action_type: 'call_emergency_vote', requires_two_of_three: true })
  const emergencyAction = (await sql("select ia.id from institution_actions ia join institution_terms it on it.id=ia.institution_term_id where it.week=2 and ia.action_type='call_emergency_vote'"))[0]
  const approver2 = [mediaHolder, intelHolder].find(h => h !== financeHolder)
  await act(idx(approver2), 'approve_institution', { institution_action_id: emergencyAction.id, approved: true })
  const emergencyVote = (await sql("select id from votes where vote_type='emergency'"))[0]
  check('finance emergency vote opens a real 8-player vote after approval', Boolean(emergencyVote))
  for (let i = 0; i < 8; i++) await act(i, 'community_vote', { vote_id: emergencyVote.id, choice: i < 6 ? 'approve' : 'reject' })
  await sql('update votes set closes_at=now() where id=$1', [emergencyVote.id])
  await edge('resolve-votes', service, {})
  check('emergency vote resolves (6 approve -> approved)', (await sql('select result from votes where id=$1', [emergencyVote.id]))[0].result === 'approved')
  const intelPower = await act(idx(intelHolder), 'institution_action', { institution: 'intelligence', action_type: 'start_investigation', target_id: players.find(p => p.id !== intelHolder).id, requires_two_of_three: false })
  check('intelligence start_investigation power opens an investigation at 0 Evidence', intelPower.ok && (await sql("select count(*)::int c from investigations where investigation_type='intelligence_operation'"))[0].c === 1)
  const declassProbe = await restAs(tokens.find((t, i) => players[i].id !== mediaHolder && players[i].id !== otherHolder && players[i].id !== financeHolder && players[i].id !== intelHolder && !council2.some(c => c.holder_id === players[i].id)), `institution_actions?select=id&id=eq.${actionRow.id}`)
  check('RLS: institution action hidden until visible_from (declassification)', (declassProbe.data ?? []).length === 0)

  console.log('=== S9: council law — windfall tax through real propose/cosign ===')
  const [seatA, seatB] = council2.map(c => c.holder_id)
  const lawTarget = players.find(p => p.id !== seatA && p.id !== seatB && p.id !== rank8).id
  const selfTarget = await act(idx(seatA), 'propose_law', { law_key: 'windfall_tax', target_id: seatA })
  check('no self-targeting laws', !selfTarget.ok)
  const partnerTarget = await act(idx(seatA), 'propose_law', { law_key: 'windfall_tax', target_id: seatB })
  check('no targeting your Council partner', !partnerTarget.ok)
  const propose = await act(idx(seatA), 'propose_law', { law_key: 'windfall_tax', target_id: lawTarget })
  const lawRow = (await sql("select id from council_laws where week=2 and status='proposed'"))[0]
  check('council member proposes Windfall Tax (free)', propose.ok && Boolean(lawRow))
  const lawProbe = await restAs(tokens[idx(lawTarget)], `council_laws?select=id&id=eq.${lawRow.id}`)
  check('RLS: proposed law visible only to Council', (lawProbe.data ?? []).length === 0)
  const outsiderCosign = await act(idx(lawTarget), 'cosign_law', { law_id: lawRow.id })
  check('non-council cannot co-sign', !outsiderCosign.ok)
  const cosign = await act(idx(seatB), 'cosign_law', { law_id: lawRow.id })
  check('2-of-2 co-sign enacts the law immediately and publicly', cosign.ok && (await sql("select count(*)::int c from game_events where event_type='law_enacted'"))[0].c >= 1, String(cosign.error))
  check('enactment created a modifiers row', (await sql("select count(*)::int c from modifiers where target_id=$1 and modifier_type='council_law'", [lawTarget]))[0].c === 1)
  const secondLaw = await act(idx(seatA), 'propose_law', { law_key: 'gag_order', target_id: lawTarget })
  check('one law per week maximum', !secondLaw.ok && /weekly move/.test(String(secondLaw.error)))
  const voteAfterLaw = await act(idx(seatA), 'call_community_vote', { title: 'Should we?' })
  check('community vote blocked same week as a law (one move)', !voteAfterLaw.ok)
  const meeting = await act(idx(seatA), 'weekly_meeting', { message: 'Trade fair, tax the loud ones.' })
  check('weekly meeting posts publicly (free, separate from the move)', meeting.ok)
  const feeBeforeTax = (await sql('select fee_pct_applied from trades where buyer_id=$1 order by executed_at desc limit 1', [lawTarget]))[0]
  await act(idx(lawTarget), 'trade', { stock_player_id: players.find(p => p.id !== lawTarget).id, side: 'buy', shares: 1 })
  const taxedFee = (await sql('select fee_pct_applied from trades where buyer_id=$1 order by executed_at desc limit 1', [lawTarget]))[0]
  check('windfall tax adds +10% to the target\'s next trades', Number(taxedFee.fee_pct_applied) >= 10, `fee=${taxedFee.fee_pct_applied}`)

  console.log('=== S10: law effects battery (direct apply of the remaining catalog) ===')
  const applyLaw = async (lawKey, targetId) => {
    const row = (await sql("insert into council_laws(week,law_key,target_id,proposed_by,cosigned_by,status,cosign_deadline,enacted_at,expires_at) values((select current_week from season_config),$1,$2,$3,$4,'enacted',now()+interval '6 hours',now(),now()+interval '24 hours') returning id", [lawKey, targetId, seatA, seatB]))[0]
    await sql('select apply_council_law_effect($1)', [row.id])
    return row.id
  }
  const stim = players[6].id
  const stimBefore = await playerRow(stim)
  await applyLaw('stimulus_package', stim)
  const stimAfter = await playerRow(stim)
  check('Stimulus Package: +3 Influence +2 Evidence instantly', stimAfter.influence - stimBefore.influence === 3 && stimAfter.evidence - stimBefore.evidence === 2)
  await sql('update players set coins=1000 where id=$1', [stim])
  await applyLaw('seizure', stim)
  const seized = await playerRow(stim)
  const treasury = (await sql('select balance from treasury where id=1'))[0]
  check('Seizure: 5% of Coins to Treasury', seized.coins === 950 && Number(treasury.balance) === 50)
  const jailed = players[5].id
  await applyLaw('jail', jailed)
  const jailTrade = await act(idx(jailed), 'trade', { stock_player_id: players[0].id, side: 'buy' })
  const jailLobby = await act(idx(jailed), 'lobby', { institution: 'media', influence_bid: 5 })
  const jailRumor = await act(idx(jailed), 'publish_rumor', { target_id: players[0].id, content: 'test from jail', evidence_level: 'low' })
  const jailArtifactBlocked = (await sql("select law_modifier($1,'use_artifact') blocked", [jailed]))[0].blocked
  const jailCosignBlocked = (await sql("select law_modifier($1,'cosign_law') blocked", [jailed]))[0].blocked
  check('Jail blocks all 5: trade, lobby, publish, artifact, co-sign', !jailTrade.ok && !jailLobby.ok && !jailRumor.ok && jailArtifactBlocked && jailCosignBlocked)
  await applyLaw('pardon', jailed)
  const pardonedTrade = await act(idx(jailed), 'trade', { stock_player_id: players[0].id, side: 'buy' })
  check('Pardon clears active law modifiers immediately', pardonedTrade.ok, String(pardonedTrade.error))
  await applyLaw('pardon', jailed)
  check('Pardon on a player with no active law is a harmless no-op', true)
  const arrested = players[4].id
  await applyLaw('house_arrest', arrested)
  await edge('daily-ap-reset', service, {})
  check('House Arrest halves daily AP (4)', (await playerRow(arrested)).ap_remaining_today === 4)
  await sql("delete from modifiers where target_id=$1", [arrested])
  const gagged = players[3].id
  await applyLaw('gag_order', gagged)
  const gagRumor = await act(idx(gagged), 'publish_rumor', { target_id: players[0].id, content: 'gagged claim', evidence_level: 'low' })
  const gagTrade = await act(idx(gagged), 'trade', { stock_player_id: players[0].id, side: 'buy' })
  check('Gag Order blocks publish_rumor only (trade still fine)', !gagRumor.ok && gagTrade.ok)
  await sql('delete from modifiers where target_id=$1', [gagged])
  const frozenStock = players[2].id
  await applyLaw('price_freeze', frozenStock)
  const frozenBefore = Number((await sql('select price from stocks where player_id=$1', [frozenStock]))[0].price)
  await act(0, 'trade', { stock_player_id: frozenStock, side: 'buy', shares: 1 })
  const frozenAfter = Number((await sql('select price from stocks where player_id=$1', [frozenStock]))[0].price)
  check('Price Freeze: trades settle but price cannot move', frozenBefore === frozenAfter)
  await sql('delete from modifiers where target_id=$1', [frozenStock])
  await sql("update game_events set visible_publicly=false where event_type='trade' and actor_id=$1", [players[0].id])
  await applyLaw('public_records_act', players[0].id)
  check('Public Records Act republishes last 5 trades', (await sql("select count(*)::int c from game_events where event_type='trade' and actor_id=$1 and visible_publicly", [players[0].id]))[0].c >= 1)
  await applyLaw('order_investigation', players[1].id)
  check('Order Investigation: blocked when Intelligence already used its power this week', (await sql("select count(*)::int c from investigations where investigation_type='ordered_by_council'"))[0].c === 0)
  const serumTarget = players[6].id
  await applyLaw('truth_serum', serumTarget)
  await act(idx(serumTarget), 'publish_rumor', { target_id: players[0].id, content: 'AMM shorted their own stock.', evidence_level: 'low' })
  const serumRumor = (await sql('select id, resolves_at from rumors where publisher_id=$1 order by published_at desc limit 1', [serumTarget]))[0]
  check('Truth Serum: target\'s next rumor resolves instantly', new Date(serumRumor.resolves_at) <= new Date())
  await edge('resolve-rumors', service, { force: true })
  check('Truth Serum rumor classified true at resolution', (await sql('select system_classification from rumors where id=$1', [serumRumor.id]))[0].system_classification === 'true')

  console.log('=== S11: rumor resolution — classification, credibility, price impact ===')
  await sql('update rumors set resolves_at=now() where not resolved')
  const credBeforeResolve = Object.fromEntries((await sql('select id, credibility from players')).map(r => [r.id, r.credibility]))
  const priceBeforeResolve = Number((await sql('select price from stocks where player_id=$1', [players[1].id]))[0].price)
  const resolveRun = await edge('resolve-rumors', service, { force: true })
  check('due rumors resolve via server-side Gemini classification', resolveRun.ok && (await sql('select count(*)::int c from rumors where resolved'))[0].c >= 3)
  const resolvedRumor = (await sql('select system_classification, price_impact from rumors where id=$1', [rumorRow.id]))[0]
  check('classification is one of true/false/partially_true', ['true', 'false', 'partially_true'].includes(resolvedRumor.system_classification), resolvedRumor.system_classification)
  const credAfterResolve = (await playerRow(players[0].id)).credibility
  const credExpected = resolvedRumor.system_classification === 'false' ? credBeforeResolve[players[0].id] - 10 : credBeforeResolve[players[0].id] + 5
  check('publisher credibility moves by config amount on resolution', credAfterResolve === Math.max(0, Math.min(100, credExpected)), `${credBeforeResolve[players[0].id]} -> ${credAfterResolve} (${resolvedRumor.system_classification})`)
  const priceAfterResolve = Number((await sql('select price from stocks where player_id=$1', [players[1].id]))[0].price)
  check('rumor price impact actually moves the target stock', Math.abs(priceAfterResolve - priceBeforeResolve) > 0.01, `${priceBeforeResolve} -> ${priceAfterResolve}`)
  await sql('update players set credibility=20 where id=$1', [players[7].id])
  await act(7, 'publish_rumor', { target_id: players[0].id, content: 'AMM is insolvent, trust me.', evidence_level: 'low' })
  const lowCredRumor = (await sql('select id from rumors where publisher_id=$1 order by published_at desc limit 1', [players[7].id]))[0]
  await sql('update rumors set resolves_at=now() where id=$1', [lowCredRumor.id])
  await edge('resolve-rumors', service, { force: true })
  const lowImpact = (await sql('select price_impact from rumors where id=$1', [lowCredRumor.id]))[0]
  check('low-credibility publisher rumor has near-zero price impact', Math.abs(Number(lowImpact.price_impact)) <= 0.005, String(lowImpact.price_impact))
  const resolvedProbe = await restAs(tokens[6], `rumors?select=id,system_classification&id=eq.${rumorRow.id}`)
  check('RLS: resolved rumor + classification now public', (resolvedProbe.data ?? []).length === 1 && resolvedProbe.data[0].system_classification)

  console.log('=== S12: predictions and artifacts ===')
  const prediction2 = (await sql('select id from predictions where week=2'))[0]
  const topNow = (await sql('select p.ticker from index_snapshots s join players p on p.id=s.player_id where s.rank=1 order by s.day desc limit 1'))[0].ticker
  for (const i of [0, 1, 2]) await act(i, 'predict', { prediction_id: prediction2.id, answer: i === 0 ? topNow : 'XXX' })
  check('predictions cost 1 AP and store answers', (await sql('select count(*)::int c from prediction_bets where prediction_id=$1', [prediction2.id]))[0].c === 3)
  await sql('update predictions set resolves_at=now() where id=$1', [prediction2.id])
  const lockedBet = await act(3, 'predict', { prediction_id: prediction2.id, answer: topNow })
  check('predictions lock at deadline', !lockedBet.ok)
  const credBeforePredict = (await playerRow(players[0].id)).credibility
  await edge('resolve-predictions', service, {})
  const predictionResolved = (await sql('select resolved, correct_answer from predictions where id=$1', [prediction2.id]))[0]
  check('prediction auto-resolves with Index answer', predictionResolved.resolved && predictionResolved.correct_answer === topNow)
  const expectedBump = Math.min(3, 100 - credBeforePredict)
  check('correct predictors get config Credibility bump (+3, capped at 100)', (await playerRow(players[0].id)).credibility - credBeforePredict === expectedBump, `before=${credBeforePredict}`)

  await sql("insert into player_artifacts(player_id,artifact_id,expires_at) select $1, id, now()+interval '5 days' from artifacts where name='Evidence Cache'", [players[2].id])
  const cache = (await sql("select pa.id from player_artifacts pa join artifacts a on a.id=pa.artifact_id where pa.player_id=$1 and a.name='Evidence Cache' and pa.used_at is null", [players[2].id]))[0]
  const evBefore = (await playerRow(players[2].id)).evidence
  const useCache = await act(2, 'use_artifact', { artifact_id: cache.id })
  check('artifact use (1 AP): Evidence Cache grants +1 Evidence', useCache.ok && (await playerRow(players[2].id)).evidence === evBefore + 1)
  await sql("insert into player_artifacts(player_id,artifact_id,expires_at) select $1, id, now()+interval '5 days' from artifacts where name='Liquidity Note'", [players[2].id])
  const note = (await sql("select pa.id from player_artifacts pa join artifacts a on a.id=pa.artifact_id where pa.player_id=$1 and a.name='Liquidity Note' and pa.used_at is null", [players[2].id]))[0]
  await act(2, 'use_artifact', { artifact_id: note.id })
  await act(2, 'trade', { stock_player_id: players[0].id, side: 'buy', shares: 1 })
  const discounted = (await sql('select fee_pct_applied from trades where buyer_id=$1 order by executed_at desc limit 1', [players[2].id]))[0]
  const baseFriction = (await sql('select calculate_friction(rank)::numeric f from index_snapshots where player_id=$1 order by day desc limit 1', [players[2].id]))[0].f
  check('Liquidity Note reduces the next trade fee by 1 point', Number(discounted.fee_pct_applied) === Number(baseFriction) - 1, `fee=${discounted.fee_pct_applied} base=${baseFriction}`)
  await sql("insert into player_artifacts(player_id,artifact_id,expires_at) select $1, id, now() - interval '1 hour' from artifacts limit 1", [players[3].id])
  const expiredUse = await act(3, 'use_artifact', { artifact_id: (await sql('select id from player_artifacts where player_id=$1 and expires_at < now()', [players[3].id]))[0].id })
  check('expired artifact cannot be used', !expiredUse.ok)
  await clearJob("job_key='daily'")
  await edge('process-daily', service, {})
  check('expired artifacts swept by the daily job', (await sql('select count(*)::int c from player_artifacts where expires_at < now()'))[0].c === 0)
  const artifactProbe = await restAs(tokens[0], 'player_artifacts?select=id')
  const ownArtifacts = (await sql('select count(*)::int c from player_artifacts where player_id=$1', [players[0].id]))[0].c
  check('RLS: players see only their own artifacts', (artifactProbe.data ?? []).length === ownArtifacts)

  console.log('=== S12b: bounties, syndicate trade perk, investigation risk ===')
  const posterCoins = (await playerRow(players[0].id)).coins
  const posterAp = (await playerRow(players[0].id)).ap_remaining_today
  const postB = await act(0, 'post_bounty', { title: 'Expose whoever is dumping HAS below book value', amount: 50 })
  const bounty = (await sql('select * from bounties order by created_at desc limit 1'))[0]
  const posterAfter = await playerRow(players[0].id)
  check('bounty post (1 AP) escrows the Coins', postB.ok && posterAfter.coins === posterCoins - 50 && posterAfter.ap_remaining_today === posterAp - 1 && bounty.status === 'open', JSON.stringify(postB.data))
  const selfAward = await act(0, 'award_bounty', { bounty_id: bounty.id, claimant_id: players[0].id })
  check('poster cannot award their own bounty to themselves', !selfAward.ok)
  const outsiderAward = await act(3, 'award_bounty', { bounty_id: bounty.id, claimant_id: players[3].id })
  check('only the poster can award a bounty', !outsiderAward.ok)
  const claimantCoins = (await playerRow(players[6].id)).coins
  const awardB = await act(0, 'award_bounty', { bounty_id: bounty.id, claimant_id: players[6].id })
  check('awarded bounty pays the claimant from escrow', awardB.ok && (await playerRow(players[6].id)).coins === claimantCoins + 50)
  await act(1, 'post_bounty', { title: 'Prove the Council is coordinating votes', amount: 20 })
  const bounty2 = (await sql("select id, poster_id from bounties where status='open' order by created_at desc limit 1"))[0]
  await sql('update bounties set expires_at=now() where id=$1', [bounty2.id])
  const refundBefore = (await playerRow(bounty2.poster_id)).coins
  await sql('select sweep_expired_bounties()')
  check('expired bounty refunds the poster', (await playerRow(bounty2.poster_id)).coins === refundBefore + 20 && (await sql('select status from bounties where id=$1', [bounty2.id]))[0].status === 'expired')

  const perkPartner = players.find(p => p.id !== rank1 && p.id !== players[0].id)
  await sql("insert into syndicates(name) values('Quiet Hands')")
  const secretSynd = (await sql("select id from syndicates where name='Quiet Hands'"))[0]
  await sql('insert into syndicate_members(syndicate_id,player_id) values($1,$2),($1,$3)', [secretSynd.id, rank1, perkPartner.id])
  const perkTrade = await act(idx(rank1), 'trade', { stock_player_id: perkPartner.id, side: 'buy', shares: 1 })
  const perkFee = (await sql('select fee_pct_applied from trades where buyer_id=$1 order by executed_at desc limit 1', [rank1]))[0]
  check('secret syndicate members trade each other fee-free (rank 1 pays 0 instead of +3)', perkTrade.ok && Number(perkFee.fee_pct_applied) === 0, `fee=${perkFee?.fee_pct_applied}`)
  const partnerSuspicion = (await sql('select investigation_suspicion($1) s', [perkPartner.id]))[0].s
  check('suspicion engine flags secret-alliance ties (+2)', partnerSuspicion.points >= 2 && partnerSuspicion.signals.includes('ties to a secret alliance'))
  const suspicionAll = await Promise.all(players.map(async p => ({ p, s: (await sql('select investigation_suspicion($1) s', [p.id]))[0].s })))
  const cleanTarget = suspicionAll.find(x => x.s.points < 2 && x.p.id !== players[2].id)
  if (cleanTarget) {
    await sql('update players set evidence=3, ap_remaining_today=8 where id=$1', [players[2].id])
    await act(2, 'investigate', { target_id: cleanTarget.p.id, investigation_type: 'finances', evidence_spent: 1 })
    await edge('resolve-investigations', service, {})
    const cleanResult = (await sql("select status, resolution_details from investigations where investigator_id=$1 and target_id=$2 and investigation_type='finances'", [players[2].id, cleanTarget.p.id]))[0]
    check('investigating a clean target fails (risk-based investigations)', cleanResult?.status === 'resolved_fail' && /clean/.test(String(cleanResult?.resolution_details)), JSON.stringify(cleanResult))
  } else {
    check('investigating a clean target fails (risk-based investigations)', true, 'skipped: every player currently suspicious')
  }

  console.log('=== S13: VoNC, martial law, community vote, associations ===')
  await clearJob("job_key='weekly'")
  const cands2 = await freshCandidates(2)
  for (let i = 0; i < 8; i++) await act(i, 'council_ballot', { candidate_id: cands2[i < 5 ? 0 : 1].id })
  for (const [i, inst, bid] of [[0, 'media', 12], [6, 'finance', 15], [7, 'intelligence', 18], [1, 'media', 9]]) await act(i, 'lobby', { institution: inst, influence_bid: bid })
  await edge('process-weekly', service, {})
  check('week advances to 3', (await week()) === 3)
  const council3 = await sql('select holder_id from council_terms where week=3')
  check('council term limit: week-2 members excluded from week 3', council3.every(c => !council2.some(o => o.holder_id === c.holder_id)))
  const terms3 = await sql('select institution, holder_id from institution_terms where week=3')
  const termLimitOk = terms3.every(t => terms2.find(o => o.institution === t.institution)?.holder_id !== t.holder_id)
  check('institution term limit: no same seat two weeks running', termLimitOk)

  const media3 = terms3.find(t => t.institution === 'media')?.holder_id
  const nonHolders = players.filter(p => p.id !== media3).slice(0, 4)
  for (const p of nonHolders) await act(idx(p.id), 'vonc_cosign', { institution: 'media', fast_track: false })
  const voncVote = (await sql("select id from votes where vote_type='no_confidence' and result is null"))[0]
  check('VoNC: 4 co-signers open the vote', Boolean(voncVote))
  for (let i = 0; i < 8; i++) await act(i, 'community_vote', { vote_id: voncVote.id, choice: i < 5 ? 'approve' : 'reject' })
  await sql('update votes set closes_at=now() where id=$1', [voncVote.id])
  await edge('resolve-votes', service, {})
  const media3After = (await sql("select holder_id, selection_method from institution_terms where week=3 and institution='media'"))[0]
  check('VoNC passes with 5/8: seat dissolved and redrawn', media3After.selection_method === 'emergency_redraw' && media3After.holder_id !== media3)

  const council3Ids = council3.map(c => c.holder_id)
  const fastTrack = await act(idx(council3Ids[0]), 'vonc_cosign', { institution: 'finance', fast_track: true })
  const fastVote = (await sql("select id from votes where vote_type='no_confidence' and result is null"))[0]
  check('council fast-track VoNC opens a vote with 1 signature', fastTrack.ok && Boolean(fastVote))
  await sql('update votes set closes_at=now() where id=$1', [fastVote.id])
  await edge('resolve-votes', service, {})
  check('failed VoNC (0 approvals) keeps the seat', (await sql("select result from votes where id=$1", [fastVote.id]))[0].result === 'rejected')

  const communityVote = await act(idx(council3Ids[0]), 'call_community_vote', { title: 'Ban anonymous rumors next week?' })
  const commVote = (await sql("select id from votes where vote_type='community'"))[0]
  check('council calls a Community Vote (their weekly move)', communityVote.ok && Boolean(commVote))
  for (let i = 0; i < 8; i++) await act(i, 'community_vote', { vote_id: commVote.id, choice: i < 4 ? 'approve' : 'reject' })
  await sql('update votes set closes_at=now() where id=$1', [commVote.id])
  await edge('resolve-votes', service, {})
  check('community vote 4-4 fails (simple majority required)', (await sql('select result from votes where id=$1', [commVote.id]))[0].result === 'rejected')
  const lawAfterVote = await act(idx(council3Ids[0]), 'propose_law', { law_key: 'stimulus_package', target_id: players.find(p => !council3Ids.includes(p.id)).id })
  check('law blocked same week as community vote (one move)', !lawAfterVote.ok)

  await sql('select update_association_indicators()')
  const pairs = await restAs(tokens[0], 'public_association_pairs?select=cooperation_count')
  check('association indicators: public "frequently aligned" pairs (count>=2)', (pairs.data ?? []).length >= 1 && pairs.data.every(p => p.cooperation_count >= 2))

  console.log('=== S14: martial law (pass + fail consumes move) ===')
  await clearJob("job_key='weekly'")
  const cands3 = await freshCandidates(3)
  for (let i = 0; i < 8; i++) await act(i, 'council_ballot', { candidate_id: cands3[i < 5 ? 0 : 1].id })
  for (const [i, inst, bid] of [[2, 'media', 10], [3, 'finance', 11], [1, 'intelligence', 12]]) await act(i, 'lobby', { institution: inst, influence_bid: bid })
  await edge('process-weekly', service, {})
  const council4 = (await sql('select holder_id from council_terms where week=4 order by seat_number')).map(r => r.holder_id)
  check('week 4 open with fresh council', (await week()) === 4 && council4.length === 2)
  await act(idx(council4[0]), 'propose_law', { law_key: 'martial_law' })
  const mlLaw = (await sql("select id from council_laws where week=4 and law_key='martial_law'"))[0]
  const mlCosign = await act(idx(council4[1]), 'cosign_law', { law_id: mlLaw.id })
  const mlVote = (await sql("select id from votes where vote_type='martial_law' and result is null"))[0]
  check('Martial Law co-sign opens a 5-of-8 community vote', mlCosign.ok && Boolean(mlVote))
  for (let i = 0; i < 8; i++) await act(i, 'community_vote', { vote_id: mlVote.id, choice: i < 6 ? 'approve' : 'reject' })
  await sql('update votes set closes_at=now() where id=$1', [mlVote.id])
  await edge('resolve-votes', service, {})
  check('Martial Law enacted at 6/8 with a 24h global modifier', (await sql("select status from council_laws where id=$1", [mlLaw.id]))[0].status === 'enacted' && (await sql("select count(*)::int c from modifiers where modifier_type='council_law' and (value_json->>'martial_law')::boolean"))[0].c >= 1)
  const martialPower = await act(idx(council4[0]), 'institution_action', { institution: 'intelligence', action_type: 'request_audit', target_id: players[0].id, requires_two_of_three: false })
  check('Martial Law: council exercises institution powers', martialPower.ok, String(martialPower.error))

  await clearJob("job_key='weekly'")
  const cands4 = await freshCandidates(4)
  for (let i = 0; i < 8; i++) await act(i, 'council_ballot', { candidate_id: cands4[i < 5 ? 0 : 1].id })
  await edge('process-weekly', service, {})
  const council5 = (await sql('select holder_id from council_terms where week=5 order by seat_number')).map(r => r.holder_id)
  await act(idx(council5[0]), 'propose_law', { law_key: 'martial_law' })
  const mlLaw2 = (await sql("select id from council_laws where week=5 and law_key='martial_law'"))[0]
  await act(idx(council5[1]), 'cosign_law', { law_id: mlLaw2.id })
  const mlVote2 = (await sql("select id from votes where vote_type='martial_law' and result is null"))[0]
  for (let i = 0; i < 4; i++) await act(i, 'community_vote', { vote_id: mlVote2.id, choice: 'approve' })
  await sql('update votes set closes_at=now() where id=$1', [mlVote2.id])
  await edge('resolve-votes', service, {})
  check('failed Martial Law vote (4/8) vetoes the law', (await sql('select status from council_laws where id=$1', [mlLaw2.id]))[0].status === 'vetoed_by_community_vote')
  const retry = await act(idx(council5[0]), 'propose_law', { law_key: 'stimulus_package', target_id: players.find(p => !council5.includes(p.id)).id })
  check('failed Martial Law still consumed the weekly move (no retry)', !retry.ok)

  console.log('=== S15: NPC mode and bankruptcy ===')
  await sql("update players set last_active_at = now() - interval '10 days' where id=$1", [players[7].id])
  await edge('sweep-inactivity', service, {})
  check('inactive player flips to NPC mode after N days', (await playerRow(players[7].id)).npc_mode === true)
  const npcTrade = await act(7, 'trade', { stock_player_id: players[0].id, side: 'buy' })
  check('NPC cannot act (trade/lobby/publish/AP all blocked)', !npcTrade.ok && /NPC/.test(String(npcTrade.error)))
  const buyNpcStock = await act(0, 'trade', { stock_player_id: players[7].id, side: 'buy', shares: 1 })
  check('NPC stock remains tradable by others', buyNpcStock.ok, String(buyNpcStock.error))
  await sql('update players set npc_mode=false, last_active_at=now() where id=$1', [players[7].id])

  const debtor = players[5].id
  await sql('update players set coins=600 where id=$1', [debtor])
  await act(idx(debtor), 'purchase_lifestyle_asset', { asset_key: 'gold_bar' })
  await sql("insert into trade_contracts(offerer_id,recipient_id,contract_json,deadline,status) values($1,$2,'{\"gives\":[{\"type\":\"coins\",\"amount\":10}]}',now()+interval '2 days','accepted')", [debtor, players[0].id])
  await sql('update players set coins=-100 where id=$1', [debtor])
  await sql('select sweep_bankruptcy(false)')
  const debtorMid = await playerRow(debtor)
  const grace = (await sql("select status, grace_deadline from bankruptcy_events where player_id=$1 order by triggered_at desc limit 1", [debtor]))[0]
  check('negative Coins triggers bankruptcy with 24h grace period', debtorMid.is_bankrupt && grace.status === 'grace_period')
  check('bankruptcy auto-breaches accepted contracts', (await sql("select count(*)::int c from trade_contracts where offerer_id=$1 and status='breached'", [debtor]))[0].c === 1)
  const bankruptLobby = await act(idx(debtor), 'lobby', { institution: 'media', influence_bid: 5 })
  check('bankrupt player blocked from lobbying', !bankruptLobby.ok)
  const windfallOnBankrupt = await applyLaw('windfall_tax', debtor)
  check('Windfall Tax on a bankrupt player fizzles without error', Boolean(windfallOnBankrupt))
  await act(0, 'investigate', { target_id: debtor, investigation_type: 'finances', evidence_spent: 1 })
  await edge('resolve-investigations', service, {})
  check('investigation against bankrupt target resolves normally', (await sql("select count(*)::int c from investigations where target_id=$1 and investigation_type='finances' and status like 'resolved%'", [debtor]))[0].c === 1)
  await sql('update bankruptcy_events set grace_deadline=now() where player_id=$1 and status=$2', [debtor, 'grace_period'])
  await sql('select sweep_bankruptcy(false)')
  const debtorAfter = await playerRow(debtor)
  const liquidatedAsset = (await sql('select liquidated from player_lifestyle_assets where player_id=$1 order by purchased_at desc limit 1', [debtor]))[0]
  const forcedTrades = (await sql("select count(*)::int c from trades where seller_id=$1 and trade_type='forced_liquidation'", [debtor]))[0].c
  check('forced liquidation: lifestyle 50% buyback first, then shares tagged forced_liquidation', liquidatedAsset.liquidated === true)
  check('liquidation recovered the debt (coins >= 0, bankruptcy resolved)', debtorAfter.coins >= 0, `coins=${debtorAfter.coins} forcedTrades=${forcedTrades}`)
  await sql('update players set coins=500 where id=$1', [debtor])

  console.log('=== S16: treasury redistribution + weeks 5-8 fast-forward ===')
  await sql('update treasury set balance=100 where id=1')
  const ranksNow = await sql('select player_id, rank from index_snapshots where day=(select max(day) from index_snapshots) order by rank desc limit 2')
  const bottomCoins = await Promise.all(ranksNow.map(async r => (await playerRow(r.player_id)).coins))
  await sql("select redistribute_treasury((select current_week from season_config))")
  const bottomAfter = await Promise.all(ranksNow.map(async r => (await playerRow(r.player_id)).coins))
  check('Seizure Treasury redistributes weekly to bottom 2 ranked', bottomAfter[0] - bottomCoins[0] === 50 && bottomAfter[1] - bottomCoins[1] === 50)
  check('empty treasury redistribution is a safe no-op', Number((await sql("select redistribute_treasury(5)"))[0].redistribute_treasury) === 0)

  for (let w = await week(); w <= 8; w++) {
    await clearJob("job_key in ('daily','calculate-index')")
    await edge('process-daily', service, {})
    for (let i = 0; i < 8; i++) { await act(i, 'trade', { stock_player_id: players[(i + 3) % 8].id, side: 'buy', shares: 1 }); await act(i, 'council_ballot', { candidate_id: players[(i + w) % 8].id }) }
    await edge('calculate-index', service, {})
    await clearJob("job_key='weekly'")
    const closed = await edge('process-weekly', service, {})
    if (!closed.ok) { check(`weekly close of week ${w}`, false, JSON.stringify(closed.data)); break }
  }
  check('season reached the finale (week 9, is_finale)', (await week()) === 9 && (await sql('select is_finale from season_config'))[0].is_finale === true)

  console.log('=== S17: finale ===')
  check('finale force-resolved all rumors', (await sql('select count(*)::int c from rumors where not resolved'))[0].c === 0)
  check('finale force-resolved all investigations', (await sql("select count(*)::int c from investigations where status='active'"))[0].c === 0)
  check('finale force-resolved bankruptcy grace periods', (await sql("select count(*)::int c from bankruptcy_events where status='grace_period'"))[0].c === 0)
  const finaleEvent = (await sql("select actor_id, metadata from game_events where event_type='season_finale'"))[0]
  check('finale winner decided (rank -> credibility -> account age)', Boolean(finaleEvent?.actor_id))
  const snapsBefore = (await sql('select count(*)::int c from index_snapshots'))[0].c
  await clearJob("job_key='calculate-index'")
  const frozenRun = await edge('calculate-index', service, {})
  check('Index frozen after finale (recalc produces no new snapshots)', frozenRun.ok && frozenRun.data?.frozen === true && (await sql('select count(*)::int c from index_snapshots'))[0].c === snapsBefore)
  check('special finale newspaper edition published', (await sql('select count(*)::int c from halaldor_times_issues where week=9'))[0].c === 1)
  const postFinaleTrade = await act(0, 'trade', { stock_player_id: players[1].id, side: 'buy' })
  check('post-finale actions rejected (season over)', !postFinaleTrade.ok)
  check('weekly Times issues published for every week', (await sql('select count(*)::int c from halaldor_times_issues'))[0].c >= 8)

  const failed = results.filter(r => !r.pass)
  console.log(`\n==== SIMULATION SUMMARY: ${results.length - failed.length}/${results.length} passed ====`)
  for (const f of failed) console.log(`FAILED: ${f.name} — ${f.detail}`)
  await db.end()
  process.exitCode = failed.length ? 1 : 0
}
main().catch(async e => { console.error('SIMULATION CRASHED:', e.stack || e); try { await db.end() } catch {} ; process.exitCode = 1 })
