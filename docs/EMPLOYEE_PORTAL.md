# Phase 5 — Employee portal and fulfillment

Status: source implemented, not runtime verified. Version 0.5.0. Keep all previous acceptance gates open. Do not introduce real customer, inventory or cash records until the migration, authorization and fulfillment integration tests pass and the business approves operational procedures.

## Architecture and boundaries

All five prior migrations are unchanged. `202612010006_employee.sql` adds five public read-only RLS tables (pick counts, order batch allocations, receiving discrepancies, support updates and employee shifts) and a private idempotency ledger. Browser reads use the authenticated Supabase client and RLS or narrowly scoped read RPCs. The Edge Functions authenticate the bearer token with Supabase Auth `getUser`, validate a fixed command/payload schema and pass the verified actor ID to the service-only `employee_command` RPC. The RPC rechecks the current active role, permission, affected record and state. It locks records, writes audit history and stores the outcome using `(actor_id, request_key)` in one transaction. Same key + same input returns the stored outcome; mismatched input is rejected. It cannot perform arbitrary table writes, role assignment, pricing or online payment mutation. Read RPCs use `auth.uid()` and existing permission predicates. No new browser secrets or environment variables.

### Routes

- `/employee/dashboard`, `/employee/tasks`: role-dependent bounded operational queue metrics and links to workspaces.
- `/employee/orders`, `/employee/orders/:orderId`, `/employee/picking`, `/employee/packing`: paged authorized orders, scoped order item/FEFO lookup, barcode or SKU verification, absolute counted quantities, packing checklist and exact batch plan.
- `/employee/inventory`, `/employee/inventory/:variantId`, `/employee/inventory/adjustments`, `/employee/inventory/expiry`: internal SKU/barcode lookup, on-hand/reserved/tracked/sellable quantities, opening batch reconciliation, positive/negative adjustment with reason, expiry-sorted batches.
- `/employee/receiving`, `/employee/purchase-orders`: existing purchase orders and items, partial receipt, completed receipt, discrepancies and receipt history. PO creation and supplier administration remain Phase 6.
- `/employee/deliveries`: assignment, dispatch, failed handover, retry assignment, assigned-staff delivery confirmation and COD record.
- `/employee/support`: manager assigns active support staff; scoped ticket conversation, resolution and manager closure. `/account/support` allows customers to create their own tickets and view messages. Optional order linkage is supported in the API, not exposed by the current form.
- `/employee/customers`: read-only contact directory permitted by existing RLS, which may include staff for managers; `/employee/profile`: own identity; `/employee/shifts`: open/close shift, handover, audit-derived operation summary.

Navigation and route gates are presentation, not authorization. Queue lists are real database queries, not fabricated records. Lists use explicit limits (orders 30 per page, stock/batches/deliveries 200, PO/support 100); dashboard numbers are bounded rather than full-store analytics. Refetch or use lookup for current records; realtime and full pagination for non-order queues remain future improvements.

### Command access

| Command | Required capability |
|---|---|
| start_pick, pick_item | orders.pick |
| pack | orders.pack |
| opening_batch, adjust_stock | inventory.adjust |
| receive, receiving_note | inventory.receive |
| assign_delivery | delivery.assign; assignee must have delivery.assigned and be active |
| dispatch | delivery.update, delivery.update_limited, or assigned delivery employee |
| deliver, delivery_failed | delivery.update or assigned delivery employee |
| support_assign | support.read_all; active support.assigned employee |
| support_update | support.read_all or assigned support.assigned employee; manager only closure |
| shift_start, shift_end | active employee with own shift |

Manager role retains the Phase 2 permission matrix. Inventory staff cannot fulfill orders. Order staff cannot collect cash, assign staff, or edit inventory. Delivery staff can only update assigned orders. Cashier/support staff cannot update unrelated tickets, collect cash through delivery operations or grant refunds. Unassigned employee has profile and shift access only. Superadmin uses the same verified permissions for server commands, but its dedicated operational screens are Phase 6.

### API contract

POST authenticated JSON `{ "key": "<uuid>", "command": "<allowlisted command>", "payload": { ... } }`. `key` is a retry identity; a fresh, deliberate operation receives a new key. `id` denotes order, variant, PO item, support ticket or shift according to the command. `shift_start` accepts an empty payload. Responses include `ok: true` and applicable order/variant/status/quantity; SQL errors map to access/validation errors or a safe retry message. Named endpoints: `order-pick`, `order-pack`, `inventory-adjust`, `inventory-receive`, `assign-delivery`, `delivery-update`; support/shift commands use `employee-operation`. All share the exact allowlist validator. `create-support-ticket` accepts key, subject, description and optional order_id; it returns the created ID and enforces customer ownership and a 10-ticket daily limit with a per-customer lock.

