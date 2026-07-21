# HALALDOR — Official Player Briefing
*An eight-week market & power simulation for four to eight players*

---

## 1. Welcome to Halaldor

Halaldor is a season-long simulation where every player **is** a publicly traded company. You trade each other's stock, chase political power, spread and chase down rumors, run investigations, break and honor contracts, and try to finish the season on top of a ranking system that nobody can see the exact math of — including you.

A season runs for **eight weeks** with four to eight players. Every day has a live **Active Window** — currently **6:00 PM to 11:59 PM IST** — during which the floor is open. Outside that window the app is read-only: you can look, but you cannot act.

**There is no single winning strategy.** You can win by being the best trader, the most trusted politician, the sharpest rumor-monger, the most feared investigator, or the player everyone quietly underestimates. The Index rewards a mix of all of it (see Section 5).

**The eight founding companies of Season 1:**

| Ticker | Company |
|---|---|
| AMM | Ammar Holdings |
| AYA | Ayaan Capital |
| FAR | Faris Ventures |
| HAS | Hasan Group |
| IBR | Ibrahim Works |
| JAS | Jassim Trading |
| SUH | Suhaib Labs |
| ZUH | Zuhaib Industries |

A ninth account — the **Admin** — runs the season from a control room. Admin never plays: no stock, no resources, no Index rank. Admin starts and pauses the season, edits live config, toggles optional systems, forces processing jobs, and posts announcements.

---

## 2. Your Resources

Every founder starts identical. What you do with it is the whole game.

| Resource | Starting Value | What It Does |
|---|---|---|
| Coins | 1,000 | Buys shares, contracts, lifestyle assets, and bounties. Refreshed only by playing well — there is no weekly top-up. |
| Influence | 100 | Fuel for sealed Institution bids. Refills to 100 every week regardless of what you spent. |
| Credibility | 100 | Your reputation, 0–100. Moves with rumors, investigations, and law penalties. It is also the tiebreaker almost everywhere in the game. |
| Evidence | 3 | Spent to open Investigations. Refills to 3 every week. |
| Action Points (AP) | 8 / day | Your daily budget for every paid action. Unused AP does not carry over. |

**Strategy tip:** Credibility is the quiet resource that decides more ties than any other number in the game. Council elections, sealed-bid ties, the season finale itself — all fall back to Credibility before anything else. Guard it like it's your real reputation, because in this game, it is.

---

## 3. Action Points & the Daily Rhythm

AP is reserved *after* an action succeeds, never before — a failed action never costs you AP.

| Action | AP Cost |
|---|---|
| Trade | 1 AP |
| Negotiate a contract | 1 AP |
| Verify a rumor | 1 AP |
| File a complaint | 1 AP |
| Submit a prediction | 1 AP |
| Post a bounty | 1 AP |
| Use an artifact | 1 AP |
| Create / invite to a syndicate | 1 AP |
| Lobby for an Institution seat | 2 AP |
| Publish a rumor | 2 AP |
| Investigate | 3 AP |

**Free actions (no AP cost):** casting a Council ballot, voting on a Community/Emergency/Martial Law vote, co-signing or proposing a Law, approving or signing off an Institution action, seconding a complaint, choosing a Times headline or a world event, responding to a contract or syndicate invite, fulfilling an already-accepted contract, awarding a bounty, and buying or liquidating a lifestyle asset.

**The daily/weekly rhythm, all automatic:**
- **Every night** (just after the Active Window closes): AP resets to 8, expired modifiers and artifacts clear, lapsed law proposals expire, bankruptcy grace periods are checked, contract breaches are enforced, expired bounties refund, and rumors/investigations/predictions/complaints/inactivity are all processed.
- **Every night, shortly after:** the Halaldor Index recalculates and every player's public rank updates.
- **Every hour:** due rumors resolve and due community votes close.
- **Every Sunday** at close: sealed Institution bids reveal and settle, the Council election closes, the weekly Times edition publishes, world events refresh, and the season advances one week.

You do not need anyone to press a button for the season to move — this all runs on an automatic schedule.

---

## 4. The Stock Market

Every player is also a stock. At kickoff every company lists at **100.00** with **100 shares**, all owned by the founder.

**How a trade settles:**
- **Buying** costs the share price **plus** a fee; the fee is added to what you pay.
- **Selling** pays the share price **minus** the same fee; the fee comes out of what you receive.
- Every share you buy needs a real seller on the other side.

**The fee — rank friction — punishes success and subsidizes the underdog:**

| Public Rank | Fee Adjustment |
|---|---|
| #1–2 | +3.0% |
| #3–4 | +1.5% |
| #5–6 | 0% |
| #7–8 | −1.0% |

