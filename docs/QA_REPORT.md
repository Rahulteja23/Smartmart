# Final QA report — SmartMart 0.8.0

## Decision
**Release candidate source only; production release blocked.** Phase 8 adds critical aftercare and input hardening, tests, CI and deployment documentation, not a verified production deployment. Prior phase checklists remain historical; this report supersedes claims of readiness. No real money, AI request, deployment, notification or live business records used.

## Execution environment and evidence
Node v22.16.0, npm 10.9.2, standalone TypeScript available. `npm install` attempted with retries disabled and timed out after 15 seconds; `npm ping` separately returned DNS `EAI_AGAIN` for registry.npmjs.org. No dependency tree/lockfile available. Docker, PostgreSQL server/client, Supabase CLI and Deno absent. Python Playwright CLI is not the Node Playwright runner. Command output saved under `docs/qa-evidence/` (no credentials supplied).

| Gate | Result |
|---|---|
| Static source checks | PASS 46/46 |
| Payment provider fixture tests | PASS 10/10 |
| Employee isolated tests | PASS 8/8 |
| Admin isolated tests | PASS 9/9 |
| Advanced isolated tests | PASS 8/8 |
| Phase 8 bounded-body tests | PASS 5/5 |
| Total isolated/static | PASS 86/86 |
| TS standalone syntax transpilation | PASS 94 files; not full type check |
| Dependency install | BLOCKED (timeout; DNS failure separately confirmed) |
| Full TypeScript typecheck and build | FAILED to complete (missing vite/client and node typings) |
| Vitest | BLOCKED (command missing) |
| Dependency audit | BLOCKED (no lockfile) |
| Supabase startup / migrations | BLOCKED (CLI/runtime absent, npx attempt timed out) |
| DB tests | BLOCKED (CLI missing); 258 assertions authored, 0 executed |
| Deno check and Edge serve | BLOCKED (commands unavailable) |
| Auth API and checkout race | BLOCKED (local credentials and disposable flag absent; no HTTP test executed) |
| Frontend startup / Playwright | BLOCKED (Vite missing, Python CLI does not support Node test command) |
| CI and hosting | NOT RUN; configuration authored |
| Live Razorpay / AI / scheduler | NOT RUN; no credentials or external transactions |

## Phase 8 changes
- Migration 9 leaves eight previous migrations byte-identical: 120 requests per user/minute for authenticated Edge functions (fixed-window quota, not comprehensive abuse protection); service-only RPCs; exact-once unpaid cancellation holds release; return intake, seven-day policy and one request per item; verified delivered-purchase reviews and moderation; return triage, audit and notification.
- Bounded streaming JSON (16,000 bytes) and webhook (256,000 bytes) input before buffering, preserving exact raw bytes for HMAC. Reject malformed signed events. Require >=32-character reconciliation scheduler secret.
- New customer order help controls and admin returns/review screens; review publication requires matching reviewed row version. Admin approval is for inspection only; no restocking or refund issued. Customer can edit existing review and it becomes unpublished again.
- 22 new pgTAP assertions authored; 5 new static and 5 new isolated unit tests. Playwright public desktop/mobile and live three-role tests authored, no browser run. CI workflow, Vercel staging config, operational and recovery runbook, grouped master requirement matrix.

## Remaining requirements and constraints
See `REQUIREMENTS_TRACEABILITY.md` for detailed gaps. Most critical: install dependencies and verify all migrations/RLS/transactions before real data; paid cancellation, full return inspection/restock, COD refund and loyalty reversal, invoices/GST, live payments and Cashfree, uncertain payment recovery and automatic refund reconciliation, real external communications, stock counts, bulk import, full financial metrics, full localization, image upload, stronger staff MFA/abuse limits/retention/CSP/security review. Legacy unbatched inventory must be reconciled. CI workflow and hosting configuration unverified. No full ESLint setup or performance/load/penetration test. No real-time integration or offline checkout verified. No production credentials, no deployment or actual backups/restore. User must approve store policies before use: 7-day request intake, one return per ordered item, editable reviews moderated before publication, 120 authenticated Edge requests per minute; Vercel chosen as staging hosting option. These are not legal or compliance guarantees.

## Packaging
Preserved 151 prior paths; 10 modified; 38 new; 189 total; eight previous migrations byte-identical. JSON/TOML/YAML parsed. No installed dependencies or credentials included. ZIP integrity checked after creation.
