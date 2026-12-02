-- Run using supabase test db on a disposable local database. Everything rolls back.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select plan(47);
-- Actual API roles and auth.uid() are used. Fixtures are not permanent seed accounts.
insert into auth.users(id,email,raw_user_meta_data) values
 ('a0000000-0000-4000-8000-000000000001','phase2-a@example.invalid','{"full_name":"A","role":"superadmin"}'),
 ('a0000000-0000-4000-8000-000000000002','phase2-b@example.invalid','{}'),
 ('a0000000-0000-4000-8000-000000000003','phase2-inventory@example.invalid','{}'),
 ('a0000000-0000-4000-8000-000000000004','phase2-delivery@example.invalid','{}'),
 ('a0000000-0000-4000-8000-000000000005','phase2-manager@example.invalid','{}'),
 ('a0000000-0000-4000-8000-000000000006','phase2-admin@example.invalid','{}'),
 ('a0000000-0000-4000-8000-000000000007','phase2-suspended@example.invalid','{}');
update public.user_roles ur set role_id=r.id from public.roles r where (ur.user_id,r.name) in (
 ('a0000000-0000-4000-8000-000000000003'::uuid,'inventory_staff'),('a0000000-0000-4000-8000-000000000004'::uuid,'delivery_staff'),('a0000000-0000-4000-8000-000000000005'::uuid,'store_manager'),('a0000000-0000-4000-8000-000000000006'::uuid,'superadmin'),('a0000000-0000-4000-8000-000000000007'::uuid,'inventory_staff'));
insert into public.employee_profiles(user_id,employee_code,department,job_title,employment_status) values
 ('a0000000-0000-4000-8000-000000000003','TEST-I','Test','Inventory','active'),('a0000000-0000-4000-8000-000000000004','TEST-D','Test','Delivery','active'),('a0000000-0000-4000-8000-000000000005','TEST-M','Test','Manager','active'),('a0000000-0000-4000-8000-000000000007','TEST-S','Test','Inventory','suspended');
insert into public.categories(id,name,slug,is_active) values ('b0000000-0000-4000-8000-000000000001','Test','test-auth-category',true),('b0000000-0000-4000-8000-000000000002','Hidden','test-auth-hidden',false);
insert into public.products(id,category_id,name,slug,is_active) values ('c0000000-0000-4000-8000-000000000001','b0000000-0000-4000-8000-000000000001','Test','test-auth-product',true),('c0000000-0000-4000-8000-000000000002','b0000000-0000-4000-8000-000000000002','Hidden','test-auth-hidden-product',true);
insert into public.product_variants(id,product_id,sku,variant_name,unit,net_quantity,mrp_minor,selling_price_minor,purchase_cost_minor,is_active) values ('d0000000-0000-4000-8000-000000000001','c0000000-0000-4000-8000-000000000001','TEST-1','1 kg','kg',1,10000,9000,5000,true),('d0000000-0000-4000-8000-000000000002','c0000000-0000-4000-8000-000000000002','TEST-2','1 kg','kg',1,10000,9000,5000,true);
insert into public.inventory(variant_id,quantity_on_hand) values ('d0000000-0000-4000-8000-000000000001',5);
insert into public.carts(id,customer_id) values ('e0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-000000000001'),('e0000000-0000-4000-8000-000000000002','a0000000-0000-4000-8000-000000000002');
insert into public.customer_addresses(id,customer_id,recipient_name,phone,address_line_1,city,state,postcode) values ('f0000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-000000000002','B','000','Test','Test','Test','500001');
insert into public.orders(id,customer_id,status,payment_method,subtotal_minor,total_minor,shipping_address_snapshot,checkout_idempotency_key) values
 ('11000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-000000000001','confirmed','cod',9000,9000,'{}','test-a'),
 ('11000000-0000-4000-8000-000000000002','a0000000-0000-4000-8000-000000000002','confirmed','cod',9000,9000,'{}','test-b');
