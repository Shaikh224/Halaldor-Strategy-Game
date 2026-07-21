import { readFile, readdir } from 'node:fs/promises'
import { existsSync } from 'node:fs'

const required = ['players','stocks','shareholdings','game_events','modifiers','index_snapshots','institution_terms','lobby_bids','council_terms','council_laws','artifacts','trade_contracts','rumors','investigations','complaints','predictions','world_events','halaldor_times_issues','job_runs']
const migrationFiles = await readdir('supabase/migrations')
const migrationText = (await Promise.all(migrationFiles.filter(file => file.endsWith('.sql')).map(file => readFile(`supabase/migrations/${file}`, 'utf8')))).join('\n')
const functions = ['onboard-player','start-season','game-action','process-daily','process-weekly','resolve-rumors','resolve-investigations','process-complaints','resolve-predictions','generate-halaldor-times','finalize-halaldor-times','calculate-index','admin-action','resolve-votes']
const activeApp = await readFile('src/main.tsx', 'utf8')
const failures = required.filter(table => !migrationText.includes(`create table if not exists ${table}`)).concat(functions.filter(name => !existsSync(`supabase/functions/${name}/index.ts`)).map(name => `function:${name}`)).concat(activeApp.includes("from './AppLive'") ? [] : ['live entrypoint'])
if (failures.length) { console.error(`Phase contract failed: ${failures.join(', ')}`); process.exit(1) }
console.log(`Phase contract passed: ${required.length} tables, ${functions.length} functions, live entrypoint.`)