| Command | Additional payload fields |
|---|---|
| pick_item | item_id, quantity (absolute integer), optional code |
| pack | confirmed:true, allocations object keyed `itemUUID:batchUUID` with integer quantities |
| opening_batch | quantity, batch_number, verified purchase_date, optional expiry_date, note |
| adjust_stock | signed quantity, note; positive: unique batch_number and optional expiry_date; negative: batch_id |
| receive | positive quantity, unique batch_number, optional expiry_date, note |
| receiving_note | note |
| assign_delivery / support_assign | employee_id |
| deliver | note (physical handover/receipt reference); COD only: cash_minor equal to authoritative total |
| delivery_failed / shift_end | note |
| support_update | status, customer-visible note |

Input bounds: stock delta magnitude <=100,000; picked count <=999; pack plan <=140 allocations (HTTP body size bounded, larger plans need a future segmented workflow); notes bounded to their action. Browser retry keys use a SHA-256 request digest and random key in sessionStorage, plus in-memory fallback, not plaintext payloads. Retry identical action after ambiguous response; inspect actual records before clearing a key. Across browser tabs/devices or after session storage loss, manually reconcile ambiguous operations. The database protects same-key retries, not intentionally new commands.

## Fulfillment and stock invariants

1. Phase 4 creates confirmed COD (`cod_due`) or verified-paid online orders and holds stock. Pending, failed or payment-review orders are ineligible for fulfillment.
2. `confirmed -> picking`: order locked, held reservation and eligible payment rechecked. Pick counts are absolute and cannot exceed ordered counts. Optional exact SKU/barcode check supports keyboard-wedge scanners; no camera scanner integration. No substitutions or partial packing.
3. `picking -> packed`: all quantities must match, employee must confirm physical counts, package integrity and the exact FEFO lots shown. Transaction locks order, checkout control, delivery row, then inventory in variant ID order and batch rows sorted expiry (null last), purchase date, UUID. Unexpired batches only. Exact batch plan must match the one confirmed by employee; stale plans fail and roll back. The batch sum must match on-hand. Batch quantities, on-hand and reserved decrease together, a sale movement is inserted per variant, allocation history recorded, and reservation transitions to `consumed`. No separate release movement for a consumed reservation; repeated pack cannot deduct again. Coupon/slot reservations remain counted for fulfilled orders.
4. Assignment can happen before packing, but dispatch requires consumed stock, packed/dispatched order, an active assigned driver and eligible payment. Limited order-staff permission only allows dispatch. No direct browser order status writes. Failed handover sets delivery status failed, adds a customer-visible event/notification, leaves order dispatched, stock consumed, COD due. Manager can assign again and dispatch retry. No automatic restock/refund.
5. Delivery completion requires dispatched order and assigned driver/manager. Batch expiry is checked again at dispatch and completion. COD requires explicit human confirmation of actual physical handover and exact collected amount (integer paise); payment row is locked and updated only for provider `cod`, event and audit written, order marked paid and delivered in same transaction. This is a staff-attested cash ledger entry, not an independently bank-verified payment. Online provider statuses are never set by employee actions. Online payment requires Phase 4 verified capture. No actual money was received or processed in this development environment.

### FEFO and legacy migration policy

Expiry uses Asia/Kolkata local calendar date; a batch dated today remains eligible (store policy to confirm before launch). Null expiry is allowed for non-fresh items where appropriate; fresh receipts require expiry. Opening batch requires verified original purchase date, batch number, count and reason, and may register already-expired goods without adding inventory. It does not generate fictitious expiry dates. Existing inventory with no batch records may still use Phase 4 checkout compatibility; packing blocks until reconciled. For variants with any batch records, new inventory reservations are rejected unless total batches match on-hand and unexpired units cover all held reservations. The older customer catalog/quote still shows physical available stock and can overstate eligible stock before the final reservation guard rejects checkout. Update catalog and quote to present expiry-aware availability and disallow legacy checkout before production. Existing holds that become expired need operator recovery; do not force dispatch or blindly release paid reservations.

Stock mutations always lock the inventory row before batch changes. Positive adjustment creates a new batch; negative adjustment is scoped to a selected batch and cannot remove reserved physical or reserved sellable stock. No implicit negative inventory. New supplier receipts are against ordered/partially received PO items and cannot exceed the ordered remainder. A purchase order row lock serializes receipts and allows completion detection. Unique variant/batch number means repeated supplier lot labels across shipments currently need a distinct internal batch code or future lot-merging flow. Procurement costs, GST accounting and over-receipt approvals remain Phase 6+; discrepancies can be logged but excess goods are not received by this release.

### Security and audit limitations

Audit records append actor, action, operation target, retry key and safe metadata; stock movements store reason and quantity; support messages are customer-visible and separate from audit. Private retry ledger contains validated payloads including staff notes/customer ticket content; retain and protect per approved retention policy, avoid unnecessary personal information in notes. Support updates expose only message/timestamp identifiers to customers, not actor ID. Browser writes remain denied on protected operational tables. No direct online payment update endpoint added. New SQL migration, RLS, grant semantics, locking and concurrency have not been executed in PostgreSQL here. Production rate limiting, MFA, retention, backup and independent security review remain required. Photo/signature/OTP proof, failed-delivery stock returns, substitutions, confirmed-order cancellation, returns/refunds, cash drawer settlement and formal GST billing are not implemented. Cash handling controls require business review and actual receipt reconciliation. Notification records are persisted, not sent by SMS/WhatsApp/email.

## Local setup and acceptance checks (Windows)

1. Extract the combined ZIP. Use Node 22.12+ / npm 10+, start Docker Desktop, then `npm install`, `npm run db:start`, `npm run db:status`. Use public local URL and anon key in `.env.local` and server-only variables in `supabase/functions/.env` as Phase 4 documents. Set `ENABLE_COD=true` and optionally `SMARTMART_ENV=development`, `ENABLE_MOCK_PAYMENTS=true`; keep Razorpay test disabled until separately tested.
2. For an existing database, apply `npx supabase migration up --local`. Do NOT run `db:reset` against valuable data. For a fresh disposable local database the seed adds a fictional 50-unit demo batch matching the 50 original demo rice units. Migration up on an existing database does not rerun seed; use an authorized inventory employee to register actual opening batches from counted stock. For existing demo stock, only register the actual fixture count not already tracked; don't add 50 to on-hand. No real stock fixtures.
3. Use Supabase Studio/Auth to create separate confirmed test accounts for customer, store_manager, inventory_staff, order_staff, delivery_staff, cashier_support. Create a unique test account for each; run `scripts/provision-employee.sql` with the dedicated UUID, role and unique employee code from a trusted DB-owner session. Do not expose the provisioning script to the browser or promote a real customer account. The exact bootstrap process is in `docs/AUTHORIZATION.md`.
4. Start Edge Functions: `npm run functions:serve`. In another terminal: `npm run dev`. Customer at `/`; employees at `/employee/login`. Use localhost or HTTPS for browser Web Crypto and session storage.
5. Run `npm run test:static`, `npm run test:employee`, `npm run test:payments`, `npm run typecheck`, `npm test`, `npm run build`, `npm run test:db`. Run existing opt-in Auth and concurrent checkout API tests on disposable local DB only, as documented. Add an independent concurrent pack/adjust/receive test before accepting production traffic.
6. With fictional customer address PIN 999999, create a COD order for demo rice. As order_staff start picking, verify counts and exact FEFO plan, pack, check on-hand/reserved/batch movements. As manager assign active delivery staff; dispatch. As assigned driver confirm fictional physical receipt and exact cash amount only in disposable test DB. Check order history, COD ledger and audit. Repeat requests with same key and ensure one effect. Try unpaid order, wrong role, wrong driver, wrong amount, expired or insufficient lot, stale allocation, adjustment touching reserved stock; verify rejection without changes. Use separate accounts to test RLS and direct API denial.
7. Create fictional supplier and ordered PO via trusted DB-owner setup for local tests (Phase 6 admin creation pending), receive partially and completely with separate batches; test over-receipt. Create customer support ticket, assign, update, resolve, close. Start/end staff shift and verify summary. Test failed delivery/reassignment. Use pgTAP fixtures for assertions, not production data.

## Executed vs pending

Executed here: 27 static source checks, 8 isolated staff validator/navigation tests, 10 existing payment provider fixture tests, 60 standalone TypeScript transpile/syntax checks. These do not establish runtime behavior. New 62 pgTAP assertions authored (177 combined); not executed. Prior migrations, Auth, payment integration, Supabase function runtime, full dependency-aware typecheck, Vitest, Vite production build, browser/device checks and concurrent checkout remain pending. `npm ping` failed with EAI_AGAIN, and Docker/PostgreSQL/Supabase CLI/Deno are absent. See `PROJECT_STATUS.md` for the combined gate list.
