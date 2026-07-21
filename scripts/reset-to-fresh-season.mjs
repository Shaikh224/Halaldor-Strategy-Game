// Resets the live game to a clean pre-season state with all 8 players
// onboarded, real-play configs restored, and the season ready for the admin to
// start from the control room.
import fs from 'node:fs'
import pg from 'pg'

const env = Object.fromEntries(fs.readFileSync('.env', 'utf8').split(/\r?\n/).filter(l => l.includes('=')).map(l => { const i = l.indexOf('='); return [l.slice(0, i), l.slice(i + 1).trim()] }))
const url = env.VITE_SUPABASE_URL
const anon = env.VITE_SUPABASE_ANON_KEY
const db = new pg.Client({ host: 'aws-1-ap-south-1.pooler.supabase.com', port: 5432, user: 'postgres.lmbidysazhveftdozhxh', password: env.SUPABASE_DB_PASSWORD, database: 'postgres', ssl: { rejectUnauthorized: false } })
const sql = async (text, params = []) => (await db.query(text, params)).rows
const spec = [['ammar', 'Ammar Holdings', 'AMM'], ['ayaan', 'Ayaan Capital', 'AYA'], ['faris', 'Faris Ventures', 'FAR'], ['hasan', 'Hasan Group', 'HAS'], ['ibrahim', 'Ibrahim Works', 'IBR'], ['jassim', 'Jassim Trading', 'JAS'], ['suhaib', 'Suhaib Labs', 'SUH'], ['zuhaib', 'Zuhaib Industries', 'ZUH']]

async function main() {
  await db.connect()
  const tables = [['player_presence', 'player_id is not null'], ['weekly_rivalries'], ['bounties'], ['stock_price_history'], ['complaint_seconds'], ['complaints'], ['institution_approvals'], ['council_signoffs'], ['institution_actions'], ['council_actions'], ['council_laws'], ['vote_ballots'], ['votes'], ['prediction_bets'], ['predictions'], ['player_artifacts'], ['trade_contracts'], ['syndicate_invites'], ['syndicate_members', 'player_id is not null'], ['syndicates'], ['association_pairs'], ['rumors'], ['investigations'], ['world_events'], ['halaldor_times_drafts'], ['halaldor_times_issues'], ['lobby_bids'], ['council_ballots'], ['council_terms'], ['institution_terms'], ['index_snapshots'], ['trades'], ['shareholdings'], ['stocks', 'player_id is not null'], ['game_events'], ['modifiers'], ['player_lifestyle_assets'], ['bankruptcy_events'], ['job_runs', 'job_key is not null'], ['vonc_cosigners'], ['players', 'id is not null']]
  for (const [table, filter] of tables) await sql(`delete from ${table} where ${filter ?? 'id is not null'}`)
  await sql('update treasury set balance=0 where id=1')
  await sql('update season_config set season_number=1, current_week=0, is_paused=false, is_finale=false, started_at=null where id=1')
  // 6:00 PM - 11:59 PM IST; the server check reads these in active_window_tz.
  await sql(`update game_config set value='"18:00"' where key='active_window_start'`)
  await sql(`update game_config set value='"23:59"' where key='active_window_end'`)
  await sql(`update game_config set value='0.35' where key='artifact_grant_chance'`)
  await sql(`update game_config set value='8' where key='ap_daily_allowance'`)
  await sql(`insert into game_config(key,value,description) values('council_vote_day','"Sun"','Weekday (IST) council ballots open; any disables the gate.') on conflict(key) do update set value='"Sun"'`)
  if (process.argv.includes('--no-onboard')) {
    const state = await sql('select (select count(*) from players) players, (select current_week from season_config) week')
    console.log('CLEAN SLATE:', JSON.stringify(state[0]), '- players onboard themselves; admin starts the season once all 8 are in')
    await db.end()
    return
  }
  for (const [login, display, ticker] of spec) {
    const res = await fetch(`${url}/auth/v1/token?grant_type=password`, { method: 'POST', headers: { apikey: anon, 'Content-Type': 'application/json' }, body: JSON.stringify({ email: `${login}@gmail.com`, password: login[0].toUpperCase() + login.slice(1) }) })
    const token = (await res.json()).access_token
    const onboard = await fetch(`${url}/functions/v1/onboard-player`, { method: 'POST', headers: { apikey: anon, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ display_name: display, ticker }) })
    if (!onboard.ok) throw new Error(`${ticker}: ${await onboard.text()}`)
    console.log(`${ticker} onboarded`)
  }
  const state = await sql('select (select count(*) from players) players, (select count(*) from stocks) stocks, (select current_week from season_config) week')
  console.log('READY:', JSON.stringify(state[0]), '- admin can now press Start Season')
  await db.end()
}
main().catch(e => { console.error(e); process.exitCode = 1 })
