# HALALDOR

**HALALDOR** is a season-long, browser-based market-and-power simulation for eight players. Every player *is* a publicly traded company — you trade each other's stock, chase political power, spread and chase down rumors, run investigations, negotiate contracts, and try to top a hidden ranking system that nobody can see the exact math of, including you.

A season runs for **8 weeks**, with a live **6:00 PM – 11:59 PM IST** Active Window every day. Outside that window the app is read-only.

<img width="2798" height="1480" alt="image" src="https://github.com/user-attachments/assets/a843fc80-f987-4c03-9c57-654fcf461db5" />
<img width="2818" height="1498" alt="image" src="https://github.com/user-attachments/assets/a35c29c0-b093-4479-b688-302d548babc4" />
<img width="2848" height="1466" alt="image" src="https://github.com/user-attachments/assets/c7e6f7b9-4555-4fc0-b0b2-45c6ea16a700" />


---

## How It Works

Eight founders start identical, each running a company listed at **100.00** with 100 shares:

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

A ninth account — the **Admin** — runs the season from a control room and never plays (no stock, no resources, no rank).

There is no single winning strategy. You can win as the best trader, the most trusted politician, the sharpest rumor-monger, the most feared investigator, or the player everyone quietly underestimates.

### Resources

| Resource | Start | What It Does |
|---|---|---|
| Coins | 1,000 | Buys shares, contracts, lifestyle assets, and bounties. No weekly top-up. |
| Influence | 100 | Fuel for sealed Institution bids. Refills to 100 every week. |
| Credibility | 100 | Your reputation (0–100). Moves with rumors, investigations, and law penalties — decides more ties than any other stat. |
| Evidence | 3 | Spent to open investigations. Refills to 3 every week. |
| Action Points | 8/day | Your daily action budget. No rollover. AP is only spent on success — a failed action never costs AP. |

### Core Systems

- **Stock Market** — Every player is a tradeable stock. Prices move with volume (~0.2% per share, capped at 10%/trade). Rank-based friction fees mean the higher you climb, the more it costs to trade.
- **The Halaldor Index** — A hidden per-player score recalculated nightly from six weighted components: Valuation (30%), Portfolio (20%), Reputation (20%), Prediction (10%), Institution (10%), and Investigation (10%). Only your public rank is visible, never your raw score.
- **Three Institutions** — Media, Finance, and Intelligence seats, won weekly via sealed Influence bids. Each carries unique powers, checked by a Two-of-Three approval rule for actions targeting other players.
- **The Council** — Two elected seats voted on weekly. Can enact one of 13 pre-defined Laws per week (economic, social, judicial, or the capstone Martial Law) or call a Community Vote.
- **Rumors & Investigations** — Publish rumors with a claimed evidence level and wait out a resolution delay; open investigations that cost AP + Evidence and can swing another player's Index standing.
- **Contracts, Complaints, Syndicates & Bounties** — Peer-to-peer mechanics for deal-making, secret alliances, and public accountability.
- **Bankruptcy & Inactivity** — Automatic grace periods, forced liquidation, and NPC mode for players who go quiet.

The full rulebook — every AP cost, every Law, every Index weight, every formula — is laid out in the [Player Briefing](./HALALDOR_Player_Guide.pdf).

---

## Tech Stack

- **Frontend:** React + TypeScript, built with Vite
- **Backend:** [Supabase](https://supabase.com) (Postgres, Auth, Edge Functions)
- **AI:** Gemini, used server-side only (rumor resolution, weekly Times headline drafts) — no client code ever holds a model key
- **Styling:** Mobile-first, dark-mode-only UI

The client is a thin, config-driven layer. Game state, resolution logic, and scheduled jobs (daily/weekly processing, rumor resolution, Index recalculation) all live in Supabase Edge Functions and Postgres — the frontend never mutates game state directly.

---

## Getting Started

### Prerequisites

- Node.js and npm
- A Supabase project (for full functionality — see below)

### Run locally

```bash
npm install
npm run dev
```

Without Supabase environment variables configured, the app stops at a setup screen. With them connected, it reads live authenticated player, market, season, and event data — there's no bundled fixture/demo state.

### Environment variables

```text
VITE_SUPABASE_URL=<your Supabase project URL>
VITE_SUPABASE_ANON_KEY=<your Supabase anon/public key>
```

Never set `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_DB_PASSWORD`, or `GEMINI_API_KEY` in the frontend environment — these are server-only secrets and belong in Supabase Edge Function secrets or local admin scripts.

---

## Architecture

- `supabase/migrations/` — the database boundary for all config-driven game state. Current migrations run `0001` through `0032`.
- **One AP action menu** — all player actions route through a single handler, which calls Supabase Edge Functions rather than mutating client state directly.
- **Extension primitives** — `game_config`, `feature_flags`, `action_costs`, `modifiers`, and `game_events` tables. New mechanics should extend these rather than hardcoding bespoke state.
- **Server-only AI** — Gemini calls live exclusively inside rumor/newspaper resolution Edge Functions.

### Edge Functions

| Function | Purpose |
|---|---|
| `onboard-player` | Player onboarding |
| `game-action` | The single entry point for all AP-costing player actions |
| `process-daily` / `process-weekly` | Nightly and weekly game-state ticks |
| `resolve-rumors` / `resolve-investigations` / `resolve-predictions` / `resolve-votes` | Async resolution of time-delayed mechanics |
| `process-complaints` | Complaint escalation to the Intelligence queue |
| `calculate-index` | Nightly Halaldor Index recalculation |
| `generate-halaldor-times` / `finalize-halaldor-times` | Weekly newspaper drafting and publishing |
| `admin-action` | Admin control-room operations |
| `start-season` | Season kickoff |

---

## Deployment

Full deployment steps — build commands, hosting env vars, Supabase migration/function deploy commands, and a pre-publish secret-scan check — are documented in [DEPLOYMENT.md](./DEPLOYMENT.md).

In short:

```bash
# Frontend
npm ci
npm run build   # outputs to dist/

# Backend
npx supabase db push --linked --yes
npx supabase functions deploy onboard-player game-action process-daily process-weekly \
  resolve-rumors resolve-investigations resolve-predictions resolve-votes \
  process-complaints calculate-index generate-halaldor-times finalize-halaldor-times \
  admin-action start-season --project-ref <your-project-ref>
```

Only `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` should ever reach the deployed frontend. Everything else — Gemini keys, service-role keys, DB passwords — stays in Supabase secrets.

---





