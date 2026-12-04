# Phase 8 — deployment and operational runbook

**Release decision: NO-GO for production.** Version 0.8.0 is a QA candidate only. The complete build, migrations, security policies, external integrations and browser workflows have not passed runtime gates. Do not introduce real customers, cash orders, credentials or production data. Keep all payment methods disabled on any publicly accessible preview.

## Local verification (Windows / PowerShell)
Use Node 22, npm 10+, Docker Desktop and a current Supabase CLI compatible with the project (PostgreSQL 15). Install Deno 2 for Edge Function checking. In the extracted smartmart folder:

```powershell
npm ci
npm run lint
npm run test:isolated
npm run typecheck
npm test
npm run build
npm audit --audit-level=high
npx supabase start
npx supabase status
npx supabase migration up --local
npm run test:db
npx supabase db lint --local --level error --fail-on error
$files = Get-ChildItem supabase/functions -Filter index.ts -Recurse | Select-Object -ExpandProperty FullName
deno check --config supabase/functions/deno.json $files
```
For first-time setup without `package-lock.json`, use `npm install`; once committed, keep `npm ci`. On a **new disposable** local DB only, use `npx supabase db reset --local` to apply all 10 migrations (`0001`–`0010`) and development seed. Never reset a shared or production DB. Apply migrations 9 and 10 before serving all 29 updated functions, since Edge quotas, GST invoicing, return inspection, bulk import, image signing, loyalty redemption, and notification logging call their RPCs.

Copy `.env.example` to `.env.local`, set public API URL/anonymous key from local `supabase status`; do not put service role credentials in VITE variables. Copy `supabase/functions/.env.example` to `supabase/functions/.env`, set development mode, `ENABLE_MOCK_PAYMENTS=true`, `ENABLE_COD=true`, `ENABLE_RAZORPAY_TEST=false`, and `APP_ORIGINS=http://localhost:5173,http://127.0.0.1:5173`. Leave external AI disabled unless intentionally testing. Open one terminal for `npm run functions:serve`, another for `npm run dev`. Use local studio to provision accounts per AUTHORIZATION.md. Development fixtures are fictional.

### Browser and concurrency verification
Use a disposable seeded local database only, no remote URL. PowerShell:
```powershell
$env:SMARTMART_TEST_URL='http://127.0.0.1:54321'
$env:SMARTMART_TEST_ANON_KEY='<local anonymous key>'
$env:SMARTMART_TEST_SERVICE_ROLE_KEY='<local service role key>'
$env:SMARTMART_DISPOSABLE_TEST_DB='yes'
npm run test:auth-api
npm run test:checkout-api
node scripts/qa-fixtures.mjs
Get-Content .env.qa | ForEach-Object { $k,$v=$_ -split '=',2; [Environment]::SetEnvironmentVariable($k,$v.Trim("'"),'Process') }
$env:VITE_SUPABASE_URL=$env:SMARTMART_TEST_URL
$env:VITE_SUPABASE_ANON_KEY=$env:SMARTMART_TEST_ANON_KEY
npx playwright install chromium
npm run test:e2e
Remove-Item .env.qa
```
Stop any existing Vite dev server before E2E to use the test environment. QA fixtures create three confirmed test identities using the local service role, and an address. Do not run against existing business data. These browser tests cover public layout/unauthenticated denial, three portal logins and cross-portal denial, cart persistence and one mock checkout; they do NOT cover all fulfillment, refund, or race scenarios. The existing API race test competes for a last unit; add actual multi-session pack/refund/role revocation race tests before production. Check all traces for credentials before sharing; never upload raw local secrets.

## CI and release gates
`.github/workflows/qa.yml` runs on pushes, PRs and manual dispatch, using disposable Supabase and mock payments. It checks isolated tests, dependency-aware typechecking, Vitest, build, dependency advisories, Deno, DB reset, pgTAP, DB lint, live HTTP and Playwright. It has not run. Review action and CLI versions, pin action commit SHAs and dependency versions; generate and commit package-lock.json on first successful install; then require `npm ci` (until then CI falls back to `npm install` for bootstrapping). Branch protection should require this job, independent review and approved staging acceptance. Do not enable automatic production deployment. A failed gate is a stop, not a warning. Review the entire dependency advisory report; high-risk advisories must be resolved. Require clean build of same commit, migration dry run on a restored staging DB, independent security review, and manual approvals.

