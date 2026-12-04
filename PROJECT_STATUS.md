# SmartMart project status — v0.7.0

## Phase 1 — source implementation retained; runtime verification pending
- [x] Original Phase 1 ZIP inspected and extracted; original structure, storefront, layouts and master spec preserved, with auth-related files extended.
- [x] Node.js v22.16.0 and npm 10.9.2 confirmed.
- [x] React, TypeScript, Vite, Tailwind and shadcn-style UI source; architecture, configuration and static tests retained.
- [ ] Install dependencies and generate lockfile: npm registry DNS failure (`EAI_AGAIN`) persists.
- [ ] Full dependency-aware TypeScript check, Vitest, Vite build and browser smoke test.
- [ ] Start local Supabase and verify local CLI configuration/connectivity (Docker, PostgreSQL and Supabase CLI unavailable here).

## Phase 2 — source implemented; acceptance gate NOT passed
- [x] Three versioned SQL migrations: 43 public tables, constraints, FK/search/report indexes, timestamp triggers, role/permission seed, auth trigger/backfill, RLS and explicit API grants, private storage buckets and object-read policies.
- [x] Eight roles, five operational employee subroles, 36 permission keys, inactive/suspended-account restrictions, deny-by-default authorization and ownership policies.
- [x] Supabase Auth registration, login, logout, recovery/update screens, session provider, database access summary and fail-closed portal guard source.
- [x] Trusted initial-admin and employee provisioning scripts; audit events; local-only fictional catalog seed.
- [x] Static tests, Vitest route/role tests, pgTAP security/constraint suite, and optional live Auth/REST integration test authored.
- [ ] Apply migrations to a fresh Supabase instance and verify seed and storage policies execute correctly.
- [ ] Execute pgTAP, HTTP integration tests and manual confirmation/recovery with local email inbox.
- [ ] Verify all staff roles and portal screens in browser; review direct REST grants and storage with real JWTs.
- [ ] Full runtime and security review before marking Phase 2 complete.

## Tests executed in this environment
- `npm run test:static` (equivalent node command): 10 passed, 0 failed. These are source assertions, not database tests.
- Standalone TypeScript 5.8.3 transpilation/syntax: 21 files, zero syntax diagnostics. Not full type checking.
- JSON/TOML parsing and Node syntax checks for `.mjs` tests passed.
- `npm ping --fetch-retries=0 --fetch-timeout=3000`: failed with EAI_AGAIN; dependency installation blocked. No lockfile fabricated.
- PostgreSQL/Supabase/Docker not installed in this runtime. SQL has been authored and inspected, but not executed or validated by a PostgreSQL parser. pgTAP assertions and live Auth/API tests are unexecuted. No payment, deployment, or email delivery is verified.

## Design decisions and limitations
- Single store, one role per identity; staff use dedicated identities. The five subroles map to the employee portal; unassigned employee has no operational permission. All manager roles have a limited employee-management flag, but no privilege-assignment flag. No client can mutate role records.
- Operational tables are browser read-only with scoped policies. Permission flags for future business actions do not imply implemented commands. Costs are hidden from all browser roles; future scoped reports/server endpoints will expose permitted cost data.
- No atomic checkout, payment verification, inventory reservation, order state machine, refunds, receipt reconciliation or immutable snapshot/event enforcement yet. Database checks are only the foundation. Weighted/fractional purchases and taxes need later business rules. No real store or customer data.
- Product images and financial documents have private bucket policies; uploads, signed-URL flows and object access still require runtime testing. Public reviews and stock availability projections are deferred to Phase 3.
- Auth flows require local Supabase keys and email confirmation; UI checks cannot substitute for RLS. Production MFA, rate limiting, password/email configuration, role-change APIs and backup/recovery remain pending.

## Phase roadmap (earlier phase notes retained below)
- [x] Phase 3 source implemented; runtime acceptance pending (see section below).
- [x] Phase 4 source implemented; runtime acceptance pending (see section below).
- [x] Phase 5 source implemented; runtime acceptance pending.
- [x] Phase 6 source implemented; runtime acceptance pending.
- [x] Phase 7 source implemented with documented scope limits; runtime acceptance pending.
- [ ] Phase 8: QA, security review, production build, deployment, backup and recovery.

