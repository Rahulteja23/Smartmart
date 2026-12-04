# SmartMart — v0.7.0
Phase 7 source implementation, including Phases 1–6 and advanced shopping, forecasting, loyalty and notifications. Real-money online payments are disabled. All database, Edge Function and browser runtime acceptance gates remain open. See the phase-specific documentation and limitations.

## Windows local setup
Install Node.js 22.12+ and npm 10+, Docker Desktop (running, WSL 2 backend recommended), and an editor. Extract the archive and enter `smartmart`.

```powershell
node --version
npm --version
npm install
npm run db:start
npm run db:status
Copy-Item .env.example .env.local
```

Copy the local API URL and **public anon key** from the status output into `.env.local`; do not paste the service-role key into any VITE variable. Start the UI with `npm run dev`; use the printed URL, normally http://localhost:5173. The local auth redirect allowlist uses that exact origin. If you change it, update the Auth configuration too. On a new local instance `db:start` applies migrations. If you intentionally need a clean **disposable local** database, `npm run db:reset` destroys local data and reapplies migrations and seed. Never run reset on production.

Studio normally opens at http://127.0.0.1:54323. Local email inbox normally opens at http://127.0.0.1:54324 (check actual CLI status). The sample catalog is seeded only for development; the storefront reads the development seed from the database; it does not invent products. On an existing local database apply the additional migration with `npx supabase migration up --local`.

## Test three portals
Register a customer at `/register`, confirm the email using the local inbox, then log in at `/login`. Create two distinct confirmed Auth accounts via Studio or signup, then use the trusted SQL scripts described in `docs/AUTHORIZATION.md` to provision a test employee and initial superadmin. Employee login: `/employee/login`; admin login: `/admin/login`. The dashboard shows the server-returned role and permissions. A customer attempting staff routes must be denied. Sign out between accounts. Password recovery: `/forgot-password` then follow the local email link to `/reset-password`. These are implementation instructions, not verified runtime results.

## Verification commands
```powershell
npm run test:static
npm run typecheck
npm test
npm run build
npm run test:db
```

The optional HTTP integration test requires the local service key in a terminal environment variable (never in browser code). Set the placeholders from local CLI output, run only against the disposable local instance, then clear them:

```powershell
$env:SMARTMART_TEST_URL='http://127.0.0.1:54321'
$env:SMARTMART_TEST_ANON_KEY='<local anon key>'
$env:SMARTMART_TEST_SERVICE_ROLE_KEY='<local service-role key>'
npm run test:auth-api
Remove-Item Env:SMARTMART_TEST_ANON_KEY, Env:SMARTMART_TEST_SERVICE_ROLE_KEY
```

After a successful install retain `package-lock.json`; none was fabricated here. Before using the Phase 5 operational portal, confirm dependencies, typecheck/build, all six migrations, database integration tests, manual Auth, storefront, checkout and fulfillment flows. See `docs/STOREFRONT.md` for the Phase 3 verification checklist. Do not deploy with real customer data yet.

## Documentation
- `PROJECT_STATUS.md`: implementation and verification status, including unresolved Phase 1 checks.
- `docs/STOREFRONT.md`: Phase 3 features, migration, assumptions and verification.
- `docs/AUTHORIZATION.md`: Phase 2 design, permission matrix, bootstrap and security limitations.
- `docs/ARCHITECTURE.md`: overall architecture and Phase 2 update.
- `docs/MASTER_SPECIFICATION.txt`: original requirements.
- `.env.example`: browser-safe variables only.
- `supabase/functions/.env.example`: server-only configuration; payment methods disabled by default.
- `docs/CHECKOUT_PAYMENTS.md`: Phase 4 architecture, setup, verification and recovery.


## Phase 4 local checkout setup
Use a disposable development database. In one terminal after starting Supabase:

```powershell
npx supabase migration up --local
Copy-Item supabase/functions/.env.example supabase/functions/.env
```

In the server-only `.env` set `SMARTMART_ENV=development`, `ENABLE_MOCK_PAYMENTS=true`, `ENABLE_COD=true` (optional). Leave `ENABLE_RAZORPAY_TEST=false` until test credentials and a test webhook are configured. Start a second terminal with `npm run functions:serve`; keep it running. Start Vite in another terminal with `npm run dev`.

