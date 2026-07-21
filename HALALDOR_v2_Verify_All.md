# HALALDOR v2 — Verify All Requirements

Read the entire codebase (src/, supabase/functions/, supabase/migrations/) and the design docs (HALALDOR_v2_Design.md, HALALDOR_v2_Build_Prompt.md, HALALDOR_v2_Edge_Cases_and_New_Systems.md). Then go through every requirement below and report whether it is implemented, partially implemented, or missing. If something is broken or incorrectly implemented, fix it.

**Admin is a separate 9th account — not one of the 8 players.** Admin does not play, does not have a stock, does not appear on the Index. Admin only manages the game. The 8 players are:

| # | Name | Ticker |
|---|---|---|
| 1 | Ammar Holdings | AMM |
| 2 | Ayaan Capital | AYA |
| 3 | Faris Ventures | FAR |
| 4 | Hasan Group | HAS |
| 5 | Ibrahim Works | IBR |
| 6 | Jassim Trading | JAS |
| 7 | Suhaib Labs | SUH |
| 8 | Zuhaib Industries | ZUH |
| 9 | Admin (non-player) | — |

---

## Checklist — verify each, report status, fix if broken

### Core Systems
- [ ] 4 resources only: Coins, Influence, Credibility, Evidence — no extras
- [ ] 8 AP per day, no rollover, read from `game_config` not hardcoded
- [ ] AP deducted only after action succeeds, never before
- [ ] Active window 6:00 PM – 11:59 PM enforced server-side, configurable via `game_config`
- [ ] Outside active window the app is read-only — all action endpoints reject
- [ ] Daily AP reset job resets to `game_config.ap_daily_allowance`, not a hardcoded 8

### Action Point Costs (from `action_costs` table, not hardcoded)
- [ ] Trade = 1 AP
- [ ] Negotiate / propose contract = 1 AP
- [ ] Verify rumor = 1 AP
- [ ] Submit complaint = 1 AP
- [ ] Make prediction = 1 AP
- [ ] Lobby institution = 2 AP
- [ ] Publish rumor = 2 AP
- [ ] Investigate = 3 AP

### Stock Market
- [ ] Every player is a publicly traded stock (8 stocks total, admin excluded)
- [ ] IPO state: 100 shares, 100.00 price, 100% self-ownership
- [ ] Buy/sell trades execute atomically with row-level locks (no race conditions)
- [ ] Rank-based friction fee: ranks 1-2 pay +3%, 3-4 pay +1.5%, 5-6 pay 0%, 7-8 get -1% discount
- [ ] Fee reads from `game_config.friction_curve`, not hardcoded
- [ ] Every trade writes a `game_events` row
- [ ] Price algorithm responds to trading volume

### Halaldor Index
- [ ] Daily calculation, not weekly
- [ ] Weighted: valuation 30%, portfolio 20%, reputation/credibility 20%, prediction 10%, institution 10%, investigation 10%
- [ ] Weights read from `game_config.index_weights`
- [ ] `raw_score` is NEVER visible to players (RLS enforced)
- [ ] `rank` (1-8) is public
- [ ] `up_factors` and `down_factors` populated on every rank change
- [ ] Institution control scoring: base credit for holding seat + bonus per approved action
- [ ] Correct predictions give a Credibility bump (from `game_config.prediction_correct_credibility_bonus`)
- [ ] Idempotent — running twice for same day produces no duplicates

### Institutions (3 seats, won via sealed lobbying)
- [ ] Media, Finance, Intelligence — 3 separate seats
- [ ] Sealed Influence lobbying — bids hidden via RLS until revealed
- [ ] Highest bid wins, tiebreak: Credibility → server-side timestamp
- [ ] Week 1 cold start: random draw (all Influence equal)
- [ ] Term limit: no same seat two weeks running
- [ ] Institution powers cost NO AP (free perk of winning the seat)
- [ ] Two-of-three approval for actions affecting another player
- [ ] Declassification: actions hidden until `visible_from` timestamp
- [ ] Artifact chance on winning a seat (from `game_config.artifact_grant_chance`)