## Environment variables
Browser: `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` (public key only). Optional local test terminal: `SMARTMART_TEST_URL`, `SMARTMART_TEST_ANON_KEY`, `SMARTMART_TEST_SERVICE_ROLE_KEY` (never VITE). Future server-only variables: `PAYMENT_PROVIDER`, `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET`, `CASHFREE_APP_ID`, `CASHFREE_SECRET_KEY`, `EMAIL_PROVIDER_API_KEY`, `MESSAGING_PROVIDER_API_KEY`, `AI_PROVIDER_API_KEY`. Future integrations are inactive. No credentials included.


## Phase 3 — storefront source implemented; acceptance gate NOT passed
- [x] Responsive customer homepage, category navigation, search/filter/sort/pagination, deals, product detail/variant selection, signed product images, public published reviews and delivery coverage lookup.
- [x] Database-backed cart (authenticated only), quantity controls, stock-aware mutation, unavailable-item handling, estimated INR subtotal; wishlist add/remove and persistence.
- [x] Account overview, profile editing, address CRUD/default switch, order history/detail/timeline, private invoice links, own reviews/support/loyalty records and notification read state.
- [x] Five narrow RPCs in migration 202612010004_storefront.sql; original three migration files unchanged. Direct cart writes revoked, Phase 2 tests adapted to guarded mutation. Account query keys scoped by user ID.
- [x] No fabricated live products or prices. Existing development-only seed retained. No checkout/payment operations, stock reservations or orders created by cart actions.
- [x] Static checks, INR utility assertions and additional pgTAP/UI test source.
- [ ] Full TypeScript type checking and Vite build; npm dependency installation remains blocked (registry DNS EAI_AGAIN).
- [ ] Local Supabase startup, migration execution, Auth/recovery, 75 pgTAP assertions (47 retained/adapted + 28 new), HTTP API tests and signed storage access.
- [ ] Browser/mobile visual inspection and end-to-end multi-session cart/wishlist/profile/address/order checks.
- [ ] Vitest suite execution, performance/security review, production rate limits and abuse protections.

### Phase 3 decisions and scope
Guest users can browse but must sign in to save cart or wishlist. One named wishlist surfaced. Exact available stock is customer-visible through narrow projection; no raw inventory records or cost fields. Substring search and server pagination; no autocomplete or relevance ranking. Price offers represent MRP reductions, not coupon eligibility. Product images and serviceability only when configured in DB. Product review submission, support ticket creation, loyalty earn/redeem, translations, checkout, returns and refunds remain pending. Existing account records are viewable where present. Phase 4 must synchronize checkout with cart locking and validate all prices, stock, slots, fees and coupons. No real credentials. See docs/STOREFRONT.md.

### Phase 3 executed checks
- Static source tests: 15/15 passed.
- TypeScript 5.8.3 standalone transpilation: 31 files, zero syntax diagnostics (not full type checking).
- 11 standalone arithmetic and pagination assertions passed. Vitest equivalents and browser component tests authored, not executed.
- All 60 Phase 2 paths retained; 13 original paths updated, 14 new files added; 3 original SQL migrations unchanged.
- npm ping failed with EAI_AGAIN. PostgreSQL, Supabase CLI and Docker absent. No dependency lockfile fabricated; all runtime gates remain open.