**Watch out:** In a 4-player game, nobody ever reaches rank 7–8. The tax bands are fixed at ranks 1–2 / 3–4 / 5–6 / 7+, so with only 4 players the best possible fee is a flat 0%. The discount tier only exists once seven or eight players are seated.

Price moves with volume: every share traded nudges the price roughly 0.2% in the direction of the trade, capped at 10% in a single trade.

**Other things that touch the fee or the price:**
- A **Windfall Tax** law adds +10 percentage points to the target's fee for their next 3 trades — stacks with rank friction.
- A **Liquidity Note** artifact shaves 1 point off your very next trade's fee.
- Members of an unexposed secret syndicate trade *each other's* stock at 0% fee, full stop (Section 14).
- A **Price Freeze** law locks a target's price for 24 hours: trades still settle, but the price will not move.

You cannot be your own counterparty — trading your own stock is blocked outright.

---

## 5. The Halaldor Index — How Your Rank Is Calculated

**Read this section twice.**

Every player has a hidden **raw score**, recalculated every night, built from six weighted components. Nobody — including Admin in the normal course of play — sees another player's raw number. What is public is only your **rank** and a short note on whether you moved up or down since yesterday.

| Component | Weight | What Feeds It |
|---|---|---|
| Valuation | 30% | Your stock price, compared against everyone else's price that day. The single heaviest factor. |
| Portfolio | 20% | The total market value of every share you hold across all eight stocks, compared against the field. |
| Reputation | 20% | Simply your current Credibility (0–100). |
| Prediction | 10% | Your career hit-rate on resolved predictions: correct guesses ÷ total guesses. |
| Institution | 10% | 0 if you hold no seat this week. If you hold a seat: a base score plus a bonus per approved Institution action. |
| Investigation | 10% | Your career success rate as an investigator: successful cases ÷ total cases opened. |

**The math:** Each of the six components is scored 0–100 for the day (Valuation and Portfolio are scored relative to the whole field; Reputation is your Credibility directly; the other three are rate-based). Your raw score is the sum of each component multiplied by its weight above, minus any active penalty from a recent successful investigation against you or an exposed syndicate you belonged to (each knocks a fixed amount off for 7 days). Everyone is then sorted by raw score — ties break to Credibility, then to whoever joined the Exchange earliest.

The **Institution** score is zero all week unless you actually hold a seat and use its powers, and the **Prediction** and **Investigation** scores are lifetime rates — a single lucky guess or one botched case barely moves them, but a consistent record compounds.

Recalculation happens automatically every night and is **idempotent** — running it twice in one day changes nothing. Once the season finale hits, the Index freezes permanently.

---

## 6. The Three Institutions

Media · Finance · Intelligence — won weekly, held for free.

Three seats exist every week, filled by **sealed Influence bids**: you commit an Influence amount privately (2 AP to lobby), nobody sees the bids until the weekly close. Highest bid wins; ties break to Credibility, then to who bid first. In week 1, seats are assigned by random draw.

- A seat cannot be held by the same player two weeks running.
- Every Institution power is a free action once you're seated.
- Winning a seat carries a chance (currently 35%) of an expiring artifact.

| Seat | Powers |
|---|---|
| Media | Choose the week's Times headline (1 of 3 AI-drafted options), highlight a rumor for extra visibility, or interview a player. |
| Finance | Postpone an active investigation, call an Emergency Vote (all 8 players, majority to pass), or pick one of three offered World Events for the week. |
| Intelligence | Open an investigation directly, pull a system clue on unusual cooperation between players, or request an audit that reveals a target's recent trades. |

Powers that affect another player need **two-of-three approval** from the sitting Institution holders (your own submission counts as the first), and some additionally require a Council sign-off. Approved actions stay hidden from the public event log for a set window before declassifying automatically.

**Strategy tip:** Unhappy with a seat-holder? Four other players co-signing a Vote of No Confidence opens a public vote; five approvals (scaled down for smaller lobbies) dissolves the seat and redraws it immediately from the runner-up bids. A single Council member can fast-track a VoNC straight to a vote without waiting for four co-signers.

---

## 7. The Council & the Thirteen Laws

Two Council seats are filled every **Sunday** by a fully public vote — everyone casts one ballot, self-voting is allowed, top two vote-getters win (ties break to Credibility, then account age). A Council seat cannot repeat two weeks running.

**What the Council can do, every week:**
- **One weekly move** — either propose one Law from the book below, *or* call one Community Vote. Not both. A failed Martial Law vote still burns the week's move.
- Host a free, public **Weekly Meeting** — a text post to the whole floor, independent of the weekly move.
- Sign off on flagged Institution actions (needs one of the two Council members).
- Fast-track a Vote of No Confidence, skipping the usual four-cosigner requirement.