### Institution Powers
- [ ] Media: choose headline (1 of 3 Gemini drafts), highlight rumor, interview player
- [ ] Finance: postpone investigation, call emergency vote, choose world event (1 of 3 offered)
- [ ] Intelligence: start investigation, receive system clue, request audit

### Council (2 seats, elected via public vote)
- [ ] Weekly election, all 8 players cast 1 public ballot each
- [ ] Self-voting allowed
- [ ] Top 2 vote-getters win
- [ ] Tiebreak: Credibility → account creation time
- [ ] Term limit: no seat two weeks running
- [ ] Ballots are publicly visible in real time (opposite of sealed lobbying — verify RLS allows this)
- [ ] Artifact chance on winning a seat

### Council Powers
- [ ] Call one Community Vote per week OR enact one Law (not both same week)
- [ ] Host Weekly Meeting (text post)
- [ ] Sign off on flagged Institution actions (requires 1 of 2 Council members)
- [ ] Fast-track VoNC (1 Council member can open it, skipping normal 4-cosigner requirement)

### Council Laws (13 Pre-Laws)
- [ ] All 13 exist in `law_definitions`: Windfall Tax, Stimulus Package, Price Freeze, Seizure, Gag Order, Truth Serum, Propaganda Decree, Public Records Act, Order Investigation, Jail, House Arrest, Pardon, Martial Law
- [ ] One law per week maximum
- [ ] Requires 2-of-2 Council co-sign (unanimous)
- [ ] Co-sign deadline (6 hours), lapses if missed
- [ ] Publishes immediately and publicly on enactment
- [ ] Creates a `modifiers` row with correct `expires_at`
- [ ] Anti-pile-on: same target cannot be lawed two weeks running
- [ ] No self-targeting
- [ ] No targeting your Council partner
- [ ] Martial Law additionally requires 5-of-8 community vote
- [ ] Failed Martial Law vote still consumes the week's one Council move

### Law Effects (each must actually work, not just exist in the catalog)
- [ ] Jail: blocks trade, lobby, publish rumor, use artifact, AND law co-signing — all 5
- [ ] House Arrest: halves daily AP
- [ ] Gag Order: blocks publish_rumor only
- [ ] Price Freeze: target stock price locked, no movement
- [ ] Windfall Tax: target's next 3 trades pay +10% extra fee
- [ ] Stimulus Package: target gains +3 Influence, +2 Evidence instantly
- [ ] Seizure: 5% of target's Coins go to Treasury
- [ ] Truth Serum: target's next rumor resolves instantly
- [ ] Propaganda Decree: Media headline gets 2x price impact
- [ ] Public Records Act: target's last 5 trades published
- [ ] Order Investigation: forces Intelligence to open investigation, consumes their weekly power
- [ ] Order Investigation blocked if Intelligence already used their power this week
- [ ] Pardon: clears active law modifier on target immediately
- [ ] Martial Law: Council gains all 3 Institution powers for 24h

### Seizure Treasury
- [ ] Treasury balance tracks confiscated Coins
- [ ] Redistributed weekly to bottom 2 ranked players
- [ ] Division handles case where no Seizure happened (no error on empty treasury)

### Votes
- [ ] Community Vote (council-called): all 8 vote, simple majority, 4-4 = fails
- [ ] Emergency Vote (Finance-only): all 8 vote, same rules
- [ ] VoNC standard path: 4 cosigners → opens vote → 5 of 8 dissolves institutions
- [ ] VoNC fast-track: 1 Council member opens it directly
- [ ] Martial Law vote: 5 of 8 required to activate

### Rumors
- [ ] Costs 2 AP
- [ ] Requires: source, target, content, claimed_evidence_level (low/medium/high)
- [ ] Resolution delayed 2-3 days (configurable), NOT instant
- [ ] Gemini classifies as true/false/partially_true server-side
- [ ] Classification hidden until resolved (RLS)
- [ ] True → publisher Credibility up
- [ ] False → publisher Credibility down (larger penalty if claimed_evidence_level was high)
- [ ] Low-Credibility publisher's rumors have near-zero price impact
- [ ] Anonymous flag option (costs extra Coins)

### Investigations
- [ ] Costs 3 AP + Evidence
- [ ] Minimum Evidence threshold (configurable)
- [ ] No repeat investigation on same target+type without new evidence
- [ ] Success: Evidence refund + bonus, Credibility boost, target Index penalty, artifact chance
- [ ] Failure: Evidence lost, investigator Credibility drops, target gets small Credibility bump
- [ ] Resolves against bankrupt target normally (floored at 0)

### Contracts / Inbox
- [ ] Propose: 1 AP, includes optional `message` text field
- [ ] Accept: validates both parties hold what they promise at accept-time
- [ ] Reject: standard
- [ ] Counter: reject + auto-create new proposal in one action, `countered_by` links them
- [ ] Breach: auto-detected when deadline passes unfulfilled, public `game_events`, Credibility penalty
- [ ] Breach-on-bankruptcy: auto-breaches immediately if a party goes bankrupt

### Complaints
- [ ] Costs 1 AP
- [ ] Targets a specific `game_events` row
- [ ] 3+ seconds → auto-escalates
- [ ] Escalated complaint feeds into Intelligence's queue without Evidence cost
- [ ] Feature-flagged (can be toggled off in `feature_flags`)

### Predictions
- [ ] Costs 1 AP to submit
- [ ] Lock at configurable deadline
- [ ] Correct predictions: Credibility bonus (from config)
- [ ] Resolution runs as part of daily processing

### Artifacts
- [ ] All expire (no permanent artifacts)
- [ ] `expires_at` set on acquisition
- [ ] Tradable between players
- [ ] Sources: winning institution seat, winning council seat, successful investigation (chance from config)
- [ ] Expired artifacts swept daily
- [ ] No starting artifacts at onboarding

### Syndicates
- [ ] Secret, up to 3 members, mutual accept
- [ ] Hidden via RLS until exposed
- [ ] Exposable via `secret_alliance` investigation
- [ ] Exposure: all members penalized (Credibility, Reputation)
- [ ] Feature-flagged

### Association Indicators
- [ ] Passive tracking of repeated cooperation between player pairs
- [ ] `cooperation_count` increments, `diminishing_multiplier` decays
- [ ] Publicly visible "frequently aligned" badge
- [ ] Feature-flagged

### World Events
- [ ] 4 defined: Market Crash (-10%/24h), Audit Week (trade reveal), Media Frenzy (2x rumor impact/1wk), Liquidity Boom (+5%/24h)
- [ ] Finance seat holder picks 1 of 3 randomly offered each week
- [ ] Applied as `modifiers` rows with correct `effect_json` and `expires_at`

### Halaldor Times (Newspaper)
- [ ] Gemini generates 3 breaking news options + other sections
- [ ] Media institution holder picks 1 headline + 1 featured rumor
- [ ] If Media Chief is inactive, defaults to option 0
- [ ] Publishes as `halaldor_times_issues`
- [ ] Finale edition: special retrospective, no Media pick needed, auto-publishes

### Lifestyle Assets
- [ ] 4 tiers: Gold Bar (any rank, 200), Sports Car (rank 5+, 500), Yacht (rank 3+, 1000), Private Jet (rank 1, 2500)
- [ ] No AP cost (pure Coins sink)
- [ ] Rank checked at purchase only, no repossession if rank drops later
- [ ] Cannot re-buy a rank-gated tier while below the requirement
- [ ] Shown on player profile
- [ ] Jet purchase mentioned in newspaper

### Bankruptcy
- [ ] Triggers when Coins go negative
- [ ] 24h grace period for self-recovery
- [ ] Forced liquidation order: lifestyle assets cheapest first (50% buyback) → shareholdings largest first (market price) → artifacts (no compensation)
- [ ] If still negative after liquidation: floor at 0, Bankrupt badge for 1 week
- [ ] `is_bankrupt = true` blocks lobbying and Council candidacy
- [ ] Does NOT remove an already-held seat mid-term
- [ ] Windfall Tax on a bankrupt player fizzles (no error, no negative spiral)
- [ ] Forced liquidation shares tagged `trade_type = 'forced_liquidation'`