## Phase 4 — Checkout and Payment System: source implemented, acceptance gate OPEN
- [x] Additive migration `202612010005_checkout.sql`; private checkout control, authoritative catalog totals, coupon limits, address and PIN validation, delivery capacity, transaction-safe reservation, deterministic line discount allocation and snapshots, idempotent order creation, database order events and notification records.
- [x] React checkout, saved addresses and delivery slots, quote review, configured payment selection, recovery key, order confirmation/resume, server status refresh. Previous customer and staff paths preserved; all four preceding SQL migrations unchanged.
- [x] COD confirmation with `cod_due`, mock provider explicitly isolated to development, Razorpay test-only order creation, original-body HMAC, cross-check against test API, provider event deduplication and captured-state checks. No real-money processing. Cashfree/refunds not implemented.
- [x] Payment creation claim prevents automatic duplicate gateway POST. Unstarted/mock expiry, exact-once mock decline release, customer reconciliation, bounded job endpoint and manual review flags. Razorpay uncertain/linked reservations remain held; no blind timeout release. External scheduling and operator repair remain unconfigured.
- [x] 20 static checks passed, 10 isolated Node payment-provider tests passed using fixture HTTP responses, 41 TypeScript files syntax-transpiled with zero diagnostics. First provider run failed on Node strip-only parameter property; refactored constructor and reran successfully. No real provider call performed.
- [x] Authored 40 additional pgTAP assertions (115 total across phases); live concurrent checkout/mock flow test authored. Neither executed.
- [ ] Unresolved Phase 1 checks: npm dependency installation, full typecheck, Vite build, browser/runtime. Registry ping fails EAI_AGAIN. Node v22.16.0, npm 10.9.2 available.
- [ ] Unresolved Phase 2 checks: Docker, PostgreSQL, local Supabase CLI/runtime unavailable; all SQL migrations (now five) unexecuted, Auth/recovery, RLS and live HTTP tests pending. SQL syntax not validated by PostgreSQL.
- [ ] Unresolved Phase 3 checks: real catalog, cart/wishlist across sessions, signed storage, profile, addresses, order tracking, browser/mobile, Vitest suite pending.
- [ ] Phase 4 runtime gate: Deno not installed, no full Edge Function typecheck or invocation, no local database, concurrent race or pgTAP run, no actual Razorpay test keys, webhook or gateway transaction. Test setup and scheduler configuration required. Verify recovery, slot limits, stock and coupon concurrency, payment replay and failure cases before progressing to production.
- [ ] Remaining security/production gaps: rate limiting, session abuse controls, exact tax/GST calculation, invoice generation, email/WhatsApp notification transport, operator recovery UI, confirmed-order cancellation/refund, fulfillment transitions and stock deduction, Cashfree, deployment, backup and independent security review.

### Phase 4 implementation decisions
All online payment options disabled by default; explicitly enable mock for development, COD if desired, and Razorpay only with test keys and webhook. `tax_minor` is additional tax (catalog treated as tax-inclusive); no GST calculation. Integer quantity only; max 100 variants, INR 1,000,000 order, INR 1 online minimum and three pending orders per account. Pending checkout holds expire after 15 minutes or slot start only if no external payment could have occurred (or mock). Uncertain remote creation is not automatically retried; manual test-dashboard receipt recovery required. Paid/COD reservations are held for Phase 5 fulfillment. Failed carts not restored automatically. Demo service PIN 999999 and coupon DEMO10 are fictional local seed fixtures, not the store's actual data. No real credentials or real money. See docs/CHECKOUT_PAYMENTS.md.

### Phase 4 server environment
`SMARTMART_ENV`, `ENABLE_MOCK_PAYMENTS`, `ENABLE_COD`, `ENABLE_RAZORPAY_TEST`, `APP_ORIGINS`, `RECONCILE_JOB_SECRET`, `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET`; injected `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`. No server secrets in browser variables. `PAYMENT_PROVIDER` legacy ignored. `SMARTMART_DISPOSABLE_TEST_DB=yes` opt-in local API test, local test keys only. No scheduler configured. See README and checkout docs for run steps.

### Preservation and packaging
All 74 previous file paths retained; 10 updated, 16 added (90 files total). All four previous migrations byte-identical. JSON/TOML parse and ZIP integrity checked.


