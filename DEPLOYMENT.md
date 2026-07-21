# HALALDOR Deployment

## Frontend Hosting

Build command:

```bash
npm ci
npm run build
```

Publish directory:

```text
dist
```

Required hosting environment variables:

```text
VITE_SUPABASE_URL=https://lmbidysazhveftdozhxh.supabase.co
VITE_SUPABASE_ANON_KEY=<public anon key>
```

Do not add these to Vercel, Netlify, or any browser/static frontend host:

```text
SUPABASE_SERVICE_ROLE_KEY
SUPABASE_DB_PASSWORD
GEMINI_API_KEY
```

Those secrets belong only in Supabase Edge Function secrets or local admin scripts.

## What Ships

The frontend deployment should contain only `index.html`, compiled assets, `favicon.svg`, `_headers`, and `_redirects`.

These local files are intentionally excluded from source uploads:

```text
.env*
node_modules
dist
.claude
supabase
scripts
*.md
*.pdf
*.tsbuildinfo
```

## Supabase Backend

Backend updates are deployed separately:

```bash
npx supabase db push --linked --yes
npx supabase functions deploy onboard-player game-action process-daily process-weekly resolve-rumors resolve-investigations resolve-predictions resolve-votes process-complaints calculate-index generate-halaldor-times finalize-halaldor-times admin-action start-season --project-ref lmbidysazhveftdozhxh
```

Set server-only secrets in Supabase:

```bash
npx supabase secrets set GEMINI_API_KEY=<key> --project-ref lmbidysazhveftdozhxh
```

## Final Security Check

After building, scan the output before publishing:

```bash
rg "SUPABASE_SERVICE_ROLE_KEY|SUPABASE_DB_PASSWORD|GEMINI_API_KEY|service_role" dist
```

This command should print nothing.
