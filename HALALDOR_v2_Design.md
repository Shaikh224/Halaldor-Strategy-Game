# HALALDOR v2 — Simplified Core Design

One index. One currency logic. One political layer. Everything temporary. Nothing permanent.

This replaces the v1 design doc. Where v1 had 8 resources, 3 separate governance layers, and permanent cards, v2 has 4 resources, 1 unified political layer, and expiring artifacts only.

---

## 1. The Goal

Become #1 on the **Halaldor Index** — a hidden, daily-updating, weighted score. Only your **rank** is public. The exact score and exact formula are never shown.

Approximate weighting (shown to players as guidance, not gospel):
- Company valuation — 30%
- Investment portfolio — 20%
- Reputation & credibility — 20%
- Prediction accuracy — 10%
- Institution control — 10%
- Investigation performance — 10%

The precise formula is intentionally hidden so players optimize for broad strategic health, not a gameable spreadsheet.

**Rank movement transparency rule:** every player sees at least one up-factor and one down-factor each day their rank changes, even on a small net move. The system never goes silent about a drop — this is what keeps the hidden formula feeling fair rather than opaque.

---

## 2. The Four Resources

Down from eight. Each has exactly one job. No resource buys every advantage.

| Resource | Job | Source | Spent On |
|---|---|---|---|
| **Coins** | Trading and purchases | Trading profit, dividends | Buying shares, artifact purchases |
| **Influence** | Lobbying institutions | Weekly base allowance + successful negotiations | Lobbying, negotiation leverage |
| **Credibility** | Rumor and prediction impact | Accurate rumors, correct predictions, honored contracts | Nothing directly spent — it's a multiplier on your rumor/prediction weight, and an Index input |
| **Evidence** | Investigations | Small weekly allowance + refund on successful investigation | Opening investigations |

No permanent stockpiling advantage: Influence and Evidence both refresh weekly at a fixed base amount and do not compound indefinitely — this is enforced by the weekly reset, not a cap.

---

## 3. Action Points — The Daily Engine

Every player gets **8 Action Points (AP) per day**, spendable only during their active window (see Section 4). **AP does not roll over** — unused AP vanishes at window close. This is deliberate: it prevents disciplined hoarders from building an unfair war chest, matching the "nothing permanent" philosophy.

| Action | AP Cost |
|---|---|
| Trade shares | 1 |
| Negotiate / propose a contract | 1 |
| Verify a rumor | 1 |
| Submit a complaint | 1 |
| Make a prediction | 1 |
| Lobby an institution | 2 |
| Publish a rumor | 2 |
| Investigate | 3 |

This single economy replaces every scattered daily cap from v1 (5 trades/day, 2 rumors/day, etc.) with one pool players allocate themselves. It is simultaneously the anti-abuse system and the "what do I do today" decision space.

---

## 4. The Active Window

The game is live **6:00 PM – 11:59 PM daily**, matching real free time. Outside this window, the app is read-only — dashboard, prices, and rank are all visible, but no actions can be taken.

This is the actual daily hook: a hard deadline every night, a fixed resource to allocate, and visible consequences the next morning. No day-specific mechanics (no "Tuesday is market day") — every system is always available within the window, so checking in feels like checking for what's happening, not doing a chore.

**"What if I do nothing" rule:** if a player doesn't spend their AP, nothing happens — no penalty, no bonus, no rollover. Their portfolio still exists and can still be traded against by others.

---

## 5. The Political Layer — One System, Not Two

v1 had a separate weekly Council (3 seats, 4 rotating selection methods) and 3 separate Institutions won by top stats. These are now **merged into one layer.**

### The Three Institutions

- **📰 Media** — controls the week's headline pick, can highlight one rumor, can interview one player
- **🏦 Finance** — can postpone one investigation, calls one emergency vote, chooses the week's world event
- **🕵 Intelligence** — starts one investigation, receives one system-generated clue, can request one audit

### How Control Is Won

Every week, all 8 players may secretly spend Influence lobbying for any of the 3 institutions (2 AP per lobby action). Lobbying is **sealed** — players don't see others' bids until the week's lobbying period closes. Highest Influence bid per institution wins that seat for the week.

**Week 1 cold start:** everyone starts with identical Influence, so Week 1 institution control is assigned by random draw. From Week 2 onward, lobbying is fully live.

**Tie handling:** highest Credibility wins the tie, then earliest bid timestamp.

### Checks & Balances (carried forward from v1, still essential)

- **Two-of-Three Rule:** any institution action affecting another player requires approval from at least 2 of the 3 seat-holders that week
- **Public logging:** every institution action is logged and declassified at week's end
- **Vote of No Confidence:** any 4 players can co-sign to force a community vote; 5 of 8 dissolves the current week's institution control, seats redraw
- **Term limits:** no player holds the same institution seat two weeks running

### Everything Is Temporary

Institution control lasts exactly 1 week. Nothing here is a permanent title. A player who wins Media this week starts from zero standing again next week — this is the core anti-snowball mechanic for the political layer specifically.

**Institution powers cost no AP.** Winning a seat already cost real Influence via lobbying — charging AP on top to actually use the powers you won would double-charge the same investment. Media/Finance/Intelligence actions are free perks of holding the seat.

**Index scoring for "Institution control" (10% weight) rewards use, not just occupancy.** Simply holding a seat grants a small base credit; the bulk of the weight comes from actions that were actually approved (passed two-of-three, or Council sign-off where flagged) rather than proposed-and-blocked. A seat-holder who does nothing all week scores near the floor of that category.

---

## 5.1 The Council — A Second, Elected Layer

Alongside the 3 Institutions (won weekly via sealed Influence lobbying — a resource-based, private mechanism), Halaldor also runs a **2-seat Council**, filled weekly by open **community vote** — a public, representative mechanism. The two layers coexist deliberately: Institutions reward strategic resource investment, Council rewards being trusted enough that 8 friends actually vote for you.

### Election

- Every week, all 8 players cast one public ballot for their preferred Council candidate (self-voting allowed)
- The **top 2 vote-getters** win the two Council seats for that week
- Voting is free (no AP cost), same convention as other community votes
- **Tie handling:** highest Credibility wins the tied seat, then earliest account creation
- **Term limit:** no player holds a Council seat two weeks running, keeping the rotation fresh — same anti-permanence principle as everything else in Halaldor

### Powers — Distinct From Institution Powers

The Council is the **general political layer**, not a domain specialist like the Institutions. Its job is representation and oversight, not running a specific system:

- **Call one Community Vote per week** on any topic — constitutional matters, sanctions, extraordinary approvals. This is separate from an Institution's Emergency Vote (which is Finance-specific and event-driven) — the Council's vote is the general-purpose one.
- **Host the Weekly Meeting** — a visible, standing agenda item published alongside the newspaper where the Council states what's up for discussion that week. Low mechanical weight by design; this is the ritual/roleplay hook that gives the group an actual reason to talk to each other, not just react to systems.
- **Sign off on major Institution actions** — certain flagged Institution actions (e.g. Finance's world-event pick, Intelligence's audit requests) require **at least 1 of the 2 Council members** to approve before taking effect, in addition to the Institutions' own internal two-of-three rule. This makes the Council a genuine check on the Institutions, not a decorative title.
- **Fast-track a No Confidence review** — normally a VoNC needs 4 player co-signers to open (see Section 5's Institutions checks). The Council can open a VoNC vote directly, with just 1 Council member's sign-off, against any Institution holder they believe is abusing their seat.

### Council Laws — Enacted Power

This is where the Council stops being administrative and starts being genuinely fun to hold. Once elected, the 2-seat Council can **enact one Law per week** from a fixed list of Pre-Laws — real, immediate, dramatic effects on the game. This is the power-lust lever: winning a Council seat should feel like actually gaining power, not just a title.

**How a Law gets enacted:**
- One Council member **proposes** a Law from the Pre-Law list, naming a target where required
- The **other Council member must co-sign** within a short window (e.g. 6 hours) or the proposal lapses. This is a deliberate 2-of-2 requirement — a single Council member can never unilaterally target someone. If the two Council members disagree, that disagreement is itself a story worth watching.
- Enacting a Law is the Council's **one major move per week** — it replaces, not stacks with, their Call One Community Vote power (pick one or the other, not both, per week)
- Every enacted Law publishes immediately and publicly — no delay, no secrecy. Power exercised in the dark isn't fun for anyone watching.

**Guardrails against it becoming a bullying tool:**
- The same player **cannot be targeted by a Law two weeks in a row**
- Punitive laws sit alongside genuinely helpful ones (Stimulus, Pardon) — Council power is a lever, not just a weapon
- All durations are short (24-48 hours) and expire automatically — this is the same "nothing permanent" rule applied to judicial power itself, not just resources and titles

**The Pre-Law List:**

| Law | Category | Effect | Duration |
|---|---|---|---|
| Windfall Tax | Economic | Target's next 3 trades pay +10% fee | Until 3 trades executed |
| Stimulus Package | Economic | Target gains +3 Influence, +2 Evidence immediately | Instant |
| Price Freeze | Economic | Target's stock price is locked, no movement | 24h |
| Seizure | Economic | Confiscate 5% of target's Coins into a public Treasury | Instant |
| Gag Order | Social | Target cannot publish rumors | 48h |
| Truth Serum | Social | Target's next rumor resolves instantly and truthfully — no bluffing room | Until next rumor resolves |
| Propaganda Decree | Social | This week's Media headline gets 2x price impact | 1 week |
| Public Records Act | Social | Target's last 5 trades are published in the newspaper | Instant |
| Order Investigation | Judicial | Forces Intelligence to open an investigation on target, no Evidence cost to Intelligence's holder | Instant trigger |
| Jail | Judicial | Target's AP is frozen at 0 — they can look but not act | 24h |
| House Arrest | Judicial | Target's daily AP allowance is halved | 48h |
| Pardon | Judicial | Clears an active investigation against target immediately, restores any Credibility already lost from it | Instant |
| **Martial Law** *(rare — see below)* | Capstone | Council directly exercises all 3 Institution powers for the duration, superseding whoever holds those seats | 24h |

**Martial Law is the escalation capstone** — genuinely dramatic, so it's gated harder than the rest: it requires both Council members to co-sign AND at least 5 of 8 players to approve via a snap community vote before it takes effect. This keeps the single most powerful Law in the game achievable but never casual.

### Resolved Edge Cases

- **No self-targeting or targeting your Council partner** with any Law — prevents a Council pair from either protecting themselves or turning on each other via the Law system itself (normal politics like VoNC still applies to them as players).
- **Seizure's Treasury redistributes weekly**, not just at finale — split evenly between the 2 lowest-ranked players each week, keeping it a circulating anti-snowball tool rather than a dead sink.
- **Evidence weekly base allowance: 3/week** (same as v1's Investigation Pts default).
- **Rank-based friction fee (trading tax), tiered by current rank:** ranks 1-2 pay +3% on trades, ranks 3-4 pay +1.5%, ranks 5-6 pay 0% (baseline), ranks 7-8 get a -1% discount. Recalculated daily alongside the Index.
- **Correct predictions grant a small Credibility bump** in addition to their Index weight — gives predictions a felt reward beyond the hidden formula.
- **Laws don't strip Institution or Council powers** unless explicitly stated. A Gagged Media holder still keeps their headline pick — Gag Order blocks rumor publishing specifically, nothing else. Martial Law is the sole exception, since seizing Institution powers is its entire point.
- **Order Investigation counts as Intelligence's one weekly investigation-start power** — if Intelligence hasn't used it yet, Council's Order Investigation consumes it; if Intelligence already used their own, Order Investigation cannot be enacted that week (the proposal should be blocked at the UI level with a clear reason).
- **Holding an Institution seat and running for Council in the same week is allowed** — no exclusivity rule. A player can lobby for Finance and stand for Council simultaneously; if they win both, they hold both.

### Why Both Layers Exist

Institutions answer "who's willing to spend the most Influence this week." Council answers "who do people actually trust this week." Keeping both means a player who's resource-poor but well-liked can still hold real power — and a player who's resource-rich but distrusted can win an Institution seat and still get checked by a Council that didn't vote for them.

---

## 6. Rumors

Every rumor requires: **Source** (publisher), **Target**, and a stated **Evidence Level** (how confident the publisher claims to be — this is player-declared, not system-verified, and affects how the rumor is weighted before resolution).

**Resolution is delayed, not instant.** A rumor sits unresolved for 2-3 days, then Gemini classifies it (server-side, never exposed pre-resolution) as **True / False / Partially True**. On resolution:
- True or accurately-flagged Partially True → publisher gains Credibility
- False → publisher loses Credibility, larger penalty if Evidence Level was claimed high
- The classification and price impact only take effect at resolution, not at publish time

**Anti-spam:** publishing costs 2 AP (not free), and low-Credibility players' rumors carry near-zero market/Index impact — spam is self-defeating once Credibility drops.

---

## 7. Investigations

Cost 3 AP + Evidence to open. Require a minimum Evidence threshold — no repeatedly investigating the same target without new Evidence backing the claim.

- **Success:** Evidence refunded + bonus, Credibility boost, target penalized on the Index
- **Failure:** Evidence lost, accuser's Credibility drops, target gets a small Credibility bump (wrongly-accused compensation)

This risk/reward ratio is unchanged from v1's design intent — investigations should feel weighty, never spammable.

---

## 8. Negotiations & Contracts

Everything is tradable except rank itself. Shares, favors, artifacts, support, information, future agreements — all can be proposed as a contract (1 AP to propose).

**Breach rule (new, previously undefined):** any accepted contract with a deadline that passes unfulfilled auto-flags as **breached**. It publishes in the public activity feed naming both parties, and the failing party takes a flat Credibility penalty. This is what makes "broken agreements become public" an enforced rule rather than a vibe.

**Validation at accept-time, not just at deadline.** Before a contract can be accepted, the system checks both parties actually hold what they're promising — Coins, shares, or artifacts named in `contract_json`. A player can't accept a promise the other side can't back; this is checked once at acceptance, not re-verified continuously, so it's still possible (and breach-punishable) to spend the promised asset elsewhere before fulfillment.

### 8.1 The Inbox — Where Negotiation Actually Happens

Halaldor does not build a chat system. Real conversation — haggling, trash talk, "hey want to trade" — happens in the group's existing WhatsApp/Discord, entirely outside the app. Rebuilding chat in-app would be wasted effort for something the group already has.

Instead, the app has a lightweight **Inbox**: a list of every contract proposal sent to or by you, each carrying one optional free-text note attached at proposal time (e.g. "10 shares for 5 Evidence — deal?"). There is no threading and no back-and-forth reply chain — a response to a proposal is either Accept, Reject, or **Counter** (reject-and-immediately-propose-a-new-one in a single action, so haggling doesn't require canceling and restarting each time).

This keeps negotiation mechanically real — contracts still enforce and can still breach exactly as designed — while actual conversation stays where the group already talks.

---

## 9. Complaints (new, previously undefined in v1)

A Complaint (1 AP) targets a specific player's recent action — a trade, a rumor, a lobby result — and pushes it into a public review queue. If **3 or more other players "second"** the complaint within 24 hours, it automatically escalates to a Council/Institution-reviewable item (specifically, the Intelligence seat can act on it without spending a fresh investigation if evidence already exists in the complaint thread).

This is a low-cost social-pressure valve — it doesn't require full investigation machinery, and it gives quieter players a way to flag something without committing 3 AP to a formal investigation.

---

## 10. Artifacts (replaces v1's Cards system)

No permanent role card. All artifacts expire or rotate after a fixed window (1-2 weeks), matching institution and council term lengths. This is the single biggest philosophical shift from v1: **nothing in Halaldor is forever.**

Artifacts still carry rarity (common/rare/epic/legendary) and are still tradable, but every artifact has an `expires_at` and is removed from play automatically — no artifact-hoarding endgame.

**Sources (no starting artifacts, all earned in-game):** a chance at a random common/rare artifact on a successful investigation, on winning an Institution seat, and on winning a Council seat. This keeps artifacts tied to actually doing things in the political and investigative layers rather than a separate grind.

---

## 11. Syndicates + Public Association Indicators

Both systems coexist — they solve different problems.

**Secret Syndicates** (opt-in, up to 3 players) remain the deliberate intrigue layer — shared intel, coordinated trades, exposable via investigation with real penalties on exposure, same as v1.

**Public Association Indicators** (new, passive, always-on) are the ambient anti-domination check that catches even *undeclared* collusion: if two players consistently support each other's votes, trades, or lobbying, a visible "frequently aligned" indicator appears next to both their names. **Diminishing returns** apply — repeated cooperation between the same pair yields progressively less Influence/Credibility benefit over time, and this decay is visible to everyone, not hidden.

This directly answers loophole #2 (alliance domination) without requiring anyone to prove a syndicate exists.

---

## 12. Anti-Snowball: Rank-Based Friction

The single biggest structural fix in v2. Directly addresses loophole #1 (rich-get-richer).

- **Higher-ranked players** face incrementally higher trading "taxes" (a small transaction fee that scales with current rank position), stricter investigation thresholds (easier to investigate successfully), and higher lobbying costs.
- **Lower-ranked players** get slightly cheaper lobbying and marginally more frequent Evidence/Influence trickle — never free rewards, never a handout, just reduced friction.
- This is a continuous curve, not a fixed leader/underdog binary — it recalculates with the daily Index update.

---

## 13. Inactive Players

Companies remain tradable even if the owner goes inactive. After several inactive days, **NPC autopilot** kicks in — but strictly conservative:

- **NPC mode holds position and abstains on all votes.**
- **NPC mode never trades, never lobbies, never spends AP on the player's behalf.**

This exists purely so an inactive player's stock doesn't vanish from the market — not to keep them competitively relevant. Going inactive is never a viable "safe" strategy; it simply freezes you in place while the active game moves on.

---

## 14. Weekly World Events

Replaces v1's separate "random weekly + monthly mega-events" split — at an 8-week season, monthly-cadence events barely register as a system. Instead: **the Finance institution seat chooses one world event per week** from a short randomized list. This is correctly scaled to the season length and folds cleanly into the unified political layer instead of being a separate admin-triggered system.

**The event catalog, with concrete effects:**

| Event | Effect | Duration |
|---|---|---|
| Market Crash | All stock prices drop 10% | 24h |
| Audit Week | Every player's trades from the past 48h are published in the newspaper | Instant reveal |
| Media Frenzy | All rumor price impact doubled | 1 week |
| Liquidity Boom | All stock prices rise 5% | 24h |

Finance picks 1 of 3 randomly-offered options each week — not the full catalog, to keep the choice fast and to preserve some unpredictability in what's even on offer.

---

## 15. Secret Objectives — Cut

v1 had 8 hidden per-player win conditions. These conflict with the stated v2 goal of "one leaderboard" — multiple parallel win-conditions muddy a single Index. **Cut entirely for v2.** The Index is the only goal. If replay value is wanted later, this can return as a Season 2 experiment without touching core architecture (see Section 17).

---

## 16. Season Structure

- 8 players, 8 weeks (2 months), no eliminations
- Week 1: cold-start institution assignment (random draw, since Influence starts equal)
- Weeks 2-7: full live lobbying, weekly world events, rank-based friction active throughout
- Week 8: finale — Index freezes, final rank determines the winner

**Finale tie-break:** highest Credibility wins, then earliest account creation as final fallback.

**What a low-ranked player does all season:** institution control is Influence-based, not rank-based — a last-place player can still out-lobby everyone for Media or Intelligence in any given week and meaningfully shape that week's events. This is the built-in comeback mechanic and should be stated plainly to players at season start so it doesn't feel accidental.

**Player profiles.** Every player has a minimal public page showing their ticker, current rank, rank history (a simple sparkline), past Institution/Council terms held, and Credibility trend. This gives players something concrete to check before lobbying, voting, or negotiating with someone — right now nothing in the design lets you look up another player's track record.

**The finale.** Week 8's processing freezes the Index, but the moment deserves more than a silent database freeze after two months of play. The final Halaldor Times issue is a special edition: final rankings, a short AI-generated retrospective pulling highlights from the season's `game_events` (biggest scandal, most enacted Laws, most accurate predictor, wildest rumor), and the winner's reveal. This is the emotional payoff of the whole season — worth being deliberate about, not an afterthought.

---

## 17. Architecture Philosophy — Built to Add, Remove, and Scale

The whole point of the v2 simplification is that the *core loop* (Index, AP economy, active window, 4 resources) is now small and stable enough that new systems can be added or removed without touching it. Practically, this means:

- **Config-driven, not hardcoded.** AP costs, weekly allowances, Index category weights, friction curve values — all live in a single tunable config table, not scattered constants in code. Rebalancing the game is a data change, not a redeploy.
- **Feature flags per system.** Complaints, syndicates, association indicators, artifacts — each is toggleable independently. A future season could run with syndicates off and see how the game plays without them, with zero code changes.
- **A generic modifier/effect system**, not bespoke tables per mechanic. Institution control, artifact effects, rank-based friction, and lobbying bonuses are all just **temporary modifiers with an expiry timestamp** applied to a player or the global game state. Adding a new temporary effect later means inserting a new modifier type, not building new schema.
- **An event log as the backbone.** Every meaningful action (trade, rumor, investigation, lobby, contract) writes to one central event table. The daily Index calculation, the activity feed, and any future feature all read from this single source of truth instead of each maintaining separate state.
- **New actions plug into the AP menu, not a new system.** If a future feature needs a player-facing action, it's added as a new row in the actions/costs config with its own AP cost — the daily engine doesn't need to change to accommodate it.

The result: v2 is not just simpler to *play* — it's simpler to *extend*. See the companion Build Prompt for the concrete schema and Edge Function architecture that implements this.