A Law needs **both** Council members to sign — the proposer plus the other seat, within a **6-hour window** or the proposal lapses unused. The same target cannot be lawed two weeks running, nobody can target themselves, and neither Council member can target their own partner.

| Law | Category | Effect |
|---|---|---|
| Windfall Tax | Economic | Target's next 3 trades carry an extra +10% fee. |
| Stimulus Package | Economic | Target instantly gains 3 Influence and 2 Evidence. |
| Price Freeze | Economic | Target's stock price is locked for 24 hours. |
| Seizure | Economic | 5% of the target's Coins are confiscated to the Treasury. |
| Gag Order | Social | Target cannot publish rumors for 48 hours. |
| Truth Serum | Social | The target's very next rumor resolves instantly and truthfully. |
| Propaganda Decree | Social | Doubles the price impact of the Media-featured headline for a week (no target). |
| Public Records Act | Social | The target's last 5 trades are published for everyone to see. |
| Order Investigation | Judicial | Forces Intelligence to open an investigation on the target (blocked if Intelligence already used their power that week). |
| Jail | Judicial | Target's AP freezes at zero for 24 hours — no trading, lobbying, publishing, artifact use, or law co-signing. |
| House Arrest | Judicial | Target's daily AP allowance is halved for 48 hours. |
| Pardon | Judicial | Clears any active law modifier on the target immediately. |
| Martial Law | Capstone | No target. Requires an additional 5-of-8 community vote. If it passes, the Council gains all three Institution powers for 24 hours. |

**Risk:** Martial Law is the one Law that can fail twice. It needs both Council signatures first, then a separate community majority. If the community vote fails, the Law is vetoed — but the Council's weekly move is still spent. No retry that same week.

---

## 8. Rumors & the Truth Engine

Publishing a rumor costs 2 AP. You name a target, write the claim, state a **source**, and declare a **claimed evidence level** — low, medium, or high.

| Claimed Evidence | Resolution Delay | If It's False |
|---|---|---|
| Low | 48 hours | Standard penalty |
| Medium | 60 hours | Standard penalty |
| High | 72 hours | Standard penalty **plus an extra 5-point hit** |

You may publish **anonymously** for an extra 25 Coins — your name is hidden from the public event, though the game still tracks the effect on your own Credibility internally.

**The math:** Rumors are not judged on vibes — the Truth Engine reads a real dossier. When a rumor resolves, the server hands the AI a dossier of the accused player's actual verified activity from the past week: their trade volume, any seats held, laws enacted against them, breached contracts, escalated complaints, and secret-alliance ties. Dramatic claims with nothing behind them in that dossier resolve **false**, no matter how confidently you claimed "high" evidence. Publish what you can half-prove.

**What happens at resolution:**
- **True**: publisher gains 5 Credibility.
- **False**: publisher loses 10 Credibility (15 total if claimed "high" evidence).
- The stock price of a named target moves with the verdict — roughly ±5% at full strength, doubled if it was the week's featured headline under a Propaganda Decree, doubled again during a Media Frenzy world event.
- A publisher with Credibility below 30 gets almost no price impact either way.

Any other player can **verify** an open rumor for 1 AP — publicly staking their own name on it before the verdict lands. A **Truth Serum** law forces a target's next rumor to resolve instantly, and always true.

---

## 9. Investigations

Opening an investigation costs 3 AP plus at least 1 Evidence, spent up front whether you win or lose. You cannot open a second investigation against the same target and type while one is already active or recently failed.

**Watch out:** A player-initiated investigation only succeeds if the target actually looks suspicious. Spending Evidence on someone who's done nothing wrong is a wasted bet.

A target needs **2 or more suspicion points** for a general investigation to succeed:

| Signal | Points |
|---|---|
| Traded 4+ times in the last 7 days | +1 |
| Currently holds an Institution or Council seat | +1 |
| Recently sanctioned by an enacted Council law | +1 |
| Named in an escalated complaint | +2 |
| Breached a contract in the last 7 days | +2 |
| Belongs to a secret, unexposed syndicate | +2 |

A **secret_alliance** investigation is different: it succeeds only if the target genuinely belongs to an unexposed syndicate. Investigations opened by Council order, an escalated complaint, or an Intelligence power always resolve successfully.

**On success:** your spent Evidence is refunded, you gain 5 Credibility, the target takes a hidden Index penalty for 7 days, and you have a 35% shot at a random artifact. If it exposes a syndicate, every member takes the Credibility hit and Index penalty.