## Phase 5 — Employee Portal: source implementation, acceptance gate OPEN
- [x] Sixth additive SQL migration, five new public read-only RLS tables, private command ledger and narrow read RPCs; all five prior migrations byte-identical.
- [x] Role-aware modular employee pages, real authorized bounded work queues, order/pick/pack views, exact SKU/barcode lookup, inventory adjustments, opening batch reconciliation, FEFO expiry views, supplier receipt/discrepancy, delivery assignment/update, customer support creation/update/history, shift handover and audit summary, customer contact directory and employee identity.
- [x] Verified actor, permission allowlist, transactional idempotency, order/control/inventory locks, exact FEFO plan comparison, consume held stock once, preserve other reservations, mandatory reason, partial PO receipt and over-receipt rejection, assigned-delivery scope and exact COD amount. No staff action can confirm online payment. Cash ledger is staff-attested, not independently bank-verified. No real cash or payment processed here.
- [x] Six named operational Edge Functions, aggregate allowlisted support/shift endpoint and customer ticket endpoint; explicit input schema checks. Retry digests/keys in sessionStorage; no plaintext payload there. All secrets remain server-only. No new environment variables.
- [x] 27 static checks, 8 staff input/navigation unit tests, 10 existing payment provider fixture tests passed. 60 TypeScript files syntax-transpiled with zero diagnostics using standalone TypeScript 5.8.3. Not dependency-aware type checking. 62 new pgTAP assertions authored (177 combined), unexecuted.
- [ ] Phase 1 unresolved: registry DNS EAI_AGAIN, npm install/lockfile, full TypeScript, Vitest, Vite build, browser and local Supabase startup.
- [ ] Phase 2 unresolved: all six SQL migrations, pgTAP and real RLS/permissions, Auth email confirmation/recovery, HTTP identity and storage checks. PostgreSQL/Docker/Supabase CLI absent; SQL not parsed/executed by PostgreSQL here.
- [ ] Phase 3 unresolved: real catalog, cart/wishlist/account across sessions, image storage, mobile/desktop responsive browser test. Customer catalog/quote still counts physical availability; reservation trigger rejects insufficient unexpired tracked stock at creation. Must make catalog/quote expiry-aware and block legacy unbatched checkout before production.
- [ ] Phase 4 unresolved: Deno absent, live Edge runtime checks, mock checkout integration, concurrent checkout race test, Razorpay test key/config/webhook/transaction and external reconciliation schedule. No live keys or successful real payments.
- [ ] Phase 5 unresolved: migration/RLS execution, order state/FEFO/COD/receipt/support/shift end-to-end checks with distinct roles, concurrent pack/adjust/receive tests, real barcode devices, browser/mobile inspection, secure cash reconciliation and independent authorization review. No verified operational transactions or real store data.
- [ ] Later features: admin PO/supplier/product and role management, substitutions, partial fulfillment, confirmed order cancellation, returns/refunds and restock after inspection, failed/expired packed order operator recovery, proof-of-delivery upload/OTP, GST invoices, cash-drawer settlement, advanced reporting, alerts/notification transport, consent/retention, MFA/rate limits, backup, deployment and security review. Role-scoped queue lists capped; non-order pagination and realtime remain pending. Support order linkage API present, not surfaced in current form.

### Phase 5 decisions
Single store and original permissions preserved. Packing deducts on-hand and reserved together and marks Phase 4 hold consumed; no physical deduction at picking. FEFO sorted expiry null-last, purchase date, UUID; date evaluated in Asia/Kolkata, expiry today eligible pending store policy review. Opening stock requires verified physical count and original purchase date, including registration of expired legacy lots; no fictitious expiry data. Legacy unbatched checkout compatibility retained, but packing fails safely until reconciled; tracked reservations constrained to unexpired stock. Failed delivery retains consumed inventory and COD due; manager reassignment required; no automatic refund or restock. COD records exact actual cash only with authorized delivery confirmation. Fresh batches need expiry; new receipts use unique internal batch numbers. Retry same request key; cross-device/new-key duplicates require operator review. See docs/EMPLOYEE_PORTAL.md for setup and limitations. Previous status sections are historical snapshots; this section supersedes stale feature-pending descriptions.

### Phase 5 preservation and packaging
All 90 Phase 4 paths retained; 9 updated and 26 added (116 total). Five preceding SQL migrations unchanged byte-for-byte. JSON/TOML configuration parsed. ZIP integrity checked during packaging.

