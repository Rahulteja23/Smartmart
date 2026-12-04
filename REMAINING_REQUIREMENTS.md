# SmartMart Remaining Requirements

Categorized by implementation status vs live runtime/external setup dependencies:

## 1. Environment & Live Runtime Verification (Blocked on Docker Desktop)
- Local Supabase PostgreSQL startup (`npm run db:start`), execution of migrations `0001`–`0010`, and `supabase db lint --local`.
- Live pgTAP test suite execution (`npm run test:db` — 279 total assertions across 8 SQL test files).
- Live HTTP Auth/REST integration tests (`npm run test:auth-api`) and live checkout race condition test (`npm run test:checkout-api`).
- Live 3-portal Playwright E2E suite (`npm run test:e2e:live`) and end-to-end fulfillment/return/GST/BI browser walkthroughs.
- Provisioning the 8 local test accounts across Customer A, Customer B, Store Manager, Inventory Staff, Order Staff, Delivery Staff, Cashier/Support, and Superadmin.

## 2. External Provider Configuration (Awaiting Credentials / Business Authorization)
- **Razorpay Test / Live Mode**: `ENABLE_RAZORPAY_TEST` remains `false`; requires Razorpay test keys (`rzp_test_...`) and reachable HTTPS webhook endpoint (`/functions/v1/payment-webhook`). Real-money payments remain disabled.
- **Cashfree Adapter**: Not implemented (`PAYMENT_PROVIDER` abstraction supports adding a Cashfree adapter cleanly alongside `RazorpayTestProvider` and `MockProvider`).
- **OpenAI Shopping Assistant**: `ENABLE_AI_ASSISTANT` remains `false`; requires `AI_PROVIDER_API_KEY` and `AI_MODEL` verification. Catalog-grounded mode works without external AI.
- **Email / SMS / WhatsApp Live Transport**: Provider abstraction (`_shared/notification-provider.ts`) and `send-order-notification` use `dev_capture` until HTTPS `EMAIL_PROVIDER_ENDPOINT` / `MESSAGING_PROVIDER_ENDPOINT` and API secrets are supplied.
- **Background Schedulers**: External cron calls to `payment-reconcile` and `process-expiry-alerts` with 32+ char bearer secrets.

## 3. Business / Compliance Sign-Off & Advanced Enhancements
- **GST & Legal Review**: Tax categories, HSN mappings, GSTIN settings, 7-day return policy, and generated GST invoices require review and sign-off by a qualified CA/accountant before live billing.
- **Legacy Unbatched Inventory**: Any pre-existing unbatched stock must be physically counted and reconciled via `opening_batch` / `admin_stock_count`.
- **Dependency Upgrades**: Schedule tested major upgrades for `react-router-dom` (`6 -> 7`), `zod` (`3 -> 4`), and `vitest` (`3 -> 5`) flagged by `npm audit`.
- **Additional Future Enhancements**: Delivery proof photo/OTP capture, seasonal ML demand forecasting beyond the 28-day COD baseline, automated near-expiry promo triggers, staff MFA enforcement in Supabase Auth, and production load/penetration testing.
