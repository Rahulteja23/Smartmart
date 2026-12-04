# SmartMart Deployment Checklist

Status: **RELEASE CANDIDATE — NO-GO FOR PRODUCTION** until live Supabase/pgTAP/E2E gates pass under Docker/staging.

## 1. Development Environment
- [x] Node.js 22+ (`v22.23.5`) & npm (`11.7.0`) installed
- [x] Deno 2 (`2.9.8`) installed & `deno check --config supabase/functions/deno.json` passing across 29 functions
- [x] Playwright Chromium (`159.0.8154.6`) installed
- [x] `supabase/functions/.env` configured (development mock & COD only, Razorpay test disabled, AI disabled)
- [ ] Docker Desktop installed and running on Windows (`BLOCKED` — required for `supabase start`)
- [ ] `.env.local` populated with local `VITE_SUPABASE_URL` & `VITE_SUPABASE_ANON_KEY` from `npx supabase status`
- [ ] All 10 migrations (`0001`–`0010`) applied and pgTAP (`npm run test:db`) + `supabase db lint --local` executed

## 2. Staging Deployment (Vercel + Hosted Supabase)
- [ ] Create dedicated staging Supabase project (never reuse production DB)
- [ ] Run `supabase link --project-ref <staging-ref>` and verify `supabase db push --dry-run` followed by `supabase db push` (NO `--include-seed`)
- [ ] Verify all 10 migrations on both fresh DB and backup-restored DB
- [ ] Configure Auth Site URL, redirect allowlist (`/login`, `/reset-password`), email SMTP, rate limits, CAPTCHA, and staff MFA
- [ ] Configure Edge Secrets (`APP_ORIGINS`, `SMARTMART_ENV=staging`, `RECONCILE_JOB_SECRET` >=32 chars, `ADVANCED_JOB_SECRET` >=32 chars)
- [ ] Deploy Edge Functions (`npx supabase functions deploy`) and verify JWT settings in `supabase/config.toml`
- [ ] Configure Vercel project (`npm run build`, output `dist`, env `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, `VITE_ENABLE_PWA=false`)
- [ ] Validate `vercel.json` headers & switch `Content-Security-Policy-Report-Only` to enforced CSP after staging telemetry check
- [ ] Schedule external cron triggers (`payment-reconcile`, `process-expiry-alerts`) with bearer job secrets

## 3. Production Readiness Gates (Mandatory Before Live Traffic)
- [ ] Pass 100% of live pgTAP, `test:auth-api`, `test:checkout-api`, and `test:e2e:live` checks
- [ ] Reconcile any legacy unbatched inventory using physical counts (`admin_stock_count` / `opening_batch`)
- [ ] Review and approve store GSTIN, HSN codes, and GST slab mappings (`tax_categories`) with a qualified CA/accountant
- [ ] Resolve or formally accept tested upgrades for `npm audit` High/Critical advisories
- [ ] Configure external Email/SMS/WhatsApp HTTPS provider endpoints & API keys (or confirm `dev_capture` stays internal)
- [ ] Verify encrypted DB + Storage backup and run documented restore drill in isolated staging
- [ ] Independent security & load test sign-off
