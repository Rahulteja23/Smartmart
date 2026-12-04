# SmartMart Bug & Blocker Tracker

## Resolved Bugs

### BUG-001 — Deno 2 Edge Function `deno check` fails on `BufferSource` & parent `package.json`
- **Status**: `PASSED` (Fixed & verified)
- **Severity**: High (Blocks Edge Function type verification & CI gate `deno check`)
- **Location**: `supabase/functions/_shared/payment-provider.ts`, `supabase/functions/deno.json`
- **Root Cause**:
  1. Deno 2.9.8 (TS 6.0.3) rejects `Uint8Array<ArrayBufferLike>` passed directly to `crypto.subtle.verify(..., body)` because Web Crypto `BufferSource` requires `ArrayBuffer` rather than `SharedArrayBuffer`.
  2. Running `deno check` from `smartmart/` without an isolated Deno config caused Deno to parse `smartmart/package.json` (`@supabase/supabase-js` `2.120.0`) and `tsconfig.app.json`, failing against `npm:@supabase/supabase-js@2.49.1`.
- **Fix & Evidence**:
  - Updated `validHmac` in `supabase/functions/_shared/payment-provider.ts` to pass `new Uint8Array(body)`.
  - Added `supabase/functions/deno.json` (`nodeModulesDir: "none"`, `strict: true`).
  - Verified all 29 Edge Function entrypoints (24 original + 5 Stage 10 functions) pass `deno check --config supabase/functions/deno.json` with exit code 0, and `npm run test:payments` passes 10/10.

### BUG-002 — Missing ESLint configuration and 90 lint errors across frontend source
- **Status**: `PASSED` (Fixed & verified)
- **Severity**: Medium (Stage 2 quality gate; dead imports and unsafe control-character regex lint error)
- **Location**: `eslint.config.js`, `package.json`, `src/app/app.tsx`, `src/pages/customer/shop.tsx`, `src/features/admin/csv.ts`, `src/features/advanced/language.tsx`, `src/services/admin.ts`, `src/services/aftercare.ts`, `src/pages/employee/*.tsx`
- **Fix & Evidence**:
  - Installed ESLint 10, `@eslint/js`, `typescript-eslint`, `eslint-plugin-react-hooks`, `eslint-plugin-react-refresh`.
  - Added `eslint.config.js` and `"lint": "eslint ."` script.
  - Removed 86 unused imports, replaced control-character regex in `src/features/admin/csv.ts` with equivalent `isFormulaRisk` character-code check, and documented intentional empty `catch` blocks.
  - `npm run lint` exits 0 (0 errors, 12 non-blocking `react-refresh` warnings on shared helper modules).

### BUG-003 — TypeScript TS2352 embedded relation cast mismatch in `src/pages/customer/aftercare.tsx`
- **Status**: `PASSED` (Fixed & verified)
- **Severity**: Medium (Stage 2/10 compilation blocker)
- **Root Cause**: Unsound `as` cast assumed PostgREST `return_inspections(...)` query always typed as single object rather than Supabase-inferred array/relation shape.
- **Fix & Evidence**: Replaced unsafe cast with explicit `toInspection()` runtime normalizer supporting both array and single-object payloads cleanly without `any`; `npm run typecheck` (`tsc -b --pretty false`) exits 0.

### BUG-004 — Parallel Vitest jsdom startup contention timeout on Windows (`tests/catalog-ui.test.tsx`)
- **Status**: `PASSED` (Fixed & verified)
- **Severity**: Medium (Flaky 5000ms test timeout under parallel 4-worker jsdom CPU load)
- **Root Cause**: Spinning up 4 simultaneous `jsdom` + Vite transform workers caused cold startup (`environment 337.70s` cumulative) to push the first React Testing Library test to `5871ms`.
- **Fix & Evidence**: Enabled `fileParallelism: false` in `vite.config.ts` alongside vendor `manualChunks`; `npm test` now completes in `15.00s` with all 4 files / 22 tests passing cleanly (`tests/catalog-ui.test.tsx` in `223ms`).

## Open / Active Findings & Blockers

### BLK-001 — Docker Desktop not installed on Windows host
- **Status**: `BLOCKED`
- **Severity**: Critical (Environment blocker)
- **Affected Tasks**: Stage 3 (`supabase start`, migrations, `test:db`, `db lint`), Stage 4 (`.env.local` `VITE_SUPABASE_ANON_KEY`), Stage 5–9 live DB/Auth checks, Stage 11 live DB checks, Stage 13 `test:e2e:live`, Stage 14 live DB query timing.
- **Evidence**: `docker --version` -> `CommandNotFoundException`; `C:\Program Files\Docker` absent; `winget list --id Docker.DockerDesktop` returned no installed package. WSL 2 (`Ubuntu`) is installed.
- **Action Required**: Install and start Docker Desktop on Windows (requires Administrator UAC elevation and starting the Docker engine), then rerun `npm run db:start`.

### BUG-003 — `npm audit --audit-level=high` reports 6 dependency advisories
- **Status**: `IN PROGRESS` (Tracked in `SECURITY_AUDIT.md`)
- **Severity**: High (Requires carefully tested major-version dependency review)
- **Details**: `@vitest/mocker`/`vitest`, `tinypool`, `react-router`/`react-router-dom`, and `zod` have advisories whose automated `npm audit fix --force` upgrades are breaking major versions (`vitest@5`, `react-router-dom@7`, `zod@4`).