## Phase 6 — Superadmin portal: source implementation, acceptance gate OPEN
- [x] Seventh additive migration; first six migrations unchanged. Private admin idempotency ledger, fixed server-side read projections and commands, active superadmin checks, audit, explicit Edge input allowlist. Three new Edge endpoints and shared refund adapter. No new public table or client mutation grants.
- [x] Responsive grouped admin navigation, dashboard and date-range charts; real recorded order counts, gross COD attestations separate from gross test captures/refunds, current stock and payment-review indicators. No fabricated revenue/profit or business data. Admin catalog/category/brand/variant/pricing, trusted uploaded image linkage, reorder thresholds and batch/stock workflows, suppliers and purchase orders, existing staff fulfillment and delivery, customers, employees, role/permission viewer, coupon promotions, delivery service/slots, descriptive store settings, reports and safe CSV, audit summary, loyalty/invoice records. Bounded tables and current-page search/sort/export; edit prefill. Some exact spec route variants and advanced functions pending.
- [x] Dedicated confirmed unused Auth account provisioning and role assignment with no admin escalation; account/role status and outstanding assignment guards. Fixed permission matrix not editable; admin creation remains trusted bootstrap. No passwords in repository.
- [x] Razorpay test reconciliation and mock/test refunds for eligible delivered orders with consumed inventory. Refund budget includes processing requests, stable gateway idempotency key, verified GET evidence, uncertain processing retained, no automatic restock, no live keys or real refund. Late captures preserve refunded status. No automatic external refund webhook, cash refund or manual recovery. Existing tax-inclusive policy persists.
- [x] Tracked stock availability in catalog, cart and quote excludes expired lots and mismatched batches; legacy unbatched compatibility remains. Require verified opening batch reconciliation before production.
- [x] 33 static checks, 9 admin isolated unit tests (CSV, refund evidence, idempotency, input validation), 10 payment-provider fixture tests and 8 employee isolated tests passed. 74 TypeScript source/config/test files syntax-transpiled using TypeScript 5.8.3 with zero diagnostics. 32 new pgTAP assertions authored; 209 combined, unexecuted. Static checks are not live authorization or concurrency proof.
- [ ] Phase 1: registry DNS EAI_AGAIN reproduced, npm dependency install/lockfile, dependency-aware TypeScript, Vitest, build, browser/local Supabase pending. Node v22.16.0, npm 10.9.2 available.
- [ ] Phase 2: all seven migrations unexecuted, live pgTAP/RLS/storage/auth/recovery/HTTP identity pending. Docker, PostgreSQL, Supabase CLI not available. SQL has not been parsed by PostgreSQL.
- [ ] Phase 3: real catalog, persistence, cart/wishlist/account, signed images, mobile/desktop verification pending. Legacy batch reconciliation required.
- [ ] Phase 4: Deno/Edge runtime, live checkout race, mock end-to-end, Razorpay test keys/webhook/transaction, schedule and uncertain gateway recovery pending.
- [ ] Phase 5: actual employee fulfillment/FEFO/COD/receiving/support/shift and concurrent mutations, barcode devices, cash settlement, browser inspection and permissions review pending.
- [ ] Phase 6: empty and upgraded DB migration, live admin authorization and role/assignment races, price and delivery capacity constraints, purchase receiving/cancellation race, parallel refund budgets and retries, test gateway processed evidence, live CSV and mobile checks pending. No actual admin or payment transaction against Supabase performed. No production readiness claim.
- [ ] Remaining scope: dedicated detail routes, category tree editing, direct image upload, bulk import and full exports, stock counts, invitation creation, editable custom permissions, comprehensive profit/settlement/tax reports, promotion campaigns beyond coupons, cancellation/return/inspection/restocking, COD refunds, refund sweeper/webhooks, uncertain payment manual recovery, notifications, AI/loyalty/PWA, GST invoices, rate limits, MFA, retention/privacy, backup/deployment and independent security review. See docs/SUPERADMIN_PORTAL.md.

