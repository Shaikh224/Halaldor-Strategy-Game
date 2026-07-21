# HALALDOR v2 implementation status

The active entrypoint is Supabase-backed (`src/main.tsx` -> `src/AppLive.tsx`) and contains no fixture game state. Without Supabase environment variables it stops at setup; it never invents a season.

## Implemented

- Phase 0: Auth boundary, idempotent onboarding, exactly-8-player guard, full schema, seeds, public/private views, RLS, season start.
- Phase 1: Live dashboard, Realtime event refresh, server AP consumption, active-window enforcement, daily AP reset.
- Phase 2: Transactional trade settlement, Coins/shares transfer, rank-friction fee/discount, live market UI.
- Phase 3: Influence-debit sealed lobby, weekly Institution close, Council tally/term limits, Law proposal/co-sign/modifier primitives, public Politics UI.
- Phase 4: Contract accept/breach enforcement, expiring artifact storage/grant/sweep, live Systems UI.
- Phase 5: Delayed rumor records and server-side Gemini classification path.
- Phase 6: Investigation resolver, syndicate/association schema, evidence/credibility outcomes.
- Phase 7: Complaint seconding and three-seconder escalation.
- Phase 8: Server-generated Halaldor Times draft/finale issue path.
- Phase 9: Prediction resolver and config-weighted daily Index calculation with hidden raw score/public factors.
- Phase 10: Idempotent daily/weekly jobs, governance close, artifact grants, cron configuration.
- Phase 11: Authenticated admin control room, config/flag editing, pause/resume, season start, force daily/weekly jobs, live activity.

## Remaining verification / deployment gates

- Apply migrations to a real Supabase project and run the Week 0 dry run against eight authenticated accounts.
- Verify all Edge Functions with the Supabase/Deno runtime and configure `GEMINI_API_KEY`, cron URL/secret, and production redirect URLs.
- Finish end-to-end assertions for every Council Law guardrail, Treasury redistribution, Finale freeze/tie-break, and mobile browser pass.