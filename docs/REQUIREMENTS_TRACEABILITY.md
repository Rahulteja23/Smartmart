# SmartMart requirements traceability — v0.8.0 QA candidate

Basis: original `docs/MASTER_SPECIFICATION.txt` (sections 1–17), source inspection of the Phase 7 archive plus Phase 8 changes. **S** = source implementation located, runtime unverified; **P** = partial implementation, stated missing scope; **N** = not implemented/configured. No item is marked end-to-end verified. Static and isolated tests only demonstrate limited checks. This matrix groups related requirements rather than claiming a line-by-line formal audit.

| Spec | Requirement | Status | Evidence / remaining gap |
|---|---|---|---|
| 1–3 | React TS Vite Tailwind, components, Router, Query, forms/Zod, Recharts | S | package.json, src/app, src/components; dependencies and build blocked; shadcn-style subset |
| 1–3 | Three portals, shared Supabase DB/Auth/RLS, privileged Edge operations | S | src/app/app.tsx, migrations 1–9, supabase/functions; runtime gate open |
| 2 | Storage and Realtime | P | migration 3 signed private assets; direct image upload and realtime subscriptions not complete |
| 2,6 | Multi-provider payments, Razorpay, mock, COD, Cashfree | P | provider adapters for mock/test Razorpay and COD; live mode disabled, Cashfree absent |
| 2,12 | Email/SMS/WhatsApp and AI integration | P | server-side optional OpenAI and in-app notifications; external communications not implemented or verified |
| 4 | Customer registration, own data and customer role | S | migration 2, auth-context, account pages; email confirmation/recovery and RLS tests pending |
| 4 | Five employee subroles and single-store isolation | S | migration 2, employee commands/role navigation; tested only statically, assigned work/live permissions pending |
| 4 | Superadmin bootstrap and secure role assignment | S | scripts/bootstrap-superadmin.sql, migration 7; existing dedicated Auth account required |
| 4 | Dynamic permissions/manager provisioning | P | fixed matrix, authorized admin assignment; custom editing and manager provisioning not complete |
| 5A | Profiles/roles/permissions/employee records | S | migrations 1–2; SQL unexecuted |
| 5B | Categories, brands, products, variants, tags, images | S | migrations 1,4,7; catalog projection and admin records; upload/bulk imports missing |
| 5C | Inventory, batches, movements, suppliers, POs | S | migrations 1,5,6,7; legacy stock reconciliation and runtime transaction proof pending |
| 5D | Addresses, persistent cart/wishlist | S | migrations 1,4,8; customer routes; no guest persisted cart |
| 5E | Orders, snapshots, slots, deliveries/events | S | migrations 1,5,6,9; state machines, assigned delivery; proof/OTP and failed-delivery recovery partial |
| 5F | Payments/refunds/invoices | P | migrations 1,5,7; delivered test refunds, invoice records only; GST generation/COD refunds pending |
| 5G | Coupons, loyalty and referral ledger | P | migrations 1,5,8; redemption limits and COD rewards; points redemption and reward reversal not implemented |
| 5H | Support/settings/audit/notifications | S | migrations 1,6,7,8,9; no external transports, broad settings incomplete |
| 5 | FK/index/check constraints, RLS/default deny, unique IDs | S | migrations 1–9; execution and independent policy audit pending |
| 6 | Authoritative price/currency/order references | S | checkout RPC and payment event guards; no runtime validation |
| 6 | Raw signature + independent provider verification, duplicates | S | payment-webhook, payment-provider, refund-provider; fixture tests only |
| 6 | Payment timeout/reservation safety/reconciliation | P | checkout control, reconciliation job; unresolved remote creation manual recovery UI, scheduler and refund sweep absent |
| 7 | Atomic checkout/reserve/slot/coupon/order | S | migration 5; API concurrency test authored not run |
| 7 | Stock deduction at fulfillment, FEFO, movements | S | migration 6,7; batch reconcile and parallel pack tests pending |
| 7 | Cancellation | P | migration 9, cancel-order; unpaid COD before pick or unstarted online only; paid or later cancellation/manual recovery pending |
| 7 | Returns/refunds/restock after inspection | P | migration 9 request-return and admin triage; inspection, receipt, restock, COD refund, paid cancellation and reversal incomplete |
| 8 | Public home/shop/categories/search/deals/product | S | customer routes/catalog functions; search autocomplete and relevance ranking incomplete |
| 8 | Cart/checkout/confirmation/tracking | S | customer cart/checkout/account; test payment only |
| 8 | Login/register/forgot/reset | S | auth pages; real email and recovery verification pending |
| 8 | Account/profile/addresses/orders/wishlist | S | account.tsx and cart.tsx; runtime checks pending |
| 8 | Reviews, support, notifications, loyalty | P | customer account, migration 9 review submission/moderation, support, notification and loyalty; redemption not implemented |
| 9 | Employee dashboard/tasks/orders/picking/packing | S | employee overview/orders and migration 6; substitution and partial fulfillment not supported |
| 9 | Barcode, inventory/detail/adjustments/expiry | S | employee inventory, stock lookup and transaction commands; scanner hardware tests pending |
| 9 | Receiving/POs/customers/support/shifts/profile | S | employee pages and migration 6; customer directory bounded, shift not payroll |
| 9 | Delivery assignment/updates/proof | P | assigned staff updates and exact COD; protected photo/OTP proof absent |
| 10 | Admin dashboard/analytics/reports | P | admin dashboard, records, daily aggregate and current-page CSV; comprehensive business reporting absent |
| 10 | Products/create/edit/category/brand/pricing/import | P | admin records forms and product image association; dedicated detail route, CSV import and image upload missing |
| 10 | Stock/batches/movements/expiry/supplier/PO | P | admin inventory and procurement commands; stock-count workflow and dedicated PO detail incomplete |
| 10 | Orders/deliveries/payments/refunds/invoices/reconciliation | P | admin records and test refund/reconcile endpoints; invoices not generated; recovery workflow incomplete |
| 10 | Customers/employees/roles/permissions | P | customer/employee status, provisioning and read-only role matrix; dedicated detail and custom role editing absent |
| 10 | Promotions/coupons/loyalty/support/notifications/slots | P | coupon-based promotions, loyalty records, support, notifications, slot control; campaign/referral settings incomplete |
| 10 | Store/payments/delivery/taxes/integrations/settings/audit | P | store and delivery settings/audit; payment, tax, integration UI absent |
| 11 | Responsive premium design, accessible forms and states | P | responsive source with explicit loading/errors; browser visual, keyboard, contrast and accessibility audit not run |
| 12A | Catalog-grounded AI assistant and budget | S | migration 8, shopping-assistant, advanced-model; fixture tests; external AI request not tested |
| 12B | Forecast/reorder | P | 28-day delivered COD baseline with history thresholds; no seasonal ML, confidence intervals or stockout adjustment |
| 12C | Expiry/waste and near-expiry campaigns | P | expiry analytics/alerts and FEFO; near-expiry promo automation, full waste reporting missing |
| 12D | Recommendations, reorder, lists, retention | P | query-based alternatives, reorder, saved lists; marketing consent/personalized retention/repeat purchase analytics incomplete |
| 12E | Financial and operational BI | P | orders/COD/test metrics/stock alerts and daily counts; profit, margin, turnover, stockout, settlement, employee performance incomplete |
| 12F | INR, PIN codes, UPI, COD, localization, GST | P | paise/PIN/COD/test gateway, partial English Telugu Hindi; actual UPI live mode, GST and festival collections not complete |
| 13 | Named customer Edge Functions | P | checkout, validate-coupon, cancel-order, request-return, create-support-ticket; tracking via RLS direct query rather than dedicated function |
| 13 | Payment Edge Functions | P | create/webhook/status/refund/reconcile; test mode only; refund sweeper missing |
| 13 | Employee Edge Functions | S | inventory-adjust/receive, order-pick/pack, delivery-update/assign; server runtime pending |
| 13 | Admin Edge Functions | P | explicit command dispatch and admin-aftercare/admin-reconcile; no separate named functions for every command, bulk import not implemented |
| 13 | Background tasks | P | process-expiry-alerts and generate-demand-forecast, DB notification triggers; invoice and external messaging not implemented |
| 14 | Auth/RLS/authorization, trusted service role, input validation | S | database permission gates, JWT identity verification, restricted RPCs; live security test required |
| 14 | Rate limits and abuse protection | P | migration 9 per-user Edge quota 120/min, assistant daily quota, bounded byte streams; direct RPC/public/auth/IP limits, referral abuse, MFA pending |
| 14 | Secure storage, SQL/XSS/CSRF, retention, HTTPS | P | signed URLs, React escaping, explicit RPCs, CORS/security headers; CSP review, retention/privacy, signed storage and penetration testing pending |
| 14 | Audit, backup and recovery | P | append-only application audit policies, deployment runbook; restore drills and external alert configuration not performed |
| 15 | Authentication, shopping, inventory, payment, fulfillment, admin tests | P | static/unit tests executed; 258 pgTAP assertions and HTTP/Playwright source not run; full coverage/race/load tests incomplete |
| 15 | Acceptance: register/shop/pay/test/track | P | source exists; no verified live workflow |
| 15 | Acceptance: employee/admin real records and persistence | P | source exists; no verified live workflow |
| 15 | Acceptance: concurrency, event dedupe, safe access | P | locks/idempotency and tests authored; no runtime proof |
| 15 | Acceptance: documented setup and known gaps | S | README, phase docs, status and deployment runbook; setup not verified |
| 16–17 | Phase order, preserving work, tests and status | S | archived prior files, unchanged migrations 1–8, updated status; production acceptance not reached |
| 16 phase 8 | CI/CD, monitoring, backup, deployment | P | QA workflow and staging config authored; no CI run, deployment, monitoring or restore verified |

## Release gates still required
- Install dependencies, commit reviewed lockfile, full TypeScript/Deno checks, lint, build, dependency audit, Vitest, accessibility and browser suite.
- Fresh and upgraded database migration tests, pgTAP, RLS/role/auth/storage/abuse tests; concurrency on checkout, packing, receive, cancel and refunds. Separate authorized accounts; real Edge runtime checks.
- Complete critical gaps above (paid cancellation, returns inspection/restocking, GST invoices, COD refund/reversal, live payment provider, payment recovery, stock reconciliation, production policies); verify real external integrations in appropriate test environment. No real payment enabled now.
- Verify CI, staging, secrets, Auth redirects, security headers, scheduler, monitoring, backup/restore, load and independent security/legal review. No go-live until all mandatory gates pass.