### Phase 6 decisions and setup
All existing environment keys retained; no new credentials required for mock mode. Actual test refund requires enabled test Razorpay keys and webhook config, and must use same record on retries. Admin identity must already exist as confirmed Auth user and be bootstrapped by trusted operator. Employee provisioning attaches role to a separately confirmed dedicated unused account. Existing coupon terms/slot time/variant identity immutable; use new records for changed terms. Admin reports limited to current page and daily aggregates; permissions matrix read-only. Apply migration 7 without resetting real data; follow README and SUPERADMIN_PORTAL.md. Previous sections are historical snapshots; this section supersedes stale feature-pending descriptions.

### Preservation and packaging
All 116 Phase 5 paths retained; 9 updated and 17 added (133 files total). All six preceding SQL migrations byte-identical. JSON/TOML parsed, ZIP integrity verified. 

## Phase 7 — AI and advanced capabilities: source implementation, acceptance gate OPEN
- [x] Additive migration 202612010008_advanced.sql; saved lists (ownership RLS), private retry, quota, referrals, award and alert ledgers; all seven preceding migrations preserved. Customer-confirmed batch cart addition uses original stock-aware RPC with budget check and atomic rollback; no payment or inventory mutation.
- [x] Catalog-grounded shopping assistant, optional server-only OpenAI Responses structured query extraction, explicit consent, bounded requests, greedy budget filtering, editable variants and quantities. No AI-generated products or prices. No live AI request made.
- [x] Named saved lists, current catalog review, delivered-order reorder review, referral enrollment and transactional COD-only purchase/referral points; test payments excluded. No existing order backfill or monetary redemption.
- [x] 28-day observed delivered COD baseline with minimum history, lead/safety days, reorder estimates, insufficient-history state, expiry analytics and current-page CSV.
- [x] In-app notifications for loyalty and scheduled stock/expiry alerts, staff inboxes, authenticated read state, daily dedupe. Scheduler not configured; external communications not implemented.
- [x] Partial English/Telugu/Hindi navigation and advanced label localization; optional network-only PWA with manifest and icons. No offline actions or private caching.
- [x] Executed 41/41 static, 8/8 advanced, 9/9 admin, 8/8 employee, 10/10 payment tests with fixture responses; 81 TS files parsed without syntax diagnostics. One static failure initially due to new safe PWA env variable; updated allowlist test and reran successfully. 27 new pgTAP assertions authored (236 total), none executed.
- [ ] Phase 1 unresolved: npm registry DNS EAI_AGAIN, dependency installation, full typechecking, Vite production build, browser runtime; no lockfile fabricated.
- [ ] Phase 2–7 unresolved: Docker/PostgreSQL/Supabase CLI/Deno absent; all eight migrations, pgTAP, live Auth and RLS, signed storage, frontend workflows, concurrency tests, full Edge Function checks, Razorpay test capture/refund/webhook, AI provider, scheduler job and localization/PWA browser verification pending. No real payment or notification delivery claimed.
- [ ] Phase 7 remaining: complete translations and profile-language sync; external email/SMS/WhatsApp and consent-aware marketing; referral abuse protections, configurable loyalty policy, reversals and redemption; seasonality/ML/confidence intervals, stockout-adjusted/inbound PO demand, product recommendations beyond query matching; optional push/offline capabilities not supported. Production security, load and retention review needed.
- [ ] Prior remaining requirements: live payment enablement and Cashfree, customer cancellation/returns, COD refunds, GST invoicing, stock counts, bulk catalog imports, image uploads, complete reporting, recovery and reconciliation operations, verification/deployment/backup. See prior phase sections for full gaps. Do not use real customer data or credentials before QA.
- Environment additions: browser `VITE_ENABLE_PWA` (public boolean); server `ENABLE_AI_ASSISTANT`, `AI_MODEL`, existing `AI_PROVIDER_API_KEY`, `ADVANCED_JOB_SECRET`. Disabled/empty by default. See docs/ADVANCED_CAPABILITIES.md.

- Preservation: 133 prior file paths retained, 15 updated, 18 added (151 files total); prior seven migrations byte-identical. JSON/TOML and manifest parse checks passed.

