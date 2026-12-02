# Phase 2 — database and authorization

## Scope and decisions
The project remains a single-store system, so no store identifier is needed to distinguish multiple tenants. A multi-store migration would need store IDs, per-store role assignments, and revised RLS. One effective role per identity is enforced by the primary key on `user_roles`; use separate customer and staff identities. The five operational subroles are first-class roles under the employee portal. `employee` is an unassigned role with no operational permission. Employee accounts also need an active `employee_profiles` record. The role lookup ignores editable Auth metadata. Role and activation changes take effect in database authorization without waiting for a new JWT. The UI refreshes on session changes, window focus, or manual retry; it is not a security boundary.

## Permission matrix
| Capability | Store manager | Inventory | Order | Delivery | Cashier/support | Superadmin |
|---|---|---|---|---|---|---|
| Internal catalog | Manage | Limited edit | — | — | — | Manage |
| Inventory | Read/adjust/receive | Read/adjust/receive | — | — | — | All |
| Orders | All/pick/pack | — | Confirmed queue/pick/pack | Assigned only | — | All |
| Deliveries | Read/assign/update | — | Limited updates | Assigned only | — | All |
| Refunds | Manage | — | — | — | Limited requests | All |
| Reports | Sales | Limited inventory | — | — | Limited cashier | All |
| Support | All | — | — | — | Assigned | All |
| Employees | Limited management | — | — | — | — | All |
| Roles/security settings/audit | — | — | — | — | — | All |

The explicit permission records are in migration 002. Action flags are deliberately not direct DML grants. For example, inventory staff can read quantities but cannot update stock through REST even with `inventory.adjust`. Phase 4–6 validated server functions must check the caller, permission, assignment, current state, and business rules, then apply atomic transactions. Limited actions are permission definitions only until these functions exist; they are not working business workflows. Costs are excluded from browser column grants, including for superadmin; a future permission-checked report/server function will return costs. Customers may read and modify only own address, active cart, wishlist, safe profile fields, and notification read marker. Only trusted operations can write orders, money, loyalty, stock, audit, role assignments, or support/return requests. Customers see order payment status rather than raw payment rows. Public reviews will require a safe projection excluding customer identifiers. Customer stock availability will require a safe projection in Phase 3. Customer delivery tracking uses order events rather than internal proof/notes. Order event notes must remain customer-safe; internal notes belong in a separate restricted record.

## Migrations
1. `202612010001_schema.sql`: 43 public tables, foreign keys, constraints, unique identifiers, indexes, timestamp triggers, RLS and revocation of default API access.
2. `202612010002_authorization.sql`: roles, 36 permission keys, signup trigger and backfill, private authorization predicates, `current_access` and `has_permission` RPCs, explicit grants and policies.
3. `202612010003_storage.sql`: private product-image, invoice, and delivery-proof buckets; read policies based on visible metadata. No upload privileges yet.

All monetary values use integer paise (`bigint`); percentage coupons use basis points. Stock counts are integer sellable units, with `net_quantity` as decimal package size. Fractional-weight checkout, tax calculation, stock reservations, order transitions, provider verification, coupon limits, refund caps, purchase receipt reconciliation and immutable event/snapshot enforcement require later transactional workflows. Current constraints alone do not implement those workflows. PostgreSQL `bigint` values above JS safe integers must not be converted to floating-point money; Phase 4 must adopt safe minor-unit parsing and limits. Seed data is fictional and local only. No real credentials in migrations or seeds.

## Bootstrap and local accounts
Use a disposable local database for testing. Create separate users in Supabase Studio Authentication and confirm their email (or complete signup via local email inbox). Copy the exact Auth UUID. For the initial superadmin, run `scripts/bootstrap-superadmin.sql` in Studio SQL Editor after replacing the zero UUID with the dedicated confirmed account. It refuses to run after an initial admin exists and records an audit event. For staff, run `scripts/provision-employee.sql` as a trusted owner with the dedicated UUID, unique employee code, and one allowed subrole. Neither script is a migration or an API. Do not use these scripts to promote existing customer accounts with order history; create separate identities. Production staff invitations, admin role-change API, MFA, recovery runbook and rate-limit review are still pending. The operator must protect the Supabase owner account and service-role key. Never expose either to the frontend.

## Verification
`npm run test:static` checks source invariants only. `npm run test:db` runs 47 pgTAP assertions under actual API database roles on local Supabase, including malicious metadata, cross-account reads/writes, assigned deliveries, suspended staff, role escalation, monetary constraints, and duplicate payment idempotency. It does not contact the Auth HTTP service. `npm run test:auth-api` uses local Auth and REST to verify sign-in, access RPC, ownership, unsafe writes, and logout. It creates temporary confirmed users using the local service key and removes them afterward. Registration confirmation and password recovery email should also be tested manually through the local mail inbox; the UI alone is not proof of delivery. All live tests are pending in the authoring environment.


## Phase 3 authorization delta
The fourth migration introduces narrow public catalog/review projections, authenticated customer cart/wishlist/default-address RPCs, and revokes direct cart writes. Existing RLS policies and roles remain. Phase 2 cart test assertions now exercise the guarded RPC; all live tests remain pending. See `STOREFRONT.md`.
