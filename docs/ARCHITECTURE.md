# SmartMart architecture — Phase 1

## Scope
A single physical Indian supermarket, one shared PostgreSQL database, three React portal layouts. Phase 1 establishes scaffolding only; no customer records, live catalog, payment processing or operational access are implemented yet.

```mermaid
flowchart TD
  C[Customer storefront] --> R[React / TypeScript / Vite]
  E[Employee portal] --> R
  A[Superadmin portal] --> R
  R --> AU[Supabase Auth]
  R --> DB[PostgreSQL + RLS]
  R --> F[Authenticated Edge Functions]
  F --> DB
  F --> ST[Supabase Storage]
  F --> P[Payment provider adapters]
  F --> N[Notification providers]
```

## Module boundaries
- `src/app`: route composition and shared providers.
- `src/layouts`, `src/pages`: portal-specific presentation; no privileged business logic.
- `src/components/ui`: accessible reusable shadcn-style components and Tailwind tokens.
- `src/features`, `src/services`, `src/hooks`, `src/validations`: reserved for feature orchestration, API calls, queries and Zod schemas.
- `src/lib/supabase.ts`: browser client initialized only with valid configuration. Configuration does not verify connectivity.
- `supabase/migrations`: version-controlled schema, access policies, transactional SQL functions (Phase 2 onward).
- `supabase/functions`: privileged server-side Deno functions (later phases).
- `tests`: static foundation checks and Vitest route tests.

## Trust boundaries
The browser is untrusted. Supabase Auth determines identity; database roles and permission mappings, not user-editable metadata, determine authority. RLS defaults to deny for exposed business tables. Each Edge Function independently authenticates, authorizes and validates inputs. Restrict privileged RPC grants and validate identity/permissions inside transactional operations. The client cannot supply authoritative totals, stock, payment state or roles. Staff paths currently expose only information and unavailable states, not data; this is not an implemented security boundary.

## Data decisions
Phase 2 follows all schema groups from the master specification: identity, catalog, inventory/procurement, customers/carts, orders/fulfillment, payments, promotions/loyalty, support/settings/audit. UUID primary identifiers, integer INR paise, timezone-aware timestamps, explicit constraints and foreign keys. Introduce employee subrole/permission mapping to support the requested matrix; document exact policy predicates before enabling access. Single-store scope only; no multi-tenant platform. Public registration creates customer accounts only. Bootstrap administrator via documented trusted provisioning, never a seed password.

## Planned checkout transaction
Validate authenticated customer and address/serviceability; recalculate pricing, discounts and taxes; lock inventory and slot records in deterministic order; reserve stock and create immutable order snapshots in one transaction with an idempotency key. A provider-specific adapter starts payment after the transaction. Verify raw-body webhook signatures, event IDs, amount, currency and reference; process duplicate events idempotently. Uncertain payments require reconciliation before releasing reservations. Use a mock provider first; live credentials are out of scope until tested. Inventory reservation and movement transitions must be atomic and auditable.

## Design system
Deep green, warm off-white, yellow accent; readable system typography; reusable button/card components; responsive layouts, keyboard focus and semantic navigation. The homepage intentionally explains the project stage rather than implying products are available. No invented sales KPIs, catalog stock or payment status.

## Environment and deployment
Local development: Node/npm + Supabase CLI + Docker. Staging and production use separate Supabase projects and secrets; configure HTTPS, auth redirects, backups, private document storage and operational logging before launch. Build output `dist/` requires SPA fallback for nested routes. Never put service-role or payment secrets into Vite variables. Production tax, privacy and consumer policies require review.

## Defaults chosen
Node 22.12+; npm 10+; React 18, Vite 6, Tailwind 3 for the initial compatibility baseline. Dependency ranges are provisional until an actual install resolves and locks them. Local Supabase PostgreSQL major 15, default local ports, email confirmation enabled. Brand name SmartMart from the specification; no store address, real credentials, tax policy, or serviceability PINs assumed. No database migrations are applied during Phase 1 because the business schema belongs to Phase 2.

## Phase 2 update
See `AUTHORIZATION.md` for the actual schema, role design, API grants, RLS boundaries, storage rules and the remaining business-operation constraints. Portal access now calls `current_access()` with the active Supabase session; frontend guards are presentation only. The Phase 1 notes above describe the historical skeleton, not the current authentication code. No privileged commerce Edge Functions are introduced in this phase.


## Phase 3 update
Customer routes consume the bounded storefront catalog/reviews RPCs and RLS-scoped account tables; cart/wishlist/default-address mutations use narrow authenticated RPCs. The original three migrations are unchanged. No checkout or stock reservations occur. See `STOREFRONT.md` for contracts and limits.


## Phase 4 addition — checkout and payment boundary

Authenticated customer -> checkout Edge Function -> atomic service-only `checkout_create` -> order and stock/slot reservation. `checkout_quote` derives prices from database; coupon and slot locks serialize use. Separate gateway claim, remote call and verified link handle uncertain initialization. Webhook (raw HMAC + test API confirmation) and reconciliation (test API fetch) -> service-only payment event RPC -> one confirmation or manual review. Mock simulation uses a distinct provider and explicit development setting. No live Razorpay keys accepted. COD is confirmed but remains due. `private.checkout_control` is internal; no browser access. No actual runtime verification yet; see `CHECKOUT_PAYMENTS.md` and `PROJECT_STATUS.md`.

## Phase 5 operational extension
Authenticated employee portals read scoped RLS data and call fixed Edge Function commands. Each mutation independently verifies identity, then service-only database RPCs check the current permission, lock records, write order/inventory/COD/support state and audit history transactionally, and record an idempotency outcome. Packing consumes Phase 4 reservations exactly once with an explicitly reviewed FEFO batch plan; delivery checks allocation expiry and COD is staff-attested only. See `EMPLOYEE_PORTAL.md` for the operational state machine, legacy stock policy and open runtime gates.

## Phase 6 addition
Superadmin React workspace uses a fixed set of paginated read projections and typed/allowlisted command operations through authenticated Edge Functions. Migration 7 adds private admin idempotency ledger and service-only RPCs, expiry-aware tracked stock reads, role assignment synchronization and terminal refund protection. Admin uses Phase 5 staff fulfillment commands rather than bypassing the order state machine. Refund request reserves refundable balance in PostgreSQL, external test-provider call occurs outside transaction with stable provider idempotency key, then verified evidence updates the refund/payment/order in a separate transaction. Uncertain results retain processing status. Analytics separates gross COD attestations, test captures and test refunds. See `docs/SUPERADMIN_PORTAL.md`.

## Phase 7 extension
Authenticated grocery requests go to the shopping-assistant Edge Function, which optionally extracts search terms through a server-only AI provider, then reads the existing catalog projection and computes budget-aware candidates. Customer-confirmed lists apply through transactional `advanced_apply_cart`, which reuses the original cart mutation. Delivered COD events trigger deduplicated points transactions. Admin forecast/expiry reads use authorized service-role RPCs; alert generation uses a secret-protected scheduler entry point and per-day dedupe. No new stock/payment write path is introduced. See `docs/ADVANCED_CAPABILITIES.md` for exact limitations and runbook.
