# SmartMart Changelog

## v0.8.1-rc — Post-Phase-8 Verification, Completion & Hardening Candidate

### Added
- **Additive Database Migration (`supabase/migrations/202612010010_completion.sql`)**: Preserves migrations `0001`–`0009` byte-for-byte while introducing:
  - `tax_categories` & `product_variants.hsn_code` plus GST invoice breakdown columns on `invoices` (`private.invoice_number_seq`, `generate_gst_invoice`).
  - `return_inspections` & `admin_process_return` (inspection-gated restock of unopened/unexpired batches, COD refund accounting, `private.reverse_order_loyalty` clawback).
  - `admin_cancel_paid_order` & `admin_cancelled_refund_begin` for pre-pack paid cancellation and refund workflow.
  - `private.loyalty_redemptions` & `customer_redeem_loyalty` for atomic loyalty point redemption against configurable thresholds.
  - `notification_deliveries` audit/delivery ledger and extended operational RPCs (`admin_update_extended_setting`, `admin_bulk_import_catalog`, `admin_stock_count`, `admin_image_manage`, `admin_bi_report`, `admin_upsert_tax_category`).
- **Stage 10 Edge Functions & Shared Modules**:
  - `supabase/functions/_shared/notification-provider.ts` (`DevCaptureNotificationProvider`, `WebhookEmailProvider`, `WebhookMessagingProvider`).
  - `supabase/functions/_shared/completion-input.ts` (CSV bulk import, storage image bounds, return inspection validators).
  - Five new Deno Edge Functions: `admin-completion`, `admin-image-upload`, `generate-invoice`, `redeem-loyalty`, `send-order-notification`.
- **Stage 10 Frontend Modules & Dedicated Admin Routes**:
  - `src/services/completion.ts`, `src/pages/admin/completion.tsx` (`AdminBiPanel`, `AdminBulkImport`, `AdminStockCounts`, `AdminImageManager`, `AdminSettingsExtended`, `AdminOrderDetailPage`, `AdminEntityDetail`).
  - Dedicated lazy-loaded admin routes in `src/app/app.tsx` (`/admin/products/new`, `/admin/products/:id`, `/admin/purchase-orders/:id`, `/admin/customers/:id`, `/admin/employees/:id`, import/export, stock counts, extended tax/payment/integration settings).
  - GST invoice viewer & loyalty redemption controls in `src/pages/customer/account.tsx`; inspection details in `src/pages/customer/aftercare.tsx` & inspection workflow in `src/pages/admin/aftercare.tsx`.
  - Expanded EN / TE / HI localization dictionary and `profiles.preferred_language` sync hook in `src/features/advanced/language.tsx`.
- **Verification, Tooling & Deployment Deliverables**:
  - `package-lock.json` generated from real `npm install`.
  - `eslint.config.js`, `npm run lint`, and `supabase/functions/deno.json` (`nodeModulesDir: "none"`, `strict: true`).
  - `tests/completion.test.mjs` (`test:completion`) and `supabase/tests/completion.test.sql` (21 pgTAP assertions).
  - `Content-Security-Policy-Report-Only` header in `vercel.json`.
  - Execution & audit docs: `EXECUTION_PLAN.md`, `EXECUTION_CHECKLIST.md`, `BUG_TRACKER.md`, `SECURITY_AUDIT.md`, `TEST_RESULTS.md`, `DEPLOYMENT_CHECKLIST.md`, `REMAINING_REQUIREMENTS.md`, `FINAL_IMPLEMENTATION_REPORT.md`, and sanitized verification logs/screenshots in `docs/qa-evidence/`.

### Changed / Fixed
- Resolved Deno 2 `BufferSource` typing in `supabase/functions/_shared/payment-provider.ts` (`new Uint8Array(body)`).
- Resolved 90 ESLint errors across frontend source (`src/features/admin/csv.ts` safe character-code formula guard, unused imports across pages/services).
- Fixed TS2352 relation typing mismatch in `src/pages/customer/aftercare.tsx` with explicit runtime array/object normalizer (`toInspection`).
- Configured `React.lazy` + `Suspense` route splitting (`src/app/app.tsx`) and vendor `manualChunks` + `fileParallelism: false` (`vite.config.ts`), cutting initial bundle entry chunk from `1,132 kB` to `179.42 kB` (`gzip: 53.60 kB`) and preventing Windows Vitest jsdom startup contention timeouts.
- Updated `.github/workflows/qa.yml` to run `npm run lint` and `deno check --config supabase/functions/deno.json`.
- Expanded `e2e/public.spec.ts` to verify overflow guards, EN/HI/TE language switching, public portals, fail-closed protection, and screenshot capture.