insert into public.deliveries(order_id,assigned_employee_id,status) values ('11000000-0000-4000-8000-000000000001','a0000000-0000-4000-8000-000000000004','assigned');
insert into public.payments(order_id,provider,amount_minor,idempotency_key) values ('11000000-0000-4000-8000-000000000001','mock',9000,'test-payment');
insert into public.audit_logs(action,entity_type) values ('test','test');
-- Anonymous catalog checks.
set local role anon;
select is((select count(*) from public.products where slug='test-auth-product'),1::bigint,'anonymous can see published product');
select is((select count(*) from public.product_variants where sku='TEST-2'),0::bigint,'hidden parent hides variant');
select throws_ok($$select purchase_cost_minor from public.product_variants$$,'42501',null,'anonymous cannot read purchase costs');
select throws_ok($$select * from public.profiles$$,'42501',null,'anonymous cannot read profiles');
select throws_ok($$select public.current_access()$$,'42501',null,'anonymous cannot execute access RPC');
reset role;
-- Customer A: metadata cannot promote them.
set local role authenticated;
do $$ begin perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000001',true); perform set_config('request.jwt.claims','{"sub":"a0000000-0000-4000-8000-000000000001","role":"authenticated"}',true); end $$;
select is(public.current_access()->>'role','customer','signup metadata cannot grant admin');
select is((select count(*) from public.profiles),1::bigint,'customer sees own profile only');
select is((select count(*) from public.orders),1::bigint,'customer sees own order only');
select is((select count(*) from public.customer_addresses),0::bigint,'customer cannot read another address');
select is((select count(*) from public.carts),1::bigint,'customer sees own cart only');
select is((select count(*) from public.inventory),0::bigint,'customer cannot read inventory');
select is((select count(*) from public.payments),0::bigint,'customer cannot read raw payments');
select is((select count(*) from public.audit_logs),0::bigint,'customer cannot read audit');
select lives_ok($$update public.profiles set full_name='Updated' where id=auth.uid()$$,'customer can update safe profile fields');
select throws_ok($$update public.profiles set is_active=false where id=auth.uid()$$,'42501',null,'customer cannot change activation');
select throws_ok($$update public.user_roles set role_id=gen_random_uuid() where user_id=auth.uid()$$,'42501',null,'customer cannot assign role');
select throws_ok($$insert into public.cart_items(cart_id,variant_id,quantity) values ('e0000000-0000-4000-8000-000000000002','d0000000-0000-4000-8000-000000000001',1)$$,'42501',null,'customer cannot write another cart');
select throws_ok($$select public.storefront_cart_change('d0000000-0000-4000-8000-000000000002',1,'add')$$,'22023',null,'customer cannot add unpublished variant');
select lives_ok($$select public.storefront_cart_change('d0000000-0000-4000-8000-000000000001',2,'set')$$,'customer can add to own active cart via stock-aware RPC');
select throws_ok($$update public.orders set total_minor=0$$,'42501',null,'customer cannot modify order total');
select throws_ok($$update public.payments set status='paid'$$,'42501',null,'customer cannot set payment status');
select throws_ok($$insert into public.loyalty_accounts(customer_id,balance_points) values(auth.uid(),1000)$$,'42501',null,'customer cannot award loyalty');
select is(public.has_permission('roles.manage'),false,'customer cannot manage roles');
reset role;
set local role authenticated;
do $$ begin perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000002',true); perform set_config('request.jwt.claims','{"sub":"a0000000-0000-4000-8000-000000000002","role":"authenticated"}',true); end $$;
select is((select count(*) from public.cart_items),0::bigint,'second customer cannot see first cart items');
reset role;
-- Inventory staff.
set local role authenticated;
do $$ begin perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000003',true); perform set_config('request.jwt.claims','{"sub":"a0000000-0000-4000-8000-000000000003","role":"authenticated"}',true); end $$;
select is(public.current_access()->>'portal','employee','inventory staff can enter employee portal');
select is(public.has_permission('inventory.adjust'),true,'inventory staff has adjustment permission');
select is(public.has_permission('orders.pick'),false,'inventory staff cannot pick orders');
select is((select count(*) from public.inventory where variant_id='d0000000-0000-4000-8000-000000000001'),1::bigint,'inventory staff sees stock');
select is((select count(*) from public.orders),0::bigint,'inventory staff cannot see order queue');
select throws_ok($$update public.inventory set quantity_on_hand=999$$,'42501',null,'even inventory staff must use future server command');
reset role;
-- Assigned delivery visibility.
set local role authenticated;
do $$ begin perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000004',true); perform set_config('request.jwt.claims','{"sub":"a0000000-0000-4000-8000-000000000004","role":"authenticated"}',true); end $$;
select is((select count(*) from public.orders),1::bigint,'delivery staff only sees assigned order');
select is((select count(*) from public.orders where id='11000000-0000-4000-8000-000000000002'),0::bigint,'delivery staff cannot see unassigned order');
select is(public.has_permission('delivery.assign'),false,'delivery employee cannot assign own deliveries');
reset role;
set local role authenticated;
do $$ begin perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000005',true); perform set_config('request.jwt.claims','{"sub":"a0000000-0000-4000-8000-000000000005","role":"authenticated"}',true); end $$;
select is(public.has_permission('employees.manage_limited'),true,'manager has bounded staff management');
select is(public.has_permission('roles.manage'),false,'manager cannot escalate roles');
select is(public.has_permission('settings.manage'),false,'manager cannot change security settings');
select throws_ok($$update public.user_roles set role_id=gen_random_uuid()$$,'42501',null,'manager cannot change roles directly');
reset role;
set local role authenticated;
do $$ begin perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000006',true); perform set_config('request.jwt.claims','{"sub":"a0000000-0000-4000-8000-000000000006","role":"authenticated"}',true); end $$;
select is(public.current_access()->>'portal','superadmin','provisioned admin can enter admin portal');
select is(public.has_permission('roles.manage'),true,'admin has role-management permission');
select is((select count(*) from public.orders),2::bigint,'admin can read all fixture orders');
select throws_ok($$delete from public.audit_logs$$,'42501',null,'admin browser cannot delete audit history');
reset role;
set local role authenticated;
do $$ begin perform set_config('request.jwt.claim.sub','a0000000-0000-4000-8000-000000000007',true); perform set_config('request.jwt.claims','{"sub":"a0000000-0000-4000-8000-000000000007","role":"authenticated"}',true); end $$;
select is(public.current_access(),null::jsonb,'suspended staff has no effective access');
select is(public.has_permission('inventory.adjust'),false,'suspended employee cannot use permission');
reset role;
-- Database invariants independent of API grants.
select throws_ok($$update public.inventory set quantity_reserved=6 where variant_id='d0000000-0000-4000-8000-000000000001'$$,'23514',null,'stock cannot be over-reserved');
select throws_ok($$update public.orders set total_minor=1 where id='11000000-0000-4000-8000-000000000001'$$,'23514',null,'order totals must match arithmetic');
select throws_ok($$insert into public.payments(order_id,provider,amount_minor,idempotency_key) values ('11000000-0000-4000-8000-000000000001','mock',9000,'test-payment')$$,'23505',null,'duplicate payment idempotency key blocked');
select is((select count(*) from pg_class c where c.relnamespace='public'::regnamespace and c.relkind='r' and not c.relrowsecurity and c.relname in ('orders','payments','profiles','user_roles','inventory','cart_items','audit_logs')),0::bigint,'sensitive tables have RLS enabled');
select * from finish();
rollback;