## Phase 8 — QA, security and release preparation (acceptance gate OPEN; NO-GO)
- [x] Inspect Phase 7 archive and original master specification. Add migration 9 without modifying existing migrations. Implement safe unpaid cancellation, return intake/triage, verified purchase review and moderation, authenticated Edge quota and bounded input handling; preserve stock and payment invariants by design (runtime unverified).
- [x] Add CI workflow, staging Vercel config, Playwright smoke/role/mock purchase tests, local fixture script, requirement traceability, QA evidence, deployment/monitoring/backup/recovery runbook.
- [x] 86 isolated/static tests passed; 94 TypeScript syntax-transpiled without errors. 22 new pgTAP assertions authored (258 combined), none executed.
- [ ] Dependency install timed out; registry ping DNS EAI_AGAIN. Typecheck/build blocked by missing typings; Vitest, Vite, Supabase CLI, Docker/PostgreSQL, Deno absent; npm audit lacks lockfile; all nine migrations, DB and RLS tests, HTTP and concurrency tests, Playwright runtime, actual AI and Razorpay test requests, scheduler and deployment remain unverified. CI not run.
- [ ] Critical remaining product/security requirements detailed in docs/REQUIREMENTS_TRACEABILITY.md and docs/QA_REPORT.md. Production release explicitly blocked. No claim of complete application, real payments, production security, or deployment. See docs/DEPLOYMENT.md for concrete verification steps.

- Preserved 151 prior paths; 10 modified; 38 new; 189 total; eight previous migrations byte-identical. JSON/TOML/YAML parsed.

## v0.8.1-rc — Post-Phase-8 Completion, Build Repair & Local Verification (NO-GO Pending Docker/Supabase)
- [x] Installed 290 npm packages + ESLint stack (`eslint.config.js`), generated reproducible `package-lock.json`, installed Deno 2.9.8 and Playwright Chromium 159.0.8154.6.
- [x] Fixed Deno 2 `BufferSource` typing (`supabase/functions/_shared/payment-provider.ts`), added `supabase/functions/deno.json`, eliminated 90 ESLint errors, fixed `src/pages/customer/aftercare.tsx` `TS2352` relation typing, and added `vite.config.ts` `fileParallelism: false` + vendor `manualChunks` + `src/app/app.tsx` `React.lazy` splitting.
- [x] Preserved migrations `0001`–`0009` byte-for-byte and added `supabase/migrations/202612010010_completion.sql` plus 5 Edge Functions (`admin-completion`, `admin-image-upload`, `generate-invoice`, `redeem-loyalty`, `send-order-notification`), `src/services/completion.ts`, `src/pages/admin/completion.tsx`, GST invoice viewer, loyalty redemption UI, expanded EN/TE/HI translations + profile language sync, and 21 pgTAP assertions (`completion.test.sql`).
- [x] Verified after final code edit: `npm run lint` (`0` errors, `12` warnings), `npm run typecheck` (`0`), `npm run test:isolated` (`92/92` passed), `npm test` (`4/4` files, `22/22` passed in `15.00s`), `npm run build` (`9.26s`, `2155` modules, main chunk `179.42 kB`, `0` warnings), `deno check --config supabase/functions/deno.json` (`29/29` Edge Functions), `npm run test:e2e` (`2/2` desktop + mobile passed in `20.5s`, 4 screenshots verified in `docs/qa-evidence/`).
- [ ] `npm audit --audit-level=high` failed (`6` advisories: `2` moderate `@vitest/mocker`, `2` high `react-router`/`zod`, `2` critical `tinypool`), documented in `SECURITY_AUDIT.md`.
- [ ] Host blocker `BLK-001`: Docker Desktop not installed on Windows host (`docker --version` / `winget list Docker.DockerDesktop` missing); local Supabase startup, migration execution (`0001`–`0010`), `.env.local` population, `npm run test:db` (`279` pgTAP assertions across 8 `.sql` files), `supabase db lint --local`, `test:auth-api`, `test:checkout-api`, and `test:e2e:live` remain `BLOCKED` until Docker Desktop is installed and started by the user. See `FINAL_IMPLEMENTATION_REPORT.md` and `TEST_RESULTS.md`.