On a fresh local reset the fictional demo catalog, coupon `DEMO10`, PIN `999999`, and slots are seeded. Migration up on a previously seeded database does not rerun seed; see checkout documentation for inserting only missing development fixtures. Create a confirmed customer, add demo rice to cart, save a fictional address with the demo PIN, select a future delivery slot, review server totals, choose simulated payment, initialize, and simulate success or decline. No real payment is made. COD remains due until an authorized employee records actual collection and delivery in Phase 5. Use `npm run test:payments` for isolated provider tests, and `npm run test:checkout-api` for the opt-in live race test (requires `SMARTMART_DISPOSABLE_TEST_DB=yes`, local keys, fixtures and mock-enabled Edge Functions; creates persistent orders, reset only a disposable DB afterwards).

## Phase 5 employee portal
See `docs/EMPLOYEE_PORTAL.md` for exact API payloads, FEFO and legacy stock migration policy, staff provisioning, COD controls, and acceptance test checklist. Apply the sixth migration with `npx supabase migration up --local`. The fictional demo opening batch is seeded only on fresh local databases; existing stock requires actual opening batch reconciliation, not another inventory receipt. The same local Edge Functions serve command endpoints. Run `npm run test:employee` for isolated input/navigation tests and `npm run test:db` for database assertions. Do not use real records or payments until all pending runtime checks and operational review are complete.

## Phase 6 — Superadmin portal
Apply migration 7 (`npx supabase migration up --local`). Follow `docs/SUPERADMIN_PORTAL.md` for local admin bootstrap, staff provisioning, catalog and supplier management, delivery settings, test refund and reconciliation instructions. Visit `/admin/login` and `/admin/dashboard`. Run `npm run test:admin` for CSV and isolated refund provider fixtures. The full verification gate from earlier phases remains open; do not use live credentials or real business data.

## Phase 7 — Advanced capabilities
Apply migration 8 using `npx supabase migration up --local`, then restart Edge Functions. See `docs/ADVANCED_CAPABILITIES.md`. Customer: `/assistant`, `/account/lists`, `/account/referrals`, `/account/loyalty`; admin: `/admin/forecast`, `/admin/expiry-analytics`, `/admin/notifications`; employees: `/employee/notifications`. External AI and PWA are opt-in. In-app stock/expiry alert job requires an external trusted scheduler and secret; no scheduler or external message provider is configured. Run `npm run test:advanced` and the previous verification commands. All eight migrations and full runtime checks remain pending; do not use live customer data or payment credentials.

## Phase 8 release candidate
**Not production-ready.** Apply migrations 9 and 10 before serving updated functions. See [QA report](docs/QA_REPORT.md), [requirements matrix](docs/REQUIREMENTS_TRACEABILITY.md), [deployment/runbook](docs/DEPLOYMENT.md), and [final implementation report](FINAL_IMPLEMENTATION_REPORT.md).

## v0.8.1-rc completion & verification status
- Added additive migration `supabase/migrations/202612010010_completion.sql`, 5 new Edge Functions (29 total), ESLint (`npm run lint`), isolated Deno config (`deno check --config supabase/functions/deno.json`), vendor chunk splitting (`vite.config.ts`), `TEST_RESULTS.md`, and `FINAL_IMPLEMENTATION_REPORT.md`.
- Verified cleanly on Windows (excluding local DB): `npm run lint` (0 errors), `npm run typecheck`, `npm run test:isolated` (92/92), `npm test` (22/22), `npm run build` (0 warnings, `179.42 kB` main bundle), `deno check --config supabase/functions/deno.json` (29/29), and `npm run test:e2e` (2/2 public desktop & mobile).
- `npm audit --audit-level=high` reports 6 open advisories requiring tested major upgrades (`react-router-dom@7`, `zod@4`, `vitest@5`).
- Local Supabase startup (`npm run db:start`), `0001`–`0010` DB execution, `.env.local` setup, `npm run test:db` (279 pgTAP assertions), and live HTTP/E2E suites require installing & running Docker Desktop on Windows (`BUG_TRACKER.md` `BLK-001`). Never enable real payments or introduce real data until all release gates pass.
