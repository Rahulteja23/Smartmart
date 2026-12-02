import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
const read = (name) => readFileSync(new URL(`../${name}`, import.meta.url), 'utf8');
test('required architecture and configuration files exist', () => {
  for (const name of ['src/main.tsx','src/app/app.tsx','src/layouts/customer-layout.tsx','src/layouts/staff-layout.tsx','src/lib/supabase.ts','supabase/config.toml','supabase/seed.sql','docs/ARCHITECTURE.md','components.json','PROJECT_STATUS.md']) assert.ok(existsSync(new URL(`../${name}`, import.meta.url)), name);
});
test('specified core dependencies declared', () => {
  const {dependencies,devDependencies} = JSON.parse(read('package.json'));
  for (const name of ['react','react-router-dom','@supabase/supabase-js','@tanstack/react-query','react-hook-form','zod','recharts','lucide-react']) assert.ok(dependencies[name],name);
  for (const name of ['vite','typescript','tailwindcss','supabase','vitest']) assert.ok(devDependencies[name],name);
});
test('browser environment example contains public fields only', () => {
  assert.deepEqual(read('.env.example').split('\n').filter(x=>x.startsWith('VITE_')).map(x=>x.split('=')[0]), ['VITE_SUPABASE_URL','VITE_SUPABASE_ANON_KEY','VITE_ENABLE_PWA']);
  assert.doesNotMatch(read('src/lib/supabase.ts'), /SERVICE_ROLE|RAZORPAY_KEY_SECRET/);
});
test('staff routes require authorization and retain operational placeholders', () => {
  const routes = read('src/app/app.tsx');
  assert.match(routes, /path="employee"/); assert.match(routes,/path="admin"/);
  assert.ok(routes.includes('<RequirePortal portal="employee"/>')); 
  assert.ok(routes.includes('<RequirePortal portal="superadmin"/>')); assert.ok(routes.includes('<ProtectedUnavailable/>'));
});
