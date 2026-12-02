import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const read=p=>readFileSync(new URL('../'+p,import.meta.url),'utf8');
const schema=read('supabase/migrations/202612010001_schema.sql');
const auth=read('supabase/migrations/202612010002_authorization.sql');
const storage=read('supabase/migrations/202612010003_storage.sql');
const tables=[...schema.matchAll(/create table public\.(\w+)/g)].map(m=>m[1]);
test('43 declared tables are explicitly in RLS/revoke migration scope',()=>{
 assert.equal(tables.length,43);assert.equal(new Set(tables).size,43);
 const scope=schema.match(/tablename in \(([^\n]+)\) loop/)[1];
 for(const t of tables)assert.ok(scope.includes(`'${t}'`),t);
 assert.match(schema,/enable row level security/);assert.match(schema,/revoke all on public\.%I from public, anon, authenticated/);
});
test('eight roles and protected customer signup',()=>{
 for(const r of ['customer','employee','store_manager','inventory_staff','order_staff','delivery_staff','cashier_support','superadmin'])assert.match(auth,new RegExp(`\\('${r}'`));
 const trigger=auth.split('create function private.handle_new_user()')[1].split('create trigger')[0];
 assert.match(trigger,/where name='customer'/);assert.doesNotMatch(trigger,/raw_user_meta_data->>'role'/);
});
test('security definer functions have empty search paths',()=>{
 const defs=[...auth.matchAll(/create function[^\n]+/g)].map(m=>m[0]);assert.ok(defs.length>=10);
 for(const def of defs)assert.match(def,/security definer set search_path=''/);
});
test('no browser write grants for protected operational tables',()=>{
 const grants=auth.split('\n').filter(s=>/^grant /i.test(s));
 const protectedTables=['orders','order_items','inventory','stock_movements','payments','payment_events','refunds','roles','user_roles','role_permissions','permissions','audit_logs','loyalty_accounts'];
 for(const g of grants.filter(g=>/\b(insert|update|delete|all)\b/i.test(g.split(/\bon\b/i)[0]))) for(const t of protectedTables)assert.doesNotMatch(g,new RegExp(`public\\.${t}\\b`));
 assert.doesNotMatch(grants.join('\n'),/purchase_cost_minor|unit_cost_minor/);
});
test('private storage buckets and no client upload policy',()=>{
 for(const bucket of ['product-images','invoices','delivery-proofs'])assert.ok(storage.includes(`('${bucket}','${bucket}',false`));
 assert.doesNotMatch(storage,/for (insert|update|delete|all)\b/i);
});
test('pgTAP plan matches authored assertions',()=>{
 const sql=read('supabase/tests/authorization.test.sql');const n=Number(sql.match(/select plan\((\d+)\)/)[1]);
 assert.equal([...sql.matchAll(/^select (is|throws_ok|lives_ok)\(/gm)].length,n);assert.ok(n>=40);assert.match(sql,/rollback;/);
});