### Inactive Players / NPC Mode
- [ ] After N days inactive, `npc_mode = true`
- [ ] NPC mode: holds position, abstains on votes
- [ ] NPC mode does NOT trade, lobby, publish, or spend AP
- [ ] Stock remains tradable by others

### Season & Finale
- [ ] 8 weeks, `season_config` tracks `current_week`
- [ ] Finale at week 9: `is_finale = true`
- [ ] Force-resolve mid-flight rumors, investigations, bankruptcy grace periods at finale
- [ ] Index freezes — recalculating after finale produces no changes
- [ ] Finale tiebreak: highest Credibility → earliest account creation
- [ ] Special finale newspaper edition generated

### Admin Panel (9th account, non-player)
- [ ] Admin is NOT a player — no stock, no AP, no Index rank, no artifacts
- [ ] Admin can: start/end season, pause/resume market, force-trigger daily/weekly jobs
- [ ] Admin can: edit `game_config` values (live config editing UI)
- [ ] Admin can: toggle `feature_flags` on/off
- [ ] Admin can: send announcements (appear in activity feed + newspaper)
- [ ] Admin can: view hidden analytics (syndicate map, raw scores, rumor classifications)
- [ ] Admin panel only accessible to the admin account (gated by `is_admin`)
- [ ] Regular players cannot access `/admin` route or call `admin-action` function

### Activity Feed
- [ ] `/activity` route: all public `game_events` + player's own personal events
- [ ] RLS filters correctly — player A cannot see player B's private events
- [ ] Notification bell: personal events only, no unread badges

### Player Profiles
- [ ] `/players/:id` route: ticker, current rank, rank sparkline, past Institution/Council terms, Credibility trend, lifestyle assets
- [ ] `raw_score` never visible
- [ ] Linked from everywhere a player name appears

### Architecture / Extensibility
- [ ] `game_config` table exists with all tunable values (not hardcoded in functions)
- [ ] `feature_flags` table exists, each flagged system checks its flag before executing
- [ ] `action_costs` table exists, AP costs read from here
- [ ] `modifiers` table used generically for institution control, artifact effects, council laws, world events, rank friction
- [ ] `game_events` is the single event log everything reads from
- [ ] Every scheduled job is idempotent (safe to re-run)

### RLS (verify by querying as a regular player)
- [ ] `index_snapshots.raw_score` — hidden from all non-admin
- [ ] `lobby_bids` — only own bids visible before reveal
- [ ] `rumors.system_classification` — null until resolved
- [ ] `syndicate_members` — only own syndicate visible until exposed
- [ ] `council_laws` in proposed status — only visible to sitting Council members
- [ ] `institution_actions` — hidden until `visible_from` passes
- [ ] `council_ballots` — publicly visible (NOT hidden, opposite of lobby bids)

### Edge Cases (verify each is handled, not just assumed)
- [ ] AP not deducted on failed action
- [ ] Simultaneous AP checks use row-level locks
- [ ] Jailed player blocked from co-signing Laws
- [ ] Martial Law community vote failure = move consumed, no retry
- [ ] Pardon on player with no active law = no-op, no error
- [ ] Lobby bid tiebreak uses server-side timestamp
- [ ] Inactive seat-holder's powers go unused (no NPC exercise)
- [ ] Investigation against bankrupt target resolves normally (floored at 0)
- [ ] Rumor about a Jailed player resolves normally
- [ ] Contract auto-breaches on party bankruptcy
- [ ] Finale force-resolves everything mid-flight

---

## Output Format

For each item, report:
```
✅ [item] — implemented correctly
⚠️ [item] — partially implemented, [what's missing/wrong]
❌ [item] — not implemented
🔧 [item] — was broken, fixed: [what you changed]
```

At the end, print a summary:
```
TOTAL: X items
✅ Implemented: N
⚠️ Partial: N
❌ Missing: N
🔧 Fixed: N
```

Fix everything marked ⚠️ or ❌ before finishing. Do not leave anything unfixed.
