begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select plan(22);
insert into auth.users(id,email,raw_user_meta_data) values('a9000000-0000-4000-8000-000000000001','qa-a@example.invalid','{}'),('a9000000-0000-4000-8000-000000000002','qa-b@example.invalid','{}');
insert into public.categories(id,name,slug) values('b9000000-0000-4000-8000-000000000001','QA','qa-release');
insert into public.products(id,category_id,name,slug) values('c9000000-0000-4000-8000-000000000001','b9000000-0000-4000-8000-000000000001','QA rice','qa-release-rice');
insert into public.product_variants(id,product_id,sku,variant_name,unit,net_quantity,mrp_minor,selling_price_minor) values('d9000000-0000-4000-8000-000000000001','c9000000-0000-4000-8000-000000000001','QA-RELEASE','1 kg','kg',1,10000,8000);
insert into public.inventory(variant_id,quantity_on_hand,quantity_reserved) values('d9000000-0000-4000-8000-000000000001',5,2);
insert into public.delivery_slots(id,start_at,end_at,capacity,reserved_count) values('f9000000-0000-4000-8000-000000000001',now()+interval '100 days',now()+interval '100 days 1 hour',3,2);
insert into public.orders(id,customer_id,status,payment_status,payment_method,subtotal_minor,total_minor,delivery_slot_id,shipping_address_snapshot,checkout_idempotency_key) values
('e9000000-0000-4000-8000-000000000001','a9000000-0000-4000-8000-000000000001','confirmed','cod_due','cod',8000,8000,'f9000000-0000-4000-8000-000000000001','{}','qa-cod'),
('e9000000-0000-4000-8000-000000000002','a9000000-0000-4000-8000-000000000001','pending_payment','pending','razorpay',8000,8000,'f9000000-0000-4000-8000-000000000001','{}','qa-remote'),
('e9000000-0000-4000-8000-000000000003','a9000000-0000-4000-8000-000000000001','delivered','paid','cod',8000,8000,null,'{}','qa-delivered');
insert into public.order_items(id,order_id,variant_id,product_name_snapshot,sku_snapshot,unit_snapshot,quantity,unit_price_minor,line_total_minor) values
('aa900000-0000-4000-8000-000000000001','e9000000-0000-4000-8000-000000000001','d9000000-0000-4000-8000-000000000001','QA rice','QA-RELEASE','1 kg',1,8000,8000),
('aa900000-0000-4000-8000-000000000002','e9000000-0000-4000-8000-000000000002','d9000000-0000-4000-8000-000000000001','QA rice','QA-RELEASE','1 kg',1,8000,8000),
('aa900000-0000-4000-8000-000000000003','e9000000-0000-4000-8000-000000000003','d9000000-0000-4000-8000-000000000001','QA rice','QA-RELEASE','1 kg',1,8000,8000);
insert into private.checkout_control(order_id,request,expires_at,gateway_state) values('e9000000-0000-4000-8000-000000000001','{}',now()+interval '15 minutes','not_started'),('e9000000-0000-4000-8000-000000000002','{}',now()+interval '15 minutes','uncertain');
insert into public.payments(order_id,provider,amount_minor,idempotency_key) values('e9000000-0000-4000-8000-000000000001','cod',8000,'qa-cod'),('e9000000-0000-4000-8000-000000000002','razorpay',8000,'qa-remote');
insert into public.deliveries(order_id,status,dispatched_at,delivered_at) values('e9000000-0000-4000-8000-000000000001','unassigned',null,null),('e9000000-0000-4000-8000-000000000003','delivered',now()-interval '2 hours',now()-interval '1 hour');
select throws_ok($$select public.customer_cancel_order('a9000000-0000-4000-8000-000000000002','e9000000-0000-4000-8000-000000000001')$$,'42501',null,'foreign cancellation denied');
select throws_ok($$select public.customer_cancel_order('a9000000-0000-4000-8000-000000000001','e9000000-0000-4000-8000-000000000002')$$,'22023',null,'uncertain gateway cannot release stock');
select is(public.customer_cancel_order('a9000000-0000-4000-8000-000000000001','e9000000-0000-4000-8000-000000000001'),'cancelled','unpaid COD cancellation');
select is(public.customer_cancel_order('a9000000-0000-4000-8000-000000000001','e9000000-0000-4000-8000-000000000001'),'cancelled','retry returns cancelled');
select is((select quantity_reserved from public.inventory where variant_id='d9000000-0000-4000-8000-000000000001'),1,'release once');
select is((select quantity_on_hand from public.inventory where variant_id='d9000000-0000-4000-8000-000000000001'),5,'physical stock untouched');
select is((select reserved_count from public.delivery_slots where id='f9000000-0000-4000-8000-000000000001'),1,'slot released once');
select is((select status from public.payments where id=(select id from public.payments where order_id='e9000000-0000-4000-8000-000000000001')),'failed','no collection recorded');
select throws_ok($$select public.customer_request_return('a9000000-0000-4000-8000-000000000002','aa900000-0000-4000-8000-000000000003',1,'fixture')$$,'42501',null,'foreign return denied');
select throws_ok($$select public.customer_request_return('a9000000-0000-4000-8000-000000000001','aa900000-0000-4000-8000-000000000003',2,'fixture')$$,'22023',null,'excess return quantity denied');
select lives_ok($$select public.customer_request_return('a9000000-0000-4000-8000-000000000001','aa900000-0000-4000-8000-000000000003',1,'fixture')$$,'return intake');
select lives_ok($$select public.customer_request_return('a9000000-0000-4000-8000-000000000001','aa900000-0000-4000-8000-000000000003',1,'fixture')$$,'return retry');
select is((select count(*) from public.return_requests where order_id='e9000000-0000-4000-8000-000000000003'),1::bigint,'one return');
select throws_ok($$select public.customer_submit_review('a9000000-0000-4000-8000-000000000001','aa900000-0000-4000-8000-000000000001',5,'fixture')$$,'22023',null,'cancelled item not verified');
select lives_ok($$select public.customer_submit_review('a9000000-0000-4000-8000-000000000001','aa900000-0000-4000-8000-000000000003',5,'fixture')$$,'delivered item review');
select is((select is_published from public.reviews where order_item_id='aa900000-0000-4000-8000-000000000003'),false,'moderation required');
select throws_ok($$select public.admin_aftercare('a9000000-0000-4000-8000-000000000001','review','aa900000-0000-4000-8000-000000000003','publish',now())$$,'42501',null,'customer cannot moderate');
select is(public.edge_rate_allow('a9000000-0000-4000-8000-000000000001'),true,'first authenticated request allowed');
update private.edge_rate_limits set hits=120,bucket=date_trunc('minute',clock_timestamp())+interval '1 minute' where user_id='a9000000-0000-4000-8000-000000000001';
select is(public.edge_rate_allow('a9000000-0000-4000-8000-000000000001'),false,'request threshold enforced');
select is(has_function_privilege('authenticated','public.customer_cancel_order(uuid,uuid)','execute'),false,'direct cancellation denied');
select is(has_function_privilege('authenticated','public.admin_aftercare(uuid,text,uuid,text,timestamptz)','execute'),false,'direct moderation denied');
select is(has_function_privilege('anon','public.edge_rate_allow(uuid)','execute'),false,'anonymous rate ledger denied');
select * from finish();
rollback;
