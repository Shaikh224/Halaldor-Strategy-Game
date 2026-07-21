import { readFile } from 'node:fs/promises'
import { existsSync } from 'node:fs'

const files = [
  'supabase/functions/onboard-player/index.ts', 'supabase/functions/game-action/index.ts',
  'supabase/functions/process-weekly/index.ts', 'supabase/functions/calculate-index/index.ts',
  'src/AppLive.tsx', 'src/SystemsPanel.tsx', 'src/lib/game.ts', 'src/AdminPanel.tsx', 'supabase/migrations/0015_breach_and_artifact_rules.sql', 'supabase/migrations/0024_community_votes.sql', 'supabase/functions/resolve-votes/index.ts', 'supabase/migrations/0025_vonc_flow.sql', 'supabase/migrations/0026_times_media_selection.sql', 'supabase/migrations/0027_institution_action_flow.sql', 'supabase/migrations/0028_artifact_use.sql', 'supabase/migrations/0029_action_flag_guard.sql', 'supabase/migrations/0030_contract_lifecycle.sql', 'supabase/migrations/0031_syndicates_associations.sql', 'supabase/migrations/0032_world_event_selection.sql'
]
const source = (await Promise.all(files.map(file => readFile(file, 'utf8')))).join('\\n')
const assertions = {
  '8-player onboarding cap': source.includes('(count ?? 0) >= 8'),
  'server AP consumption': source.includes("consume_action_points"),
  'transactional trade': source.includes("execute_trade"),
  'sealed lobby debit': source.includes('place_lobby_bid'),
  'weekly governance': source.includes('close_weekly_governance'),
  'law co-sign path': source.includes('cosign_council_law'),
  'artifact grant path': source.includes('grant_random_artifact'),
  'contract breach path': source.includes('enforce_contract_breaches'),
  'daily Index freeze': source.includes('is_finale'),
  'admin control surface': existsSync('src/AdminPanel.tsx'),
  'no old fixture module': !existsSync('src/App.tsx'),
  'auth session listener': source.includes('onAuthStateChange'),
  'action response diagnostics': source.includes('game-action body'),
  'live player action forms': source.includes('publish_rumor') && source.includes('start_investigation') && source.includes('prediction_id'),
  'Times finalization function': existsSync('supabase/functions/finalize-halaldor-times/index.ts'),
  'community vote resolver': source.includes('resolve_due_community_votes') && source.includes('community_vote'),
  'VoNC flow': source.includes('open_vonc_vote') && source.includes('resolve_vonc_vote'),
  'Media selection guard': source.includes('choose_times_headline') && source.includes('headline-picks'),
  'Institution approval flow': source.includes('create_institution_action') && source.includes('approve_institution_action'),
  'Artifact use path': source.includes('use_artifact') && source.includes('Use artifact'),
  'Feature flag guard': source.includes('required_flag') && source.includes('feature_flags'),
  'Contract lifecycle': source.includes('propose_contract') && source.includes('counter_contract') && source.includes('reject_contract'),
  'Syndicate association path': source.includes('create_syndicate') && source.includes('update_association_indicators'),
  'World event selection': source.includes('choose_world_event') && source.includes('offered_options'),
  'Profile notifications': source.includes('PublicProfile') && source.includes('NotificationBell'),
}
const failures = Object.entries(assertions).filter(([, passed]) => !passed).map(([name]) => name)
if (failures.length) { console.error(`Week 0 gate failed: ${failures.join(', ')}`); process.exit(1) }
console.log(`Week 0 gate passed: ${Object.keys(assertions).length} critical invariants present. Live Supabase execution still requires a configured project.`)