## Staging deployment (chosen baseline: Vercel static Vite + hosted Supabase)
1. Create a separate staging Supabase project, no production data. Set allowed Auth redirects, email confirmation, SMTP test provider and recovery; enable appropriate auth rate limits and CAPTCHA, and verify staff MFA policy before rollout. Verify backups, storage bucket privacy and RLS. Link CLI using a staging project reference and inspect `supabase migration list --linked`, then `supabase db push --dry-run` and `supabase db push` only after review. **Do not use `--include-seed`**. Verify migrations in both fresh DB and prior-version restored DB. All ten migrations must succeed.
2. Set Edge secrets using the hosted dashboard or secret manager. Supabase injects URL, anonymous and service role keys; do not expose service role. Configure exact HTTPS `APP_ORIGINS`, `SMARTMART_ENV=staging`, mock=false, COD=false, Razorpay test=false by default; leave AI off. Random >=32-character `RECONCILE_JOB_SECRET` and `ADVANCED_JOB_SECRET` only for scheduler. No live payment keys are accepted by current code. Test provider enablement only on an isolated staging project with test keys, test webhook and documented acceptance. No real charge or refund.
3. Deploy functions with `supabase functions deploy` after checking all names and configured JWT exceptions in config.toml. Verify JWT checks on customer/admin functions and signature/secret checks on webhook/jobs. Verify anonymous access, CORS, request quotas and RLS through actual HTTP. Only enable test-only workflows in an isolated test environment.
4. Import repo into Vercel, configure Vite, build command `npm run build`, output `dist`. Set only `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, `VITE_ENABLE_PWA=false` initially. vercel.json supplies SPA routing, security headers, no-cache worker, and `Content-Security-Policy-Report-Only`; verify nested routes and static asset delivery. Build checks are separate from deployment. Use protected preview deployment; don't point production domain until acceptance. Validate HTTPS, exact origins, headers and no private caching, and switch `Content-Security-Policy-Report-Only` in `vercel.json` to enforced `Content-Security-Policy` once report-only telemetry confirms zero false positives.
5. Do not deploy with real store data until GST/tax policy, cancellation/return/restocking, money handling, accessibility, privacy/retention, operational cash settlement and disaster recovery are complete and reviewed. Live payment integration is intentionally absent. No automatic production promotion supplied.

## Monitoring and alerts (configuration required)
Use hosted Supabase logs/metrics and Vercel build/runtime monitoring. Configure uptime checks on public storefront, auth recovery (synthetic account), catalog and protected endpoint denial. Alert on 5xx/429 spikes, webhook verification errors, stale pending or uncertain gateway orders, refund processing records, inventory discrepancies, RLS failures, slow queries, storage usage, disk usage and backup failures. Track age and count of held reservations and refund requests; assign named operators and escalation thresholds. Treat COD as staff-attested, not bank-confirmed. Never export raw customer addresses, bearer tokens, card data, or secrets to logs. Current code returns generic server errors; structured error correlation, external alert delivery and dashboards still need implementation/configuration. A job can return nonzero error counts with HTTP 200: monitor payload, not only status.

Scheduler: trusted server only, use secret manager. Call POST `payment-reconcile` with `Authorization: Bearer <RECONCILE_JOB_SECRET>`, JSON `{"action":"job"}` every 5–15 minutes in an enabled test environment; inspect counts and manual-review cases. Call POST `process-expiry-alerts` with `Authorization: Bearer <ADVANCED_JOB_SECRET>` daily. Both job endpoints independently authenticate. Never print secrets. Refund sweeper is not implemented; review processing refunds manually using original request and provider evidence. Never release an uncertain online reservation or retry a new gateway charge blindly. Disable jobs on restoration clones until reviewed.

## Backup and recovery
Set managed backups and PITR where available. Record plan-supported retention, recovery-point and recovery-time targets and actual restore evidence; suggested initial goals RPO <=24h, RTO <=4h are targets, not guarantees. Back up PostgreSQL schema/data, auth metadata as supported by provider, storage object contents separately, and environment configuration/secrets in approved secret vault. Supabase DB backups do not by themselves guarantee restoration of storage object bytes. Use encrypted offsite retention and restricted access; never put dumps in repository. Maintain versioned migration history and deployment commit hashes. Schedule encrypted backup and restore drills in isolated staging; verify table counts, order/payment/inventory invariants, RLS, role provisioning and signed storage access. Test admin recovery procedures with authorized operator. Record backup timestamps and recovery outcomes.

Incident: disable checkout and payment integrations, pause scheduler, preserve logs and database snapshots, reconcile external gateway evidence before modifying financial records, restore into isolated target, validate data and migrations, rotate exposed secrets, re-enable traffic only after operator approval. Rollback frontend to previous tested commit only if API/schema compatible; additive DB migrations usually require forward fixes. Never drop a migration, run db reset on production, or reset financial records to hide discrepancies. Independent audit, load test, actual backup/restore and live operational monitoring remain mandatory release gates.