**On failure:** your Evidence is gone, you lose 5 Credibility, and the target gains 1 Credibility for coming up clean.

Investigations resolve against a bankrupt target normally, and a target under Jail or House Arrest can still be investigated.

---

## 10. Contracts

A contract is a private, binding promise between two players — Coins, shares, or an artifact in either direction. Proposing one costs 1 AP; default deadline is 48 hours.

**The lifecycle:**
- **Propose** (1 AP) — the offerer must hold what they're promising, checked immediately.
- **Accept** (free) — both sides re-checked at acceptance time.
- **Reject** (free) — ends it.
- **Counter** (1 AP) — rejects the original and creates a fresh linked proposal in one move.
- **Fulfill** (free) — the actual settlement. An accepted contract does nothing on its own; either party triggers fulfillment to move the promised assets atomically.

**Watch out:** Accepting is not the same as settling. A contract sits in "accepted" limbo until someone actually fulfills it. If the deadline passes with it still unfulfilled, it auto-breaches: the offerer loses 10 Credibility and a public event announces the breach.

If either party goes bankrupt while a contract sits accepted-but-unfulfilled, it breaches immediately.

---

## 11. Complaints

Filing a complaint (1 AP) flags a specific public event for review. It sits open until **three other players second it**, at which point it auto-escalates into Intelligence's queue as a free investigation lead (no Evidence spent). Toggleable off entirely by Admin.

---

## 12. Predictions

Every week, one question opens automatically: *"Which ticker tops the Index at the close of week N?"* Submitting an answer costs 1 AP and locks the moment the question's deadline hits.

Resolution is automatic: the server checks the real Index rank-1 player from that week and grades every bet against it. Correct guesses earn +3 Credibility. Your lifetime prediction accuracy also directly feeds the Prediction component of your Index score.

---

## 13. Artifacts

Every artifact expires — there is no permanent one. They arrive from winning an Institution seat, winning a Council seat, or a successful investigation, each roll at a **35% chance**. Using one costs 1 AP.

| Artifact | Rarity | Expires | Effect |
|---|---|---|---|
| Liquidity Note | Common | 7 days | Cuts 1 percentage point off your very next trade's fee. |
| Briefing Pass | Common | 7 days | Reveals one sealed Institution result right after the weekly close. |
| Credibility Shield | Rare | 10 days | Halves the size of your next negative Credibility hit. |
| Evidence Cache | Rare | 10 days | Grants +1 Evidence the moment you acquire it. |

Artifacts can be traded to another player as part of a contract.

---

## 14. Syndicates

A syndicate is a secret alliance of up to three players. Creating one costs 1 AP; inviting a player costs 1 AP and reserves a seat until they respond. Membership stays completely private until exposed.

**Strategy tip:** Staying secret has a real benefit: while your syndicate stays unexposed, every trade between its members carries **zero fee** — no rank friction at all, even at rank #1. It's the one clean way around the market's tax on success, as long as nobody finds out.

The only way in is a targeted **secret_alliance** investigation — and it only succeeds if the target genuinely belongs to a real, unexposed syndicate. If it lands, every member is exposed publicly, takes a Credibility hit, and eats a 7-day Index penalty. The trading perk disappears the instant exposure happens.

---

## 15. Bounties

Post a public bounty (1 AP) with a minimum 10-Coin reward, held in escrow the moment you post it. Optionally name a target, or leave it open.

You — the poster — are the sole judge. Award it to anyone else at any time (a free action) and the escrow pays out instantly. If nobody's claimed it within **7 days**, it automatically refunds to you in full.

**Strategy tip:** A leader flush with Coins can put a real price on catching a syndicate, exposing a liar, or settling a score — while anyone on the floor has an open incentive to go earn it.

---

## 16. World Events

Each week, the sitting Finance seat-holder is offered three of the four world events, chosen at random, and picks one as a free action.

| Event | Duration | Effect |
|---|---|---|
| Market Crash | 24 hours | Every stock price drops 10% instantly. |
| Liquidity Boom | 24 hours | Every stock price rises 5% instantly. |
| Audit Week | Instant | The last 48 hours of every trade become publicly visible. |
| Media Frenzy | 7 days | Rumor price impact doubles across the board. |

---

## 17. Lifestyle Assets

A pure Coins sink — purchases cost 0 AP and never touch your Index score. Rank is checked only at the moment of purchase.

| Asset | Tier | Rank Gate | Cost (Coins) |
|---|---|---|---|
| Gold Bar | 1 | Any rank | 200 |
| Sports Car | 2 | Rank #5 or better | 500 |
| Yacht | 3 | Rank #3 or better | 1,000 |
| Private Jet | 4 | Rank #1 only | 2,500 |

