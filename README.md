# HALALDOR v2

The active app is a Supabase-backed HALALDOR v2 client. It does not ship with fixture game state: without Supabase environment variables it stops at a setup screen, and with Supabase it reads authenticated player, market, season, and event data.

## Run

```bash
npm install
npm run dev
```

The UI is mobile-first, dark-mode-only, and organized around the locked rules: four resources, 8 AP per day, an active 18:00-23:59 window, public rank with transparent movement factors, a sealed institution lobby, and a separate two-seat Council.

## Architecture handoff

- `supabase/migrations/0001_halaldor_core.sql` is the database boundary for the config-driven game state.
- UI actions are intentionally routed through one AP action menu; when Supabase is connected these handlers should call action Edge Functions rather than mutate client state.
- `game_config`, `feature_flags`, `action_costs`, `modifiers`, and `game_events` are the extension primitives. New mechanics should prefer those tables over bespoke state.
- Gemini belongs only in server-side rumor/newspaper resolution functions; no client code contains an API key or model call.

### Supabase deployment

After applying migrations, deploy the Edge Functions so the browser uses the current CORS and auth handlers:

```text
supabase link --project-ref lmbidysazhveftdozhxh
supabase functions deploy onboard-player --no-verify-jwt
supabase functions deploy game-action --no-verify-jwt
```



Deploy the remaining server jobs after the migration set is applied:

```text
supabase functions deploy process-daily --no-verify-jwt
supabase functions deploy process-weekly --no-verify-jwt
supabase functions deploy resolve-rumors --no-verify-jwt
supabase functions deploy resolve-investigations --no-verify-jwt
supabase functions deploy resolve-predictions --no-verify-jwt
supabase functions deploy resolve-votes --no-verify-jwt
supabase functions deploy process-complaints --no-verify-jwt
supabase functions deploy calculate-index --no-verify-jwt
supabase functions deploy generate-halaldor-times --no-verify-jwt
supabase functions deploy finalize-halaldor-times --no-verify-jwt
supabase functions deploy admin-action --no-verify-jwt
supabase secrets set GEMINI_API_KEY=your_key_here
```

The current migration additions are `0019` through `0032`. If an older remote migration stops on an already-existing policy, apply only these additions in order through the Supabase SQL Editor, then deploy the functions.