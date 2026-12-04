# SmartMart requirements traceability — v0.8.0 QA candidate

Basis: original `docs/MASTER_SPECIFICATION.txt` (sections 1–17), source inspection of the Phase 7 archive plus Phase 8 changes. **S** = source implementation located, runtime unverified; **P** = partial implementation, stated missing scope; **N** = not implemented/configured. No item is marked end-to-end verified. Static and isolated tests only demonstrate limited checks. This matrix groups related requirements rather than claiming a line-by-line formal audit.

| Spec | Requirement | Status | Evidence / remaining gap |
|---|---|---|---|
| 1–3 | React TS Vite Tailwind, components, Router, Query, forms/Zod, Recharts | S | package.json, package-lock.json, eslint.config.js, vite.config.ts; lint, typecheck, Vitest (22/22), lazy chunked build (`179.42 kB` main) verified |
| 1–3 | Three portals, shared Supabase DB/Auth/RLS, privileged Edge operations | S | src/app/app.tsx, migrations 1–10, 29 Edge Functions (`deno check` 29/29); live DB/runtime gate blocked on Docker |
| 2 | Storage and Realtime | P | migration 3 & 10 signed private image upload (`admin-image-upload`, `AdminImageManager`); live Storage upload & Realtime pending Docker/Supabase |
| 2,6 | Multi-provider payments, Razorpay, mock, COD, Cashfree | P | provider adapters for mock/test Razorpay and COD; live mode disabled, Cashfree absent |
| 2,12 | Email/SMS/WhatsApp and AI integration | P | `_shared/notification-provider.ts` (`dev_capture` + webhook Email/SMS/WhatsApp) and `send-order-notification`; live external endpoints/keys unconfigured |
| 4 | Customer registration, own data and customer role | S | migration 2, auth-context, account pages; email confirmation/recovery and RLS tests pending |
| 4 | Five employee subroles and single-store isolation | S | migration 2, employee commands/role navigation; tested only statically, assigned work/live permissions pending |
| 4 | Superadmin bootstrap and secure role assignment | S | scripts/bootstrap-superadmin.sql, migration 7; existing dedicated Auth account required |
| 4 | Dynamic permissions/manager provisioning | P | fixed matrix, authorized admin assignment; custom editing and manager provisioning not complete |
| 5A | Profiles/roles/permissions/employee records | S | migrations 1–2; SQL unexecuted |
| 5B | Categories, brands, products, variants, tags, images | S | migrations 1,4,7,10; catalog projection, admin records, CSV bulk import (`admin_bulk_import_catalog`), signed image upload (`admin-image-upload`); runtime pending |
| 5C | Inventory, batches, movements, suppliers, POs | S | migrations 1,5,6,7,10; stock counts (`admin_stock_count`), legacy batch reconciliation & runtime transaction proof pending |
| 5D | Addresses, persistent cart/wishlist | S | migrations 1,4,8; customer routes; no guest persisted cart |
| 5E | Orders, snapshots, slots, deliveries/events | S | migrations 1,5,6,9; state machines, assigned delivery; proof/OTP and failed-delivery recovery partial |
| 5F | Payments/refunds/invoices | P | migrations 1,5,7,10; delivered test refunds, GST invoice breakdown/generation (`generate_gst_invoice`, `generate-invoice`), COD refund (`admin_process_return`); live payment/runtime pending |
| 5G | Coupons, loyalty and referral ledger | P | migrations 1,5,8,10; redemption (`customer_redeem_loyalty`, `redeem-loyalty`), return reversal (`private.reverse_order_loyalty`), COD rewards; runtime & abuse tuning pending |
| 5H | Support/settings/audit/notifications | S | migrations 1,6,7,8,9,10; extended settings (`admin_update_extended_setting`), notification delivery ledger (`notification_deliveries`), dev capture + webhook providers |
| 5 | FK/index/check constraints, RLS/default deny, unique IDs | S | migrations 1–10; static RLS/grant verification passed; execution & live policy audit pending Docker |
| 6 | Authoritative price/currency/order references | S | checkout RPC and payment event guards; no runtime validation |
| 6 | Raw signature + independent provider verification, duplicates | S | payment-webhook, payment-provider, refund-provider; fixture tests only |
| 6 | Payment timeout/reservation safety/reconciliation | P | checkout control, reconciliation job; unresolved remote creation manual recovery UI, scheduler and refund sweep absent |
| 7 | Atomic checkout/reserve/slot/coupon/order | S | migration 5; API concurrency test authored not run |
| 7 | Stock deduction at fulfillment, FEFO, movements | S | migration 6,7; batch reconcile and parallel pack tests pending |
| 7 | Cancellation | P | migrations 9,10; unpaid cancellation (`cancel-order`) & pre-pack paid order cancellation (`admin_cancel_paid_order`); live DB/refund runtime pending |
| 7 | Returns/refunds/restock after inspection | P | migrations 9,10; return intake (`request-return`), inspection/unopened restock/COD refund/loyalty clawback (`return_inspections`, `admin_process_return`); live DB runtime pending |
| 8 | Public home/shop/categories/search/deals/product | S | customer routes/catalog functions; public E2E passed (`public.spec.ts`); search autocomplete and relevance ranking incomplete |
| 8 | Cart/checkout/confirmation/tracking | S | customer cart/checkout/account; test payment only |
| 8 | Login/register/forgot/reset | S | auth pages; real email and recovery verification pending |
| 8 | Account/profile/addresses/orders/wishlist | S | account.tsx and cart.tsx; GST invoice print view & loyalty redemption added; runtime checks pending |
| 8 | Reviews, support, notifications, loyalty | P | migrations 9,10; review moderation, support, loyalty earn/redeem UI & notifications; live runtime pending |
| 9 | Employee dashboard/tasks/orders/picking/packing | S | employee overview/orders and migration 6; substitution and partial fulfillment not supported |
| 9 | Barcode, inventory/detail/adjustments/expiry | S | employee inventory, stock lookup and transaction commands; scanner hardware tests pending |
| 9 | Receiving/POs/customers/support/shifts/profile | S | employee pages and migration 6; customer directory bounded, shift not payroll |
| 9 | Delivery assignment/updates/proof | P | assigned staff updates and exact COD; protected photo/OTP proof absent |
| 10 | Admin dashboard/analytics/reports | P | admin dashboard, BI panel (`admin_bi_report`, category/gross revenue/expiry/cancellation metrics) and safe CSV; live BI queries pending Docker |
| 10 | Products/create/edit/category/brand/pricing/import | S | admin records forms, dedicated routes (`/admin/products/new`, `/admin/products/:id`), CSV import (`AdminBulkImport`) and image uploads (`AdminImageManager`); runtime pending |
| 10 | Stock/batches/movements/expiry/supplier/PO | S | admin inventory/procurement commands, stock count (`AdminStockCounts`), dedicated PO detail (`/admin/purchase-orders/:id`); runtime pending |
| 10 | Orders/deliveries/payments/refunds/invoices/reconciliation | P | admin order detail, GST invoice generation, test refund/reconcile/cancelled-refund endpoints; live gateway/runtime pending |
| 10 | Customers/employees/roles/permissions | P | dedicated customer/employee detail routes (`/admin/customers/:id`, `/admin/employees/:id`), provisioning and read-only role matrix; custom role editing absent |
| 10 | Promotions/coupons/loyalty/support/notifications/slots | P | coupon-based promotions, loyalty rules/redemption/reversal, support, notifications, slot control; campaign/referral settings incomplete |
| 10 | Store/payments/delivery/taxes/integrations/settings/audit | S | extended settings routes (`settings/taxes`, `settings/payments`, `settings/integrations`), tax slab/HSN config (`tax_categories`); live review pending |
| 11 | Responsive premium design, accessible forms and states | P | desktop/mobile Playwright screenshots & overflow checks verified (`public.spec.ts`); authenticated portal accessibility & WCAG audit pending Docker |
| 12A | Catalog-grounded AI assistant and budget | S | migration 8, shopping-assistant, advanced-model; fixture tests; external AI request not tested |
| 12B | Forecast/reorder | P | 28-day delivered COD baseline with history thresholds; no seasonal ML, confidence intervals or stockout adjustment |
| 12C | Expiry/waste and near-expiry campaigns | P | expiry analytics/alerts and FEFO; near-expiry promo automation, full waste reporting missing |
| 12D | Recommendations, reorder, lists, retention | P | query-based alternatives, reorder, saved lists; marketing consent/personalized retention/repeat purchase analytics incomplete |
| 12E | Financial and operational BI | P | dashboard & `admin_bi_report` BI metrics; profit/margin/settlement/employee performance & live DB testing pending |
| 12F | INR, PIN codes, UPI, COD, localization, GST | P | paise/PIN/COD/test gateway, EN/TE/HI UI + `profiles.preferred_language` sync verified publicly, GST slab/HSN invoices added; actual live UPI & CA tax review pending |
| 13 | Named customer Edge Functions | P | checkout, validate-coupon, cancel-order, request-return, create-support-ticket, redeem-loyalty, generate-invoice |
| 13 | Payment Edge Functions | P | create/webhook/status/refund/reconcile; test mode only; refund sweeper missing |
| 13 | Employee Edge Functions | S | inventory-adjust/receive, order-pick/pack, delivery-update/assign; Deno check passed, server runtime pending |
| 13 | Admin Edge Functions | S | admin-operation, admin-aftercare, admin-reconcile, admin-completion, admin-image-upload; Deno check passed, live runtime pending |
| 13 | Background tasks | P | process-expiry-alerts, generate-demand-forecast, send-order-notification; Deno check passed, external webhook/scheduler keys pending |
| 14 | Auth/RLS/authorization, trusted service role, input validation | S | database permission gates, JWT identity verification, restricted RPCs; live security test required |
| 14 | Rate limits and abuse protection | P | migration 9 per-user Edge quota 120/min, assistant daily quota, bounded byte streams; direct RPC/public/auth/IP limits, referral abuse, MFA pending |
| 14 | Secure storage, SQL/XSS/CSRF, retention, HTTPS | P | signed URLs, React escaping, explicit RPCs, CORS/security headers + CSP report-only (`vercel.json`); staging CSP enforcement, retention/privacy & pen testing pending |
| 14 | Audit, backup and recovery | P | append-only application audit policies, deployment & backup runbooks; restore drills and external alert configuration not performed |
| 15 | Authentication, shopping, inventory, payment, fulfillment, admin tests | P | static/unit (92/92), Vitest (22/22), lint, typecheck, build, Deno (29/29) & public Playwright (2/2) passed; **279** pgTAP assertions & live API/Playwright blocked on Docker |
| 15 | Acceptance: register/shop/pay/test/track | P | source exists; no verified live workflow |
| 15 | Acceptance: employee/admin real records and persistence | P | source exists; no verified live workflow |
| 15 | Acceptance: concurrency, event dedupe, safe access | P | locks/idempotency and tests authored; no runtime proof |
| 15 | Acceptance: documented setup and known gaps | S | README, TEST_RESULTS.md, SECURITY_AUDIT.md, EXECUTION_CHECKLIST.md, FINAL_IMPLEMENTATION_REPORT.md |
| 16–17 | Phase order, preserving work, tests and status | S | preserved migrations 1–9 byte-identical, added migration 10, updated docs & clean archive |
| 16 phase 8 | CI/CD, monitoring, backup, deployment | P | updated QA workflow (`lint`, `deno check --config`), CSP report-only, deployment checklist; no CI run, deployment, monitoring or restore verified |

## Release gates still required
- Start local Docker Desktop + Supabase, run all 10 migrations (`0001`–`0010`), `npm run test:db` (**279** pgTAP assertions), `supabase db lint --local`, HTTP Auth/checkout race tests, and live 3-portal Playwright checks (`test:e2e:live`).
- Resolve or formally sign off `npm audit --audit-level=high` (6 advisories requiring major upgrades `react-router-dom@7`, `zod@4`, `vitest@5`).
- Review GSTIN/HSN/tax rules and return policies with a qualified CA/accountant; reconcile any legacy unbatched stock; configure external payment/notification/scheduler secrets and backup restore drill before any staging/production launch.