You can voluntarily liquidate any asset for a 50% buyback at any time. You cannot re-buy a rank-gated tier while below its requirement.

---

## 18. Bankruptcy

Going bankrupt is not instant ruin — but it is a real, structured fall.

- Coins dip below zero → bankruptcy triggers immediately.
- Any of your accepted-but-unfulfilled contracts breach the moment this happens.
- You get a **24-hour grace period** to climb back to zero or above on your own.

If still negative when the grace period ends, forced liquidation runs in strict order:
1. Lifestyle assets, cheapest first, at 50% buyback.
2. Shareholdings, largest position first, sold at market price.
3. Artifacts, confiscated outright — no compensation.

If still negative after all three: your balance floors at zero, you lose 5 more Credibility, and you wear a public Bankrupt badge for 7 days.

**Strategy tip:** Bankrupt does not mean powerless. You keep any seat you're already holding. It only blocks you from lobbying for a *new* seat or running for Council while the badge is active. And a Windfall Tax on a bankrupt player simply fizzles — no crash, no spiral.

---

## 19. Going Quiet — Inactivity & NPC Mode

Miss three consecutive days without taking any action and the game flags you as **NPC mode**: you hold your position, abstain from every vote, and cannot trade, lobby, publish, or spend AP. Your stock stays fully tradable by everyone else.

**Strategy tip:** Coming back is automatic — just open the app. The instant you're back and the app is open (it checks in every 60 seconds while signed in), NPC mode clears itself and you're back in play immediately. No penalty, no admin intervention required.

---

## 20. The Season & the Finale

A season runs **8 weeks**. At the close of week 8, the finale triggers: everything still in flight gets force-resolved — open rumors, active investigations, pending votes, and anyone mid-bankruptcy-grace-period all settle immediately.

The Index is then **frozen for good**. The winner is whoever holds rank #1 at that frozen moment; ties fall to Credibility, then to whoever joined the Exchange earliest. A special finale edition of the Halaldor Times publishes automatically.

---

## 21. The Halaldor Times

Every week, the newsroom drafts three possible breaking-news headlines from that week's real events. Whoever holds the Media seat picks one (a free action) along with a featured rumor; if the Media holder is inactive, the first option is used automatically. A **Propaganda Decree** law doubles the price impact of that week's featured headline.

---

## 22. Quick Reference — Every Number in One Place

**Core rhythm**

| Item | Value |
|---|---|
| Season length | 8 weeks, finale at week 9 |
| Players | 4–8 |
| Active window | 6:00 PM – 11:59 PM, Asia/Kolkata (IST) |
| Council voting day | Sunday |
| Daily AP allowance | 8, no rollover |
| Inactivity threshold | 3 days |

**Index weights**

| Component | Weight |
|---|---|
| Valuation | 30% |
| Portfolio | 20% |
| Reputation | 20% |
| Prediction | 10% |
| Institution | 10% |
| Investigation | 10% |

**Rumors & investigations**

| Item | Value |
|---|---|
| Rumor: true bonus | +5 Credibility |
| Rumor: false penalty | −10 Credibility (−15 if claimed "high" evidence) |
| Rumor resolution delay | 48h low · 60h medium · 72h high |
| Anonymous rumor surcharge | 25 Coins |
| Base rumor price impact | 5%, cut sharply if publisher Credibility < 30 |
| Investigation success bonus | +5 Credibility, Evidence refunded, 35% artifact chance |
| Investigation failure penalty | −5 Credibility to investigator, +1 to target |
| Investigation suspicion threshold | 2+ points needed to succeed |
| Target Index penalty (7 days) | On any successful investigation |

**Money & power**

| Item | Value |
|---|---|
| Market price impact per share | ~0.2%, capped at 10% per trade |
| Weekly Influence refresh | 100 |
| Weekly Evidence refresh | 3 |
| Contract breach penalty | −10 Credibility |
| Correct prediction bonus | +3 Credibility |
| Artifact grant chance (seats & investigations) | 35% |
| Minimum bounty | 10 Coins |
| Bounty expiry (auto-refund) | 7 days |
| Treasury redistribution | Weekly, split evenly between the bottom 2 ranks |

**Feature flags currently ON:** Complaints · Syndicates · Association Indicators · Artifacts · World Events — all toggleable live by Admin without a deploy.

*This briefing reflects the live season configuration at time of writing. Admin can adjust any of these numbers between seasons — if something here ever disagrees with what the app shows you, trust the app; it is always the source of truth.*
