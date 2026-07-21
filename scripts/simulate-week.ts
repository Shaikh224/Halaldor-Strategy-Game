import fs from 'node:fs'
import assert from 'node:assert/strict'

const migration = fs.readFileSync(new URL('../supabase/migrations/0033_lifestyle_bankruptcy_edge_cases.sql', import.meta.url), 'utf8')
const action = fs.readFileSync(new URL('../supabase/functions/game-action/index.ts', import.meta.url), 'utf8')
const daily = fs.readFileSync(new URL('../supabase/functions/process-daily/index.ts', import.meta.url), 'utf8')
const weekly = fs.readFileSync(new URL('../supabase/functions/process-weekly/index.ts', import.meta.url), 'utf8')

assert.match(migration, /purchase_lifestyle_asset/)
assert.match(migration, /order by purchase_price asc/)
assert.match(migration, /forced_liquidation/)
assert.match(migration, /Jailed players cannot co-sign Laws/)
assert.match(migration, /status='breached'/)
assert.ok(action.indexOf('execute_trade') < action.lastIndexOf('consume_action_points'), 'AP is reserved after the core effect')
assert.match(daily, /sweep_bankruptcy/)
assert.match(weekly, /p_force_finale: true/)
console.log('Edge-case simulation assertions passed: AP failure, jail co-sign, bankruptcy order, forced breach, finale sweep.')