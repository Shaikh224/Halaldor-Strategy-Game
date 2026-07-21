# HALALDOR v2 — Build Prompt (Simplified Core, Extensible Architecture)

This replaces the v1 build prompt. Core loop: one Index, four resources, one Action Point economy, one unified political layer, everything temporary. Architecture is config-driven and modular so features can be added, removed, or rebalanced without touching the core.

Read `HALALDOR_v2_Design.md` alongside this file — it has the full rules. This file is the schema and phased implementation plan.

---

## Non-Negotiable Constraints

**Stack:** React + Vite, Tailwind, shadcn/ui, Supabase (Postgres, Auth, Edge Functions, Realtime, RLS), Gemini API (server-side only), Vercel/Netlify hosting.

**Design:** Apply `design.md` (Binance-derived trading terminal system) from Phase 0. Mobile-first, 380px baseline. Dark-mode-only. Gold accent, trading green/red, tabular numeric font for all numbers. No AI-slop patterns (no cream/terracotta, no gradient heroes, no decorative emoji, no numbered-marker sequences unless genuinely sequential).

**Game rules (locked — see design doc for full detail):**
- 8 players, 8-week season, no eliminations
- 4 resources only: Coins, Influence, Credibility, Evidence
- 8 Action Points/day, no rollover, spendable only 6:00 PM–11:59 PM
- Two-layer political system: 3 Institutions (Media/Finance/Intelligence) won weekly via sealed Influence lobbying, PLUS a separate 2-seat Council elected weekly by open community vote — Institutions run domain powers, Council runs general votes/meetings/oversight and can sign off on flagged Institution actions
- Everything temporary: institution control 1 week, artifacts expire 1-2 weeks, no permanent role cards, no secret objectives
- Hidden Index formula, public rank only, with daily up/down-factor transparency
- Rank-based friction (higher rank = higher trading tax + stricter investigation threshold; lower rank = cheaper lobbying)
- No push notifications, no WhatsApp — admin handles all external pinging manually
- Admin is also a player, no admin action logging

---

## Architecture Principles (apply throughout every phase)

1. **Config over code.** Every tunable number (AP costs, weekly allowances, Index weights, friction curve parameters, institution power definitions) lives in `game_config`, not hardcoded in Edge Functions. Changing game balance is a row update, not a deploy.
2. **Feature flags per system.** Complaints, syndicates, association indicators, artifacts, world events — each gated by a row in `feature_flags`. Every Edge Function checks its flag before running. Turning a system off should never break the core loop.
3. **Generic modifiers, not bespoke state.** Institution control, artifact effects, rank-based friction, lobbying bonuses — all implemented as rows in one `modifiers` table (`target_id`, `modifier_type`, `value_json`, `expires_at`). The daily processing job resolves active modifiers generically; it does not need to know about every modifier type by name to expire them.
4. **One event log, many readers.** Every meaningful action writes to `game_events`. The Index calculation, activity feed, and complaint system all read from this table — no duplicate state tracking.
5. **Actions are config, not new systems.** A new player-facing action is a new row in `action_costs` (AP cost + handler reference), not a schema change.
6. **Every scheduled job is idempotent.** Re-running the daily or weekly processing job on already-processed data must not double-apply effects (double-charge fees, double-grant artifacts, double-resolve rumors). Guard each step with a check on whether it already ran for that day/week before applying effects — this is what makes admin's "force-trigger any job" recovery button (Phase 11) actually safe to press.

---

## Database Schema (Phase 0 — all tables, extensible core first)

```sql
-- ═══════════════════════════════════════════
-- CONFIG & FLAGS — the extensibility layer
-- ═══════════════════════════════════════════

create table game_config (
  key text primary key,
  value jsonb not null,
  description text,
  updated_at timestamptz default now()
);
-- seed rows: 'ap_daily_allowance' -> 8, 'active_window_start' -> '18:00', 'active_window_end' -> '23:59',
-- 'index_weights' -> {valuation:30, portfolio:20, reputation:20, prediction:10, institution:10, investigation:10},
-- 'influence_weekly_base' -> 100, 'evidence_weekly_base' -> 3,
-- 'friction_curve' -> {rank_1_2: 3.0, rank_3_4: 1.5, rank_5_6: 0, rank_7_8: -1.0} (percent trade fee/discount by rank tier),
-- 'contract_breach_credibility_penalty' -> N, 'seizure_treasury_redistribution' -> 'weekly_to_bottom_2',
-- 'prediction_correct_credibility_bonus' -> N, 'artifact_grant_chance' -> 0.2 (20% chance on winning a seat or a successful investigation)

create table feature_flags (
  key text primary key,
  enabled boolean default true,
  description text
);
-- seed rows: 'syndicates', 'complaints', 'association_indicators', 'artifacts', 'world_events'

create table action_costs (
  action_key text primary key, -- 'trade','negotiate','verify_rumor','complaint','predict','lobby','publish_rumor','investigate'
  ap_cost integer not null,
  requires_flag text references feature_flags(key), -- null if always-on core action
  active boolean default true
);

-- ═══════════════════════════════════════════
-- CORE PLAYER STATE
-- ═══════════════════════════════════════════

create table players (
  id uuid primary key default gen_random_uuid(),
  auth_user_id uuid references auth.users unique,
  display_name text not null,
  ticker text unique not null check (length(ticker) = 3),
  is_admin boolean default false,
  coins integer default 1000,
  influence integer default 100,
  credibility integer default 100,
  evidence integer default 3,
  ap_remaining_today integer default 8,
  ap_last_reset timestamptz default now(),
  last_active_at timestamptz default now(),
  npc_mode boolean default false, -- true when inactivity autopilot kicks in
  created_at timestamptz default now()
);

create table season_config (
  id integer primary key default 1,
  season_number integer default 1,
  started_at timestamptz,
  ends_at timestamptz,
  current_week integer default 0,
  is_paused boolean default false,
  is_finale boolean default false,
  constraint singleton check (id = 1)
);

-- ═══════════════════════════════════════════
-- GENERIC MODIFIER SYSTEM — the key extensibility primitive
-- ═══════════════════════════════════════════

create table modifiers (
  id uuid primary key default gen_random_uuid(),
  target_type text not null, -- 'player','stock','global'
  target_id uuid, -- null if target_type = 'global'
  modifier_type text not null, -- 'institution_control','artifact_effect','rank_friction','lobby_bonus','world_event', extensible
  value_json jsonb not null, -- shape depends on modifier_type, e.g. {seat:'media'} or {trade_fee_pct: 2.5}
  source text, -- what created this modifier, for debugging/audit
  applied_at timestamptz default now(),
  expires_at timestamptz not null
);
-- Daily/weekly processing job queries active modifiers by target and type — new modifier_types
-- require zero schema changes, just a new value_json shape and a reader in the relevant Edge Function.

-- ═══════════════════════════════════════════
-- EVENT LOG — the single source of truth
-- ═══════════════════════════════════════════

create table game_events (
  id uuid primary key default gen_random_uuid(),
  event_type text not null, -- 'trade','rumor_published','rumor_resolved','investigation_opened',
                             -- 'investigation_resolved','lobby_placed','institution_assigned','contract_proposed',
                             -- 'contract_accepted','contract_breached','complaint_filed','complaint_escalated',
                             -- 'prediction_placed','prediction_resolved','world_event_triggered','index_updated'
  actor_id uuid references players(id),
  target_id uuid references players(id),
  metadata jsonb,
  week integer not null,
  visible_publicly boolean default true, -- false for anything still under RLS restriction (e.g. sealed lobby bids pre-reveal)
  created_at timestamptz default now()
);

-- ═══════════════════════════════════════════
-- MARKET
-- ═══════════════════════════════════════════

create table stocks (
  player_id uuid primary key references players(id),
  price numeric(10,2) default 100.00,
  shares_outstanding integer default 100,
  previous_close numeric(10,2) default 100.00,
  volume_24h integer default 0,
  updated_at timestamptz default now()
);

create table shareholdings (
  id uuid primary key default gen_random_uuid(),
  holder_id uuid references players(id),
  stock_player_id uuid references players(id),
  shares integer not null check (shares > 0),
  avg_buy_price numeric(10,2) not null,
  unique(holder_id, stock_player_id)
);

create table trades (
  id uuid primary key default gen_random_uuid(),
  buyer_id uuid references players(id),
  seller_id uuid references players(id),
  stock_player_id uuid references players(id),
  shares integer not null,
  price_per_share numeric(10,2) not null,
  total_coins numeric(12,2) not null,
  fee_pct_applied numeric(5,2) default 0, -- rank-based friction fee captured at execution time
  trade_type text check (trade_type in ('market_buy','market_sell','p2p')),
  executed_at timestamptz default now(),
  week integer not null
);

-- ═══════════════════════════════════════════
-- HALALDOR INDEX
-- ═══════════════════════════════════════════

create table index_snapshots (
  id uuid primary key default gen_random_uuid(),
  player_id uuid references players(id),
  week integer not null,
  day date not null,
  raw_score numeric(10,4) not null, -- hidden from players, admin-visible only
  rank integer not null, -- public
  up_factors jsonb, -- array of {factor, magnitude} shown to the player
  down_factors jsonb,
  calculated_at timestamptz default now(),
  unique(player_id, day)
);

-- ═══════════════════════════════════════════
-- POLITICAL LAYER — unified institutions
-- ═══════════════════════════════════════════

create table institution_terms (
  id uuid primary key default gen_random_uuid(),
  week integer not null,
  institution text not null check (institution in ('media','finance','intelligence')),
  holder_id uuid references players(id),
  selection_method text, -- 'random_draw' (week 1 only) or 'sealed_lobby'
  winning_bid integer, -- influence spent, null if random draw
  created_at timestamptz default now(),
  unique(week, institution)
);

create table lobby_bids (
  id uuid primary key default gen_random_uuid(),
  week integer not null,
  institution text not null,
  bidder_id uuid references players(id),
  influence_bid integer not null,
  placed_at timestamptz default now(),
  revealed boolean default false, -- sealed until week's lobbying period closes
  unique(week, institution, bidder_id)
);

create table institution_actions (
  id uuid primary key default gen_random_uuid(),
  institution_term_id uuid references institution_terms(id),
  actor_id uuid references players(id),
  action_type text not null, -- 'choose_headline','highlight_rumor','interview','postpone_investigation',
                              -- 'call_emergency_vote','choose_world_event','start_investigation','request_audit','use_clue'
  target_id uuid,
  metadata jsonb,
  requires_two_of_three boolean default false,
  requires_council_signoff boolean default false, -- true for e.g. choose_world_event, request_audit
  approval_status text default 'pending', -- 'pending','approved','rejected' — n/a if requires_two_of_three = false
  council_signoff_status text default 'n/a', -- 'n/a','pending','approved' — n/a if requires_council_signoff = false
  visible_from timestamptz,
  created_at timestamptz default now()
);

create table institution_approvals (
  id uuid primary key default gen_random_uuid(),
  institution_action_id uuid references institution_actions(id),
  approver_id uuid references players(id), -- must be one of the other 2 seat holders
  approved boolean not null,
  decided_at timestamptz default now(),
  unique(institution_action_id, approver_id)
);

create table council_signoffs (
  id uuid primary key default gen_random_uuid(),
  institution_action_id uuid references institution_actions(id),
  council_member_id uuid references players(id), -- must hold a council_terms seat that week
  approved boolean not null,
  decided_at timestamptz default now(),
  unique(institution_action_id, council_member_id)
);

-- ═══════════════════════════════════════════
-- COUNCIL — second, elected layer (runs alongside Institutions)
-- ═══════════════════════════════════════════

create table council_terms (
  id uuid primary key default gen_random_uuid(),
  week integer not null,
  seat_number integer not null check (seat_number in (1,2)),
  holder_id uuid references players(id),
  vote_count integer,
  created_at timestamptz default now(),
  unique(week, seat_number)
);

create table council_ballots (
  id uuid primary key default gen_random_uuid(),
  week integer not null,
  voter_id uuid references players(id),
  candidate_id uuid references players(id), -- self-voting allowed
  cast_at timestamptz default now(),
  unique(week, voter_id)
);

create table council_actions (
  id uuid primary key default gen_random_uuid(),
  week integer not null,
  actor_id uuid references players(id), -- must hold a council_terms seat that week
  action_type text not null, -- 'call_community_vote','host_weekly_meeting','sign_off_institution_action','fast_track_vonc','enact_law'
  target_institution_action_id uuid references institution_actions(id), -- null unless sign_off type
  metadata jsonb,
  created_at timestamptz default now()
);

-- Pre-Law catalog — config-driven, extensible: add a new law by inserting a row, no schema change
create table law_definitions (
  law_key text primary key, -- 'windfall_tax','stimulus_package','price_freeze','seizure','gag_order',
                             -- 'truth_serum','propaganda_decree','public_records_act','order_investigation',
                             -- 'jail','house_arrest','pardon','martial_law'
  name text not null,
  category text not null, -- 'economic','social','judicial','capstone'
  description text not null,
  requires_target boolean default true,
  default_duration_hours integer, -- null for instant-effect laws
  requires_community_vote boolean default false, -- true only for martial_law
  effect_json jsonb not null -- template shape consumed by the law-enactment Edge Function
);

create table council_laws (
  id uuid primary key default gen_random_uuid(),
  week integer not null,
  law_key text references law_definitions(law_key),
  target_id uuid references players(id), -- null if requires_target = false
  proposed_by uuid references players(id), -- must hold a council_terms seat that week
  cosigned_by uuid references players(id), -- the other council_terms seat holder
  status text default 'proposed', -- 'proposed','enacted','lapsed','vetoed_by_community_vote'
  community_vote_id uuid references votes(id), -- only set for martial_law
  proposed_at timestamptz default now(),
  cosign_deadline timestamptz not null, -- proposed_at + 6h
  enacted_at timestamptz,
  expires_at timestamptz -- null for instant-effect laws
);

-- ═══════════════════════════════════════════
-- VOTES (community-level: VoNC, emergency, council-called)
-- ═══════════════════════════════════════════

create table votes (
  id uuid primary key default gen_random_uuid(),
  vote_type text not null, -- 'no_confidence','emergency','council_called'
  title text not null,
  description text,
  proposed_by uuid references players(id),
  week integer not null,
  closes_at timestamptz not null,
  result text, -- 'passed','failed','tied'
  metadata jsonb
);

create table vote_ballots (
  id uuid primary key default gen_random_uuid(),
  vote_id uuid references votes(id),
  voter_id uuid references players(id),
  choice text not null, -- 'yes','no','abstain'
  cast_at timestamptz default now(),
  unique(vote_id, voter_id)
);

create table vonc_cosigners (
  id uuid primary key default gen_random_uuid(),
  week integer not null,
  cosigner_id uuid references players(id),
  signed_at timestamptz default now(),
  unique(week, cosigner_id)
);

-- ═══════════════════════════════════════════
-- ARTIFACTS (expiring, replaces v1 permanent cards)
-- ═══════════════════════════════════════════

create table artifacts (
  id uuid primary key default gen_random_uuid(),
  artifact_type text not null,
  rarity text check (rarity in ('common','rare','epic','legendary')),
  name text not null,
  description text not null,
  effect_json jsonb,
  default_duration_days integer default 7
);

create table player_artifacts (
  id uuid primary key default gen_random_uuid(),
  player_id uuid references players(id),
  artifact_id uuid references artifacts(id),
  acquired_at timestamptz default now(),
  expires_at timestamptz not null,
  used_at timestamptz,
  used_on uuid
);

-- ═══════════════════════════════════════════
-- RUMORS (delayed resolution)
-- ═══════════════════════════════════════════

create table rumors (
  id uuid primary key default gen_random_uuid(),
  publisher_id uuid references players(id),
  target_id uuid references players(id),
  content text not null,
  claimed_evidence_level text check (claimed_evidence_level in ('low','medium','high')),
  system_classification text, -- 'true','false','partially_true' — set at resolution, hidden until then
  is_anonymous boolean default false,
  price_impact numeric(5,2),
  published_at timestamptz default now(),
  resolves_at timestamptz not null, -- published_at + 2-3 days
  resolved boolean default false,
  week integer not null,
  featured_by_media boolean default false
);

-- ═══════════════════════════════════════════
-- INVESTIGATIONS
-- ═══════════════════════════════════════════

create table investigations (
  id uuid primary key default gen_random_uuid(),
  investigator_id uuid references players(id),
  target_id uuid references players(id),
  investigation_type text not null,
  evidence_spent integer not null,
  status text default 'active', -- 'active','postponed','resolved_success','resolved_fail'
  evidence_json jsonb,
  resolved_at timestamptz,
  resolution_details text,
  week_opened integer not null,
  week_resolved integer
);

-- ═══════════════════════════════════════════
-- SYNDICATES + ASSOCIATION INDICATORS
-- ═══════════════════════════════════════════

create table syndicates (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  formed_at timestamptz default now(),
  is_exposed boolean default false,
  exposed_at timestamptz,
  exposed_by uuid references players(id)
);

create table syndicate_members (
  syndicate_id uuid references syndicates(id),
  player_id uuid references players(id),
  primary key (syndicate_id, player_id)
);

create table association_pairs (
  id uuid primary key default gen_random_uuid(),
  player_a_id uuid references players(id),
  player_b_id uuid references players(id),
  cooperation_count integer default 0,
  diminishing_multiplier numeric(3,2) default 1.00, -- decays toward a floor as cooperation_count rises
  last_cooperated_at timestamptz default now(),
  unique(player_a_id, player_b_id)
);

-- ═══════════════════════════════════════════
-- CONTRACTS (with breach enforcement)
-- ═══════════════════════════════════════════

create table trade_contracts (
  id uuid primary key default gen_random_uuid(),
  offerer_id uuid references players(id),
  recipient_id uuid references players(id),
  contract_json jsonb not null, -- {gives:[...], receives:[...], conditions:[...]}
  message text, -- optional free-text note attached at proposal time, e.g. "10 shares for 5 Evidence — deal?"
  deadline timestamptz not null,
  status text default 'pending', -- 'pending','accepted','rejected','fulfilled','breached','countered'
  countered_by uuid references trade_contracts(id), -- set on the original when a Counter creates a new proposal
  created_at timestamptz default now(),
  responded_at timestamptz,
  fulfilled_at timestamptz
);

-- ═══════════════════════════════════════════
-- COMPLAINTS
-- ═══════════════════════════════════════════

create table complaints (
  id uuid primary key default gen_random_uuid(),
  filer_id uuid references players(id),
  target_action_event_id uuid references game_events(id),
  reason text not null,
  status text default 'open', -- 'open','escalated','dismissed'
  filed_at timestamptz default now(),
  escalated_at timestamptz
);

create table complaint_seconds (
  id uuid primary key default gen_random_uuid(),
  complaint_id uuid references complaints(id),
  seconder_id uuid references players(id),
  seconded_at timestamptz default now(),
  unique(complaint_id, seconder_id)
);

-- ═══════════════════════════════════════════
-- PREDICTIONS
-- ═══════════════════════════════════════════

create table predictions (
  id uuid primary key default gen_random_uuid(),
  week integer not null,
  prompt text not null,
  resolves_at timestamptz not null,
  correct_answer text,
  resolved boolean default false
);

create table prediction_bets (
  id uuid primary key default gen_random_uuid(),
  prediction_id uuid references predictions(id),
  bettor_id uuid references players(id),
  answer text not null,
  placed_at timestamptz default now(),
  unique(prediction_id, bettor_id)
);

-- ═══════════════════════════════════════════
-- WORLD EVENTS
-- ═══════════════════════════════════════════

-- Config-driven catalog, same pattern as law_definitions/artifacts — add a new event by inserting a row
create table world_event_definitions (
  event_key text primary key, -- 'market_crash','audit_week','media_frenzy','liquidity_boom'
  name text not null,
  description text not null,
  effect_json jsonb not null, -- e.g. {price_delta_pct: -10} or {rumor_impact_multiplier: 2}
  default_duration_hours integer -- null for instant-effect events like audit_week's reveal
);

create table world_events (
  id uuid primary key default gen_random_uuid(),
  event_key text references world_event_definitions(event_key),
  week integer not null,
  chosen_by uuid references players(id), -- Finance seat holder
  offered_options jsonb not null, -- the 3 randomly-offered event_keys Finance chose from
  metadata jsonb,
  triggered_at timestamptz default now()
);

-- ═══════════════════════════════════════════
-- NEWSPAPER
-- ═══════════════════════════════════════════

create table halaldor_times_drafts (
  id uuid primary key default gen_random_uuid(),
  week integer not null unique,
  breaking_news_options jsonb not null,
  rumor_mill_candidates jsonb not null,
  other_sections jsonb not null,
  chosen_breaking_news_index integer,
  chosen_rumor_id uuid references rumors(id),
  status text default 'pending_media', -- 'pending_media','finalized'
  generated_at timestamptz default now()
);

create table halaldor_times_issues (
  id uuid primary key default gen_random_uuid(),
  week integer not null unique,
  published_at timestamptz default now(),
  sections_json jsonb not null
);
```

**RLS priorities (enforce in Phase 0, not later):**
- `rumors.system_classification` — hidden until `resolved = true`
- `lobby_bids` — hidden from other bidders until `revealed = true` (sealed lobbying — note this is the opposite of `council_ballots`, which are public/visible in real time by design, no RLS restriction needed there)
- `index_snapshots.raw_score` — never exposed to players, only `rank`, `up_factors`, `down_factors`
- `syndicate_members` — visible only to fellow members until `is_exposed = true`
- `institution_actions` — hidden until `visible_from` timestamp passes
- `council_laws` — a `status = 'proposed'` row is visible only to the two Council members, never public, until co-signed and flipped to `enacted`

---

## Phase Structure

| Phase | Focus | Time Estimate | Day |
|---|---|---|---|
| Phase 0 | Setup, full schema, config/flags seed, auth, onboarding | 5 hrs | Day 1 |
| Phase 1 | Player dashboard (main screen) + AP economy + active window gating | 4 hrs | Day 1 |
| Phase 2 | Stock market + trading + rank-based friction fees | 5 hrs | Day 1 |
| Phase 3 | Political layer: sealed lobbying + Institutions, community-voted Council, Council Laws, two-of-three, VoNC | 8 hrs | Day 1/2 |
| Phase 4 | Artifacts (expiring) + trade contracts + breach enforcement | 3 hrs | Day 2 |
| Phase 5 | Rumors (delayed resolution) + Credibility engine | 3 hrs | Day 2 |
| Phase 6 | Investigations + syndicates + association indicators | 4 hrs | Day 2 |
| Phase 7 | Complaints system | 2 hrs | Day 2 |
| Phase 8 | Halaldor Times (Gemini drafts + Media institution picks) | 3 hrs | Day 2 |
| Phase 9 | Predictions + Halaldor Index daily calculation | 4 hrs | Day 2/3 |
| Phase 10 | Weekly/daily processing cron (the full loop) | 3 hrs | Day 3 |
| Phase 11 | Admin panel + activity feed | 3 hrs | Day 3 |
| Phase 12 | Polish + Week 0 dry-run + finale | 3 hrs | Day 3 |

Total: ~50 hours across 3 full days. Every phase ships — nothing deferred.

---

## PHASE 0 — Foundation (5 hrs)

**Do:**
1. Vite + React + Tailwind + shadcn setup, apply `design.md` tokens immediately
2. Supabase project, full schema above in one migration, RLS policies per the priorities list
3. Seed `game_config` with all tunable defaults: AP allowance = 8, window 18:00-23:59, Index weights per Section 1 of design doc, Influence weekly base = 100, Evidence weekly base = 3, friction curve tiers (rank 1-2: +3%, rank 3-4: +1.5%, rank 5-6: 0%, rank 7-8: -1%), contract breach Credibility penalty, Seizure treasury redistribution = weekly to bottom 2 ranked players, correct-prediction Credibility bonus
4. Seed `feature_flags` — all enabled by default (syndicates, complaints, association_indicators, artifacts, world_events)
5. Seed `action_costs` — trade=1, negotiate=1, verify_rumor=1, complaint=1, predict=1, lobby=2, publish_rumor=2, investigate=3
6. Seed `law_definitions` with the 13 Pre-Laws from the design doc (Windfall Tax, Stimulus Package, Price Freeze, Seizure, Gag Order, Truth Serum, Propaganda Decree, Public Records Act, Order Investigation, Jail, House Arrest, Pardon, Martial Law) — this can be done now even though the Law enactment flow itself is built in Phase 3, since it's just catalog data
6a. Seed `world_event_definitions` with the 4 starting events (Market Crash, Audit Week, Media Frenzy, Liquidity Boom) and their concrete `effect_json` values
7. Auth: Supabase email/password, admin pre-creates 8 accounts
8. **Onboarding sequence** (first login, idempotent):
   - Create `players` row: 1000 Coins, 100 Influence, 100 Credibility, `evidence_weekly_base` from config, `ap_remaining_today` = `ap_daily_allowance` from config
   - Create `stocks` row: 100.00 price, 100 shares outstanding
   - Create `shareholdings` row: 100% self-ownership (IPO rule)
   - No permanent role card, no starting artifacts (artifacts are earned in-game only, not given at start — matches "nothing is forever" philosophy; if you want a small starting artifact, add as a config-driven option, not hardcoded)
   - Redirect to 3-4 screen onboarding: your ticker + resources, the AP/active-window explanation, "here's how the Index works," then → dashboard
9. **Season start (admin trigger):** sets `season_config.started_at`, `current_week = 1`. Week 1 institution assignment is random draw (all `institution_terms.selection_method = 'random_draw'`) since Influence starts tied. Week 1 newspaper is a hand-written admin welcome edition inserted directly into `halaldor_times_issues`.

**Deliverable:** deployed app, 8 accounts onboard correctly and idempotently, config/flags seeded, schema live with RLS.

---

## PHASE 1 — Dashboard + AP Economy + Active Window (4 hrs)

**Do:**
1. Bottom nav: Dashboard · Market · Institutions · Council · Inbox · Artifacts · Times (7 items is likely too many flat icons for a 380px viewport — group Institutions + Council under one "Politics" tab, and/or fold Artifacts into a Dashboard sub-section, so the nav stays to 4-5 items; decide based on how it actually renders, don't force every route into a top-level tab)
2. Dashboard sections, top to bottom:
   - Header: ticker, name, current stock price
   - **Active window banner**: if outside 18:00-23:59, show "Halaldor opens at 6:00 PM" and disable all action buttons app-wide (read-only mode); if inside window, show **AP remaining today** prominently (e.g., "6 of 8 AP left") as the primary daily-engagement UI element
   - Resource strip: Coins, Influence, Credibility, Evidence
   - **Rank card**: current public rank, today's up-factor and down-factor (pulled from `index_snapshots`), never raw score
   - Portfolio card: shareholdings, total value, today's gain/loss in trading green/red
   - This week's institutions: who holds Media/Finance/Intelligence
   - Activity feed (condensed, last 5-6 `game_events` where `visible_publicly = true` or actor/target = current player)
3. AP spend is enforced server-side in every action's Edge Function (check `ap_remaining_today >= action_costs.ap_cost`, decrement atomically) — never trust client-side AP display alone
4. Daily AP reset: a scheduled Edge Function at window close (23:59) sets every player's `ap_remaining_today` back to `ap_daily_allowance` from config, `ap_last_reset = now()` — no rollover, explicitly zero any unspent AP in the process (it already vanishes by being overwritten, but log this reset as a `game_event` for transparency)
5. Zustand store + Realtime subscription for live resource/AP updates
6. Loading skeletons, directive empty states, no motivational copy

**Deliverable:** Dashboard is the functional home screen. AP visibly ticks down as actions are taken. App locks to read-only outside the active window.

---

## PHASE 2 — Market + Trading + Rank Friction (5 hrs)

**Do:**
1. `/market` route: all 8 tickers, price, 24h change, sparkline
2. `/market/:ticker`: detail view, price chart, trade form
3. Trade execution: costs 1 AP, Postgres transaction with row-level lock (`SELECT ... FOR UPDATE`) to prevent race conditions on concurrent trades
4. **Rank-based friction fee**: before executing a trade, look up the trader's current rank from the latest `index_snapshots` row, apply a fee percentage from `game_config.friction_curve` (higher rank = higher fee) to the trade, store `fee_pct_applied` on the `trades` row
5. Price algorithm: trade-time nudge capped ±10%, full recalculation folded into the daily Index processing job (Phase 10) rather than a separate weekly-only recalc — since the game now runs on a daily cadence (AP resets daily), stock prices should also settle daily, not weekly
6. Every trade writes a `game_events` row (`event_type = 'trade'`)
7. Realtime subscription so all players see price movement live during the active window

**Deliverable:** Trading works, costs AP, applies rank-based friction correctly, no race conditions.

---

## PHASE 3 — Political Layer: Sealed Lobbying + Institutions + Elected Council + Law Book (8 hrs)

**Do:**
1. `/institutions` route: shows current week's 3 seat holders, their powers, and (once revealed) the lobbying results
2. **Lobbying flow** (2 AP per lobby action):
   - Players privately submit an Influence bid per institution they want to contest via `lobby_bids`, `revealed = false`
   - RLS ensures a player can only see their own unrevealed bids, never others'
   - A scheduled Edge Function closes the week's lobbying period (e.g., a fixed cutoff each week) and reveals all bids simultaneously, determines winners, writes `institution_terms`, sets `revealed = true` on all that week's bids
   - Week 1 exception: skip lobbying, random draw instead
   - Ties: highest Credibility, then earliest bid timestamp
3. Institution-holder-only actions, gated by `institution_terms.holder_id = current player`, **free of AP cost** (the Influence spent lobbying already paid for the seat — don't double-charge AP to use its powers):
   - Media: choose headline (Phase 8), highlight rumor, interview a player (public Q&A, stored as a `game_events` entry)
   - Finance: postpone one investigation, call one emergency vote, choose one world event (Phase 9's world_events table)
   - Intelligence: start one investigation, view one system-generated clue, request one audit
4. **Two-of-three approval**: any institution action with `requires_two_of_three = true` creates pending `institution_approvals` rows for the other 2 seat holders; action only executes once 2 approvals are in
5. **Vote of No Confidence**: `/vonc` — any player can co-sign via `vonc_cosigners`; once 4 co-signers reached, auto-opens a `votes` row (`vote_type = 'no_confidence'`) for all 8 players; 5-of-8 dissolves current institution_terms, triggers an emergency re-draw
6. **Emergency Vote**: Finance-seat-only trigger, opens a `votes` row visible to all 8, simple majority, 4-4 tie fails
7. Declassification: `institution_actions.visible_from` set to end-of-week timestamp on creation; a query filter (not deletion) hides them from the public activity feed until then
8. **Artifact chance on winning a seat**: when `institution_terms` is assigned each week, roll a chance (config-driven %) per new seat-holder for a random common/rare artifact — same mechanism used for Council seats (Phase 3) and successful investigations (Phase 6)
9. **Index "institution control" scoring**: the daily Index job (Phase 9) grants a small base credit just for holding a seat, and additional credit per institution_action that reached `approval_status = 'approved'` that week — a seat-holder who takes no approved actions scores near the floor of this category, not the ceiling

**Do — Council (separate, elected layer, runs alongside Institutions):**
8. `/council` route: shows this week's 2 Council seat holders, an open ballot form if the election is still active, and the Weekly Meeting agenda once posted
9. **Council election flow** (free, no AP cost):
   - All 8 players cast one public ballot via `council_ballots` (`week`, `voter_id`, `candidate_id`) — self-voting allowed, visible to everyone in real time (this is a public vote, unlike sealed institution lobbying)
   - A scheduled Edge Function closes the week's Council election at a fixed cutoff, tallies votes, top 2 vote-getters get `council_terms` rows for that week
   - Ties: highest Credibility, then earliest account creation
   - Term limit: query the previous week's `council_terms` before finalizing — a player who held a seat last week is still eligible to run, but if they win the intent is a fresh weekly rotation, so enforce the limit by excluding anyone who held a seat in the immediately preceding week from that week's candidate pool
   - Week 1 exception: run the election normally — there's no prior tie-breaking data needed since it's a public popularity vote, not resource-based, so no cold-start problem here
   - **Artifact chance**: same as Institution seats, roll a config-driven chance per new Council seat-holder for a random common/rare artifact
10. **Council powers**, gated by `council_terms.holder_id = current player` for that week, written as `council_actions` rows:
    - Call one Community Vote per week on any topic (`votes.vote_type = 'council_called'`) — general-purpose, distinct from Finance's Emergency Vote. **Note: this shares the Council's one-major-move-per-week budget with Enact a Law below — pick one or the other, not both, in the same week.**
    - Host the Weekly Meeting — post a short agenda/discussion prompt, published alongside the newspaper, low mechanical weight (this is the ritual/roleplay hook, not a mechanically heavy feature — keep the UI to a simple text post + comment thread if time allows, skip comments if short on time)
    - **Sign off on flagged Institution actions** — certain `institution_actions` (Finance's world-event pick, Intelligence's audit requests — mark these `requires_council_signoff = true` at creation) need at least 1 of the 2 Council members to approve, in addition to the Institutions' own two-of-three rule. Use the `council_signoffs` table (`institution_action_id`, `council_member_id`, `approved`, `decided_at`).
    - Fast-track a VoNC — a single Council member's sign-off opens a `votes` row (`vote_type = 'no_confidence'`) directly, bypassing the normal 4-cosigner requirement

**Do — Council Laws (the power-lust lever, one enactment per week, implemented via the `modifiers` system):**
11. Seed `law_definitions` in Phase 0 with the 13 laws from the design doc's Pre-Law table (Windfall Tax, Stimulus Package, Price Freeze, Seizure, Gag Order, Truth Serum, Propaganda Decree, Public Records Act, Order Investigation, Jail, House Arrest, Pardon, Martial Law) — each with category, description, `requires_target`, `default_duration_hours`, and an `effect_json` template
12. `/council/laws` route: browse `law_definitions`, each shown with category, description, and duration; if the Council's weekly move is already spent (see note above), show the catalog read-only
13. **Enactment flow:**
    - Either Council member proposes: picks a `law_key`, target if required, writes a `council_laws` row (`status = 'proposed'`, `proposed_by = self`, `cosign_deadline = now() + 6h`)
    - Visible immediately to their Council partner (not yet public — avoids half-baked proposals cluttering the feed) with a Co-sign / Let Lapse action
    - On co-sign: set `cosigned_by`, `status = 'enacted'`, `enacted_at = now()`, `expires_at = now() + law_definitions.default_duration_hours` (null stays null for instant-effect laws), and **create the actual effect** by inserting a `modifiers` row (`target_type = 'player'`, `target_id = council_laws.target_id`, `modifier_type = 'council_law'`, `value_json` built from `law_definitions.effect_json` merged with the specific target/params, matching `expires_at`)
    - Immediately write a public `game_events` row (`event_type = 'law_enacted'`) — loud and visible the moment it happens, never buried
    - If `cosign_deadline` passes with no co-sign, a scheduled sweep sets `status = 'lapsed'`
    - Enforce the one-law-per-week cap: block new proposals if a `council_laws` row with `status = 'enacted'` already exists for the current week for that Council team, and block if the target was already the subject of an enacted Law in the immediately preceding week (the anti-pile-on rule from the design doc)
    - **Targeting restrictions**: block proposals where `target_id` equals the proposer's own `player_id` or the Council partner's `player_id` — no self-targeting, no targeting your own Council partner
    - **Order Investigation special case**: on enactment, check if this week's Intelligence holder has already used their `start_investigation` power (query `institution_actions` for that term); if not yet used, this consumes it (write the resulting investigation as if Intelligence had started it, and mark their power spent); if already used, block the Order Investigation proposal with a clear reason shown in the UI
14. **Martial Law special case:** on co-sign, instead of going straight to `enacted`, open a `votes` row (`vote_type = 'martial_law'`), link it via `council_laws.community_vote_id`, and only flip to `status = 'enacted'` (and create the modifier) if the vote passes 5-of-8. This is the one Law gated by `law_definitions.requires_community_vote = true`.
15. **Effect enforcement** — every gated action (trade, lobby, publish rumor, use artifact, hold a seat) checks for an active `modifiers` row of `modifier_type = 'council_law'` targeting that player before executing, and blocks/modifies per the law's `value_json` (e.g. Jail's effect blocks trade, lobby, rumor-publish, and artifact-use endpoints all at once; Price Freeze clamps that stock's price-move calculation to zero; Windfall Tax adds to the rank-based friction fee on the target's next 3 trades specifically)
16. **Pardon** doesn't create a new restrictive modifier — enacting it finds the target's currently active `council_law` modifier(s) and expires them immediately

**Deliverable:** Full weekly lobby-and-govern cycle works for Institutions. Council election runs in parallel via public vote, top 2 win seats, term limit enforced. Two-of-three enforced for Institutions, Council sign-off enforced where flagged. VoNC functional via both the standard 4-cosigner path and the Council fast-track. Council Laws work end-to-end: a law can be proposed, requires 2-of-2 Council co-sign (Martial Law additionally requires a 5-of-8 community vote), takes effect as a real modifier that other systems actually respect, is publicly visible immediately, and expires automatically. Anti-pile-on rule (no repeat target two weeks running) is enforced. Test Jail specifically — confirm a jailed player is blocked from every relevant action.

---

## PHASE 4 — Artifacts + Contracts + Breach Enforcement (3 hrs)

**Do:**
1. Seed `artifacts` table — reduced set from v1 (drop anything implying permanence), all with `default_duration_days` set (7-14 days)
2. `/artifacts` route: inventory grid showing time-remaining countdown per artifact, "Use" or "Trade" actions
3. On acquisition (via events, lobbying rewards, investigation success, etc. — wire sources as they come up in other phases), set `expires_at = now() + default_duration_days`
4. Scheduled Edge Function (daily, as part of Phase 10's big loop) sweeps `player_artifacts` where `expires_at < now()` and marks them expired/removed — no silent permanent retention
5. **`/inbox` route** (replaces a plain `/contracts` list): every `trade_contracts` row where the player is `offerer_id` or `recipient_id`, most-recent-first, hairline-divided rows showing the other party, the proposed terms, and the optional `message` note
   - **Propose** (1 AP): pick recipient, terms, optional message, deadline — no in-app chat, no threading, just the one note attached at proposal time
   - **Accept / Reject**: standard responses, sets `status` and `responded_at`. On Accept, validate both parties actually hold what `contract_json.gives`/`receives` promises (Coins balance, share count, artifact ownership) before allowing the accept to succeed — block with a clear error if either side can't back their promise. This check runs once at accept-time, not continuously, so it's still possible for someone to spend a promised asset elsewhere afterward — that's exactly what the breach system (above) exists to catch.
   - **Counter**: a single action that sets the original's `status = 'countered'`, immediately opens a pre-filled new proposal form (terms editable) addressed back to the original offerer, and on submission sets the original's `countered_by` to the new row's id — this is reject-and-repropose in one motion so back-and-forth negotiation doesn't require canceling and restarting each time
   - Real conversation (haggling, trash talk) is explicitly out of scope — the group's existing WhatsApp/Discord handles that; the Inbox only needs to carry the mechanically enforceable proposal + one note, not a full chat thread
6. **Breach enforcement**: scheduled check (daily) on `trade_contracts` where `status = 'accepted'` and `deadline < now()` and `fulfilled_at is null` → auto-set `status = 'breached'`, write a public `game_events` row naming both parties, apply a flat Credibility penalty (from `game_config`) to whichever party held the unfulfilled obligation

**Deliverable:** Artifacts expire correctly and automatically. Contracts can breach and it's publicly visible with real consequences.

---

## PHASE 5 — Rumors + Delayed Resolution (3 hrs)

**Do:**
1. `/rumors` route: feed, publish form (target, content, claimed evidence level, optional anonymous flag)
2. Publishing costs 2 AP, sets `resolves_at = now() + 2-3 days` (configurable in `game_config`)
3. **Resolution is delayed** — a scheduled Edge Function checks for rumors past `resolves_at` and unresolved, calls Gemini to classify (true/false/partially_true) using game-state context at time of resolution, stores classification, applies Credibility adjustment and price impact at that point — never at publish time
4. Credibility tiers shown as discrete badges (Trusted/Neutral/Suspect/Discredited), never raw numbers
5. Low-Credibility players' rumors carry near-zero price/Index impact — implement as a multiplier on `price_impact` scaled by publisher's Credibility at resolution time

**Deliverable:** Rumors publish immediately but resolve on a delay. Credibility adjusts correctly on resolution, not on publish.

---

## PHASE 6 — Investigations + Syndicates + Association Indicators (4 hrs)

**Do:**
1. `/investigate` route: costs 3 AP + Evidence, requires minimum Evidence threshold (config-driven), blocks re-investigating the same target without new evidence backing (check for a recent unresolved/failed investigation on the same target-type pair)
2. Resolution logic (daily processing): success = Evidence refund + bonus + Credibility boost to investigator + config-driven chance of a random common/rare artifact, target penalized on Index; failure = Evidence lost, investigator Credibility drop, target small Credibility bump
3. `/syndicates/new`: invite up to 2 others, mutual accept required, private until exposed
4. Syndicate exposure via successful `secret_alliance`-type investigation — full member penalty on exposure
5. **Association indicators** (feature-flagged): a scheduled job scans `game_events` for repeated cooperative pairs (same-direction votes, frequent p2p trades, aligned lobbying) and upserts `association_pairs`, incrementing `cooperation_count` and decaying `diminishing_multiplier` toward a floor (e.g., 0.4) as count rises. Display as a visible "frequently aligned" badge next to both players' names wherever they appear together in UI — this is intentionally public, not hidden.

**Deliverable:** Investigations resolve with real stakes. Syndicates form/expose correctly. Association indicators surface passively without requiring formal syndicate declaration.

---

## PHASE 7 — Complaints (2 hrs)

**Do:**
1. `/complaints` route: browse open complaints, file new one (1 AP) targeting a specific `game_events` row with a reason
2. `complaint_seconds`: any player can second an open complaint; on reaching 3 seconds, auto-set `status = 'escalated'`, write a `game_events` entry, and surface it to the Intelligence institution seat as a pre-evidenced item they can act on without spending a fresh investigation's Evidence cost
3. Feature-flag gated — check `feature_flags.complaints.enabled` before allowing the route/actions

**Deliverable:** Complaints can be filed, seconded, and escalate correctly into the institution's queue.

---

## PHASE 8 — Halaldor Times (Gemini + Media Institution Picks) (3 hrs)

**Do:**
1. Scheduled Edge Function `generate-halaldor-times-drafts` — aggregates the week's `game_events`, calls Gemini for 3 breaking-news options + rumor mill candidates + all other sections (transfer news, power/rank commentary — note: no longer "power rankings" list since only rank is public, so this becomes brief rank-movement commentary, market watch, investigations bureau, political desk, anonymous sources, opinion piece)
2. Stores in `halaldor_times_drafts`, `status = 'pending_media'`
3. Media institution holder picks via `/institutions` (their panel): choose 1 of 3 headlines, feature 1 rumor — locks both choices
4. Scheduled `finalize-halaldor-times` — pulls Media's picks (or defaults to option 1 if inactive), assembles final `halaldor_times_issues.sections_json`
5. `/times` route: public, always shows the finalized issue only, never drafts

**Deliverable:** Weekly newspaper generates, Media institution curates via picks not authorship, publishes automatically.

---

## PHASE 9 — Predictions + Halaldor Index Calculation (4 hrs)

**Do:**
1. `/predict` route: open predictions, submit (1 AP), locked at a configurable deadline
2. Resolution: scheduled job checks actual outcomes, marks correct, applies `game_config.prediction_correct_credibility_bonus` directly to the bettor's Credibility in addition to feeding the Index's "prediction accuracy" weight (no separate stake/payout currency needed since Coins aren't the reward here)
3. **The Halaldor Index calculation** — the core scheduled job, runs daily (not weekly, since AP/active-window cadence is now daily):
   - Pull each player's current: stock valuation, portfolio value, Credibility, prediction accuracy (rolling), institution control (current + recent), investigation performance (recent success rate)
   - Apply weights from `game_config.index_weights`
   - Compute `raw_score`, rank all 8 players, insert `index_snapshots` row per player per day
   - Determine up_factors/down_factors by comparing today's component scores to yesterday's — always populate at least one of each when rank changes
   - `raw_score` never exposed via API to non-admin; only `rank`, `up_factors`, `down_factors` are queryable by the owning player (RLS)
4. World event trigger: system randomly offers Finance 3 of the 4 `world_event_definitions` (Market Crash -10% 24h, Audit Week instant 48h-trade reveal, Media Frenzy 2x rumor impact 1 week, Liquidity Boom +5% 24h) each week; Finance picks 1 via `/institutions`, written to `world_events` with `offered_options`, effect applied as a `modifiers` row using the definition's `effect_json` and `default_duration_hours`

**Deliverable:** Index calculates daily, rank is public, factors are transparent, raw score stays hidden.

---

## PHASE 10 — The Daily/Weekly Processing Loop (3 hrs)

**Do:** Consolidate all scheduled jobs into a clear, ordered cron chain. Since the game now runs on a **daily** cadence (AP resets nightly) with a **weekly** institution/newspaper layer on top, structure as:

**Daily (runs at active window close, ~00:00):**
1. Reset every player's `ap_remaining_today`
2. Resolve any rumors past `resolves_at`
3. Resolve any investigations ready to close
4. Check contract breaches
5. Sweep expired artifacts
6. Sweep `council_laws` where `status = 'proposed'` and `cosign_deadline < now()` → set `status = 'lapsed'`; separately, sweep `council_laws` where `status = 'enacted'` and `expires_at < now()` → set `status = 'expired'` (the linked `modifiers` row expiring naturally handles the actual effect removal since other systems already check `modifiers.expires_at` — this bookkeeping update just keeps `council_laws` in sync for UI/history purposes)
7. Recalculate stock prices from the day's trading activity
8. Run the Halaldor Index calculation, insert today's `index_snapshots`
9. Update `association_pairs` cooperation tracking
10. Check inactivity thresholds, flip `npc_mode` for players inactive past the configured number of days

**Weekly (runs once, aligned to week boundary):**
1. Close lobbying period, reveal bids, assign `institution_terms`
2. Close Council election, tally `council_ballots`, assign `council_terms` (top 2, term-limit and tie-break applied)
3. Generate Halaldor Times drafts (feeds into Media's pick window before weekly newspaper publish)
4. Finalize and publish the newspaper using the Media holder's picks
5. Refresh weekly Influence/Evidence base allowances
5a. Redistribute the Seizure Treasury (a global `game_config` or a simple `treasury_balance` singleton row — track as a `modifiers` row with `target_type = 'global'` if preferred, to stay consistent with the generic-modifier pattern) evenly between that week's 2 lowest-ranked players, per `index_snapshots.rank`, then zero the treasury
6. Increment `season_config.current_week`
7. Check for finale trigger (`current_week > 8` → set `is_finale = true`, freeze Index, run tie-break logic)

**Deliverable:** The full loop runs unattended once configured. A week can pass with zero manual admin intervention.

---

## PHASE 11 — Admin Panel + Activity Feed (3 hrs)

**Do:**
1. `/admin` route, `is_admin` gated
2. Controls: start/end season, pause/resume market, override/force-trigger any scheduled job manually (for testing and recovery), edit `game_config` values directly (this is the primary lever for rebalancing — expose it as an editable table in the UI, not just raw SQL), toggle `feature_flags`, send an announcement (appears in newspaper + activity feed)
3. `/activity` route: full `game_events` list, filtered by RLS to public + personal entries, hairline-divided rows, most-recent-first
3a. `/players/:id` route: minimal public profile — ticker, current rank, a simple rank-history sparkline (pull from `index_snapshots`), past Institution/Council terms held (`institution_terms`, `council_terms` where `holder_id = this player`), Credibility trend. This is the thing to check before lobbying, voting, or negotiating with someone — link to it from anywhere a player's name appears (activity feed, Inbox, market, institutions).
4. Notification bell in top nav: dropdown of the player's personal (non-public) events only, no unread badges, no push. Pending Inbox items (contracts awaiting your response) surface here too, distinct from general activity.

**Deliverable:** Admin can run and rebalance the game entirely through config edits and flag toggles, without redeploying code. Activity feed gives every player a single always-current view of what happened.

---

## PHASE 12 — Polish + Week 0 Dry Run + Finale (3 hrs)

**Do:**
1. **Week 0 dry run**: set `season_config.season_number = 0`, compress a full week into a short test window, manually trigger every scheduled job in sequence, verify: AP resets, trading with friction fees, sealed lobbying reveals correctly, institution powers exercise correctly, two-of-three approvals work, **Council election tallies correctly and top 2 win seats, Council sign-off gates flagged Institution actions, Council fast-track VoNC works, a Law proposal requires both Council members' 2-of-2 co-sign before activating, an active law actually blocks/modifies the relevant action (test Jail blocking trade/lobby/rumor/artifact all at once), Martial Law correctly requires a 5-of-8 community vote before enacting, the anti-pile-on rule blocks a second Law against the same target the following week, laws expire automatically on schedule**, artifacts expire, contracts breach correctly, rumors resolve on delay, investigations resolve, complaints escalate, newspaper drafts/finalizes, Index calculates with correct up/down factors, world events apply as modifiers and expire correctly
2. Fix any bugs found, reset `season_number = 1`
3. Finale logic: Week 8 processing sets `is_finale = true`, freezes further Index updates, applies tie-break (highest Credibility, then earliest account creation)
3a. **Finale newspaper edition**: instead of the normal draft/Media-pick flow, the finale week's `generate-halaldor-times-drafts` run uses a distinct prompt — final rankings, a short retrospective pulling highlights from the season's `game_events` (biggest scandal, most Laws enacted, most accurate predictor, wildest rumor), and the winner reveal. Skip the Media pick step for this one issue — publish directly, since this is the season's closing statement, not a normal curated week.
4. Mobile Safari/Chrome + PWA install pass
5. RLS audit — walk every table in the "hidden info" list from Phase 0 and confirm no client-side leakage
6. Deploy to production, invite the 8 players, admin manually triggers "Start Season"

**Deliverable:** Live game, Season 1 begins, fully tested end-to-end loop.

---

## Final Notes

**About extensibility going forward:** any new feature should be evaluated first as "can this be a new `modifier_type`, a new `action_costs` row, or a `game_config` value?" before writing new schema. The core loop (Index, AP, active window, 4 resources, unified political layer) should not need to change shape to accommodate future ideas — that's the entire point of this architecture.

**About scope:** every phase in this document ships in the 3-day build — nothing is deferred to "later." If time runs short, cut a feature-flagged system off entirely (e.g., disable `complaints` in `feature_flags`) rather than shipping it half-built, since the flag system is specifically designed to make that a safe, reversible choice.
