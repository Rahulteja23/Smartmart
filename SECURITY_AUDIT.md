# SmartMart Security Audit — Stage 12

## Scope & Methodology
Code-level, database schema/RLS, Edge Function, storage, frontend bundle, and dependency advisory audit of SmartMart (`202612010001_schema.sql` through `202612010010_completion.sql`, `supabase/functions/`, `src/`, `vercel.json`, `public/sw.js`, `npm audit`).
Live local PostgreSQL/Auth/HTTP penetration tests remain `BLOCKED` pending Docker Desktop installation.

## Findings Classification

### High (Open — Dependency Advisories)
- **SEC-001 (`npm audit --audit-level=high`, 6 advisories: 2 moderate, 2 high, 2 critical)**
  - `react-router` / `react-router-dom` (`6.0.0 - 7.18.2`): open redirect (`GHSA-wrjc-x8rr-h8h6`, `GHSA-7m2v-44vx-v55w`), SSR hydration constructor injection (`GHSA-337j-9hxr-rhxg`), ReDoS (`GHSA-x8j4-g9rr-8j87`).
    - *Mitigation / Context*: SmartMart runs as a client-side SPA (not React Router SSR), and no user-supplied external redirect strings are passed directly to `redirect()`, reducing practical exposure; upgrading to `react-router-dom@7.x` is a breaking major change requiring full route regression testing.
  - `zod` (`<4.6.6`): memory exhaustion on oversized constrained collections (`GHSA-mrhx-c7xc-m3w5`).
    - *Mitigation*: Edge Functions enforce strict 16 KB (`boundedBody(req, 16000)`) and 256 KB webhook body limits before JSON parsing, and array lengths are explicitly bounded in schemas/SQL. Upgrading to `zod@4` is a breaking major change for `@hookform/resolvers`.
  - `vitest` / `@vitest/mocker` / `tinypool`: dev-only test runner advisories (`GHSA-5gmw-xhrv-c9v3`, `GHSA-85c8-ppgw-ccpr`, `GHSA-82fw-gwwq-j7x9`, `GHSA-qxg6-89mg-rqv8`). Not bundled into `dist/`.
  - *Action*: Schedule tested major-version upgrade PRs (`react-router-dom@7`, `zod@4`, `vitest@5`) before public production launch.

### Medium (Open — Environment / Operational Hardening)
- **SEC-002 — Staff MFA & IP/Public Auth Rate Limiting**
  - Supabase Auth rate limits, CAPTCHA, and mandatory MFA for `superadmin` and `employee` accounts must be configured in hosted Supabase Auth dashboard before staging/production exposure.
- **SEC-003 — Content Security Policy Enforcement**
  - Added `Content-Security-Policy-Report-Only` in `vercel.json` covering `'self'`, Supabase HTTPS/WSS, and Razorpay test/checkout origins. Switch to enforced `Content-Security-Policy` after observing report-only telemetry in staging.
- **SEC-004 — Edge Scheduler Secrets (`RECONCILE_JOB_SECRET`, `ADVANCED_JOB_SECRET`)**
  - Both endpoints reject secrets `< 32` characters (`HttpError 401/403`). Generate 32+ char CSPRNG secrets in hosted Edge Secrets; never store in `VITE_` variables or source control.

### Low / Informational (Verified Controls in Code)
- **RLS & Default-Deny**: All 43 original tables plus `return_inspections`, `tax_categories`, and `notification_deliveries` enable RLS and revoke broad `public`/`anon`/`authenticated` grants. Private operational/ledger tables live in `private` schema (not exposed via PostgREST).
- **SECURITY DEFINER Hardening**: All privileged functions across migrations 0002–0010 specify `set search_path=''`, verify caller identity/permissions inside the transaction, and restrict execution to `service_role` where appropriate.
- **Role Escalation Prevention**: `handle_new_user()` hardcodes `'customer'` role ignoring `user_metadata`; `employee_provision` and `bootstrap-superadmin.sql` prevent promoting active customer accounts or escalating privileges via API.
- **Payment & Webhook Integrity**: Raw bytes verified via HMAC-SHA256 (`validHmac`) before `JSON.parse`; Razorpay live keys (`rzp_live_`) explicitly rejected in `payment-provider.ts` and `refund-provider.ts`; frontend callbacks only trigger server reconciliation (`payment-reconcile`), never confirm payments.
- **CSV Formula Injection**: `csvCell` prefixes leading `=`, `+`, `-`, `@`, tab, CR, LF, and control-character prefixes (`src/features/admin/csv.ts`).
- **Storage Upload Security**: `product-images`, `invoices`, and `delivery-proofs` remain private with zero client upload RLS policies; admin uploads use short-lived signed upload URLs issued only after `catalog.manage` verification and MIME (`jpeg/png/webp`) + 5 MiB bounds (`admin-image-upload`).
- **PWA Security**: `public/sw.js` is network-only (`cache: 'no-store'`), never caches API/auth/private pages, and is disabled by default (`VITE_ENABLE_PWA=false`).
