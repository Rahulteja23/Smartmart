begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions,pg_catalog;
select plan(21);

insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data) values
 ('b1000000-0000-4000-8000-000000000001','comp-cust@example.invalid',now(),'{}'),
 ('b1000000-0000-4000-8000-000000000002','comp-admin@example.invalid',now(),'{}');
update public.user_roles set role_id=(select id from public.roles where name='superadmin') where user_id='b1000000-0000-4000-8000-000000000002';

select is(public.admin_upsert_tax_category('b1000000-0000-4000-8000-000000000002','gst_test_5','Test 5%','1006',500,true),'gst_test_5','admin can configure tax category');
select throws_ok($$select public.admin_upsert_tax_category('b1000000-0000-4000-8000-000000000001','gst_hack','Hack','1006',500,true)$$ ,'42501',null,'customer cannot upsert tax category');

select lives_ok($$select public.admin_bulk_import_catalog('b1000000-0000-4000-8000-000000000002','c1000000-0000-4000-8000-000000000001','[{"category_name":"Comp Cat","category_slug":"comp-cat","product_name":"Comp Rice","product_slug":"comp-rice","product_type":"packaged","sku":"COMP-RICE-1","variant_name":"1 kg","unit":"kg","net_quantity":1,"mrp_minor":12000,"selling_price_minor":10500,"purchase_cost_minor":8000,"tax_category":"gst_test_5","hsn_code":"1006","is_active":true}]'::jsonb)$$ ,'bulk import creates catalog records');
select throws_ok($$select public.admin_bulk_import_catalog('b1000000-0000-4000-8000-000000000002','c1000000-0000-4000-8000-000000000002','[{"category_name":"Comp Cat","category_slug":"comp-cat","product_name":"Comp Rice","product_slug":"comp-rice","product_type":"packaged","sku":"DUP-1","variant_name":"1 kg","unit":"kg","net_quantity":1,"mrp_minor":12000,"selling_price_minor":10500,"purchase_cost_minor":8000},{"category_name":"Comp Cat","category_slug":"comp-cat","product_name":"Comp Rice","product_slug":"comp-rice","product_type":"packaged","sku":"DUP-1","variant_name":"2 kg","unit":"kg","net_quantity":2,"mrp_minor":22000,"selling_price_minor":20500,"purchase_cost_minor":16000}]'::jsonb)$$ ,'22023',null,'bulk import rejects duplicate SKUs');

insert into public.inventory_batches(id,variant_id,batch_number,quantity_received,quantity_remaining,purchase_date,expiry_date)
select 'd1000000-0000-4000-8000-000000000001',id,'COMP-B1',10,10,current_date,current_date+90 from public.product_variants where sku='COMP-RICE-1';
update public.inventory set quantity_on_hand=10 where variant_id=(select id from public.product_variants where sku='COMP-RICE-1');

select is((public.admin_stock_count('b1000000-0000-4000-8000-000000000002','c1000000-0000-4000-8000-000000000003','d1000000-0000-4000-8000-000000000001',9,'Cycle count'))->>'delta','-1','stock count adjusts batch and on-hand delta');
select is((select quantity_on_hand from public.inventory where variant_id=(select id from public.product_variants where sku='COMP-RICE-1')),9,'inventory reflects physical count');

insert into public.delivery_slots(id,start_at,end_at,capacity,reserved_count,is_active) values('f1000000-0000-4000-8000-000000000001',now()+interval '2 days',now()+interval '2 days 1 hour',5,1,true);
insert into public.orders(id,customer_id,status,payment_status,payment_method,subtotal_minor,total_minor,delivery_slot_id,shipping_address_snapshot,checkout_idempotency_key) values
 ('e1000000-0000-4000-8000-000000000001','b1000000-0000-4000-8000-000000000001','delivered','paid','cod',10500,10500,null,'{"state":"Telangana"}'::jsonb,'comp-delivered'),
 ('e1000000-0000-4000-8000-000000000002','b1000000-0000-4000-8000-000000000001','confirmed','paid','mock',10500,10500,'f1000000-0000-4000-8000-000000000001','{"state":"Telangana"}'::jsonb,'comp-cancel');
insert into public.order_items(id,order_id,variant_id,product_name_snapshot,sku_snapshot,unit_snapshot,quantity,unit_price_minor,line_total_minor)
select 'a1000000-0000-4000-8000-000000000001','e1000000-0000-4000-8000-000000000001',id,'Comp Rice','COMP-RICE-1','1 kg',1,10500,10500 from public.product_variants where sku='COMP-RICE-1';
insert into public.order_items(id,order_id,variant_id,product_name_snapshot,sku_snapshot,unit_snapshot,quantity,unit_price_minor,line_total_minor)
select 'a1000000-0000-4000-8000-000000000002','e1000000-0000-4000-8000-000000000002',id,'Comp Rice','COMP-RICE-1','1 kg',1,10500,10500 from public.product_variants where sku='COMP-RICE-1';
insert into public.order_batch_allocations(order_item_id,batch_id,quantity) values('a1000000-0000-4000-8000-000000000001','d1000000-0000-4000-8000-000000000001',1);
update public.inventory_batches set quantity_remaining=8 where id='d1000000-0000-4000-8000-000000000001';
update public.inventory set quantity_on_hand=8,quantity_reserved=1 where variant_id=(select id from public.product_variants where sku='COMP-RICE-1');
insert into public.payments(id,order_id,provider,provider_payment_id,amount_minor,status,idempotency_key,verified_at) values
 ('p1000000-0000-4000-8000-000000000001','e1000000-0000-4000-8000-000000000001','cod','cod-e1',10500,'paid','comp-p1',now()),
 ('p1000000-0000-4000-8000-000000000002','e1000000-0000-4000-8000-000000000002','mock','mock_payment_e2',10500,'paid','comp-p2',now());
insert into private.checkout_control(order_id,request,expires_at,reservation_state,gateway_state) values
 ('e1000000-0000-4000-8000-000000000001','{}',now()+interval '1 hour','consumed','linked'),
 ('e1000000-0000-4000-8000-000000000002','{}',now()+interval '1 hour','held','linked');
insert into public.deliveries(order_id,status,dispatched_at,delivered_at) values
 ('e1000000-0000-4000-8000-000000000001','delivered',now()-interval '2 hours',now()-interval '1 hour'),
 ('e1000000-0000-4000-8000-000000000002','unassigned',null,null);

select is((public.generate_gst_invoice('b1000000-0000-4000-8000-000000000001','e1000000-0000-4000-8000-000000000001'))->>'tax_minor','500','GST 5% inclusive backs out 500 paise on 10500');
select is((public.generate_gst_invoice('b1000000-0000-4000-8000-000000000001','e1000000-0000-4000-8000-000000000001'))->>'invoice_number',(select invoice_number from public.invoices where order_id='e1000000-0000-4000-8000-000000000001'),'GST invoice generation is idempotent');

insert into public.return_requests(id,order_id,order_item_id,quantity,reason,status) values('r1000000-0000-4000-8000-000000000001','e1000000-0000-4000-8000-000000000001','a1000000-0000-4000-8000-000000000001',1,'Extra pack','approved');
select is((public.admin_process_return('b1000000-0000-4000-8000-000000000002','c1000000-0000-4000-8000-000000000004','r1000000-0000-4000-8000-000000000001','receive'))->>'status','received','return physical receipt recorded');
select throws_ok($$select public.admin_process_return('b1000000-0000-4000-8000-000000000002','c1000000-0000-4000-8000-000000000005','r1000000-0000-4000-8000-000000000001','inspect','opened_damaged',1,5000,'Damaged')$$,'22023',null,'damaged items cannot be restocked');
select is((public.admin_process_return('b1000000-0000-4000-8000-000000000002','c1000000-0000-4000-8000-000000000006','r1000000-0000-4000-8000-000000000001','inspect','unopened_resellable',1,10500,'Sealed pack intact'))->>'restocked','1','unopened return restocks 1 unit');
select is((select quantity_on_hand from public.inventory where variant_id=(select id from public.product_variants where sku='COMP-RICE-1')),9,'inventory on-hand restored after inspection');
select is((select payment_status from public.orders where id='e1000000-0000-4000-8000-000000000001'),'refunded','COD return refund updates payment status');

select is((public.admin_cancel_paid_order('b1000000-0000-4000-8000-000000000002','c1000000-0000-4000-8000-000000000007','e1000000-0000-4000-8000-000000000002','Out of stock adjustment'))->>'status','cancelled','admin pre-pack paid cancellation releases stock');
select is((select quantity_reserved from public.inventory where variant_id=(select id from public.product_variants where sku='COMP-RICE-1')),0,'reserved stock released on paid cancellation');
select is((select reserved_count from public.delivery_slots where id='f1000000-0000-4000-8000-000000000001'),0,'delivery slot released on paid cancellation');

insert into public.loyalty_accounts(customer_id,balance_points) values('b1000000-0000-4000-8000-000000000001',25);
select is((public.customer_redeem_loyalty('b1000000-0000-4000-8000-000000000001','c1000000-0000-4000-8000-000000000008',10))->>'remaining_balance','15','customer can redeem points for voucher');
select throws_ok($$select public.customer_redeem_loyalty('b1000000-0000-4000-8000-000000000001','c1000000-0000-4000-8000-000000000009',50)$$ ,'22023',null,'cannot redeem more points than balance');

select is((public.admin_bi_report('b1000000-0000-4000-8000-000000000002',30))->>'orders_cancelled','1','BI report returns real cancelled order count');
select is(has_function_privilege('authenticated','public.admin_process_return(uuid,uuid,uuid,text,text,integer,bigint,text)','execute'),false,'authenticated role denied direct admin return RPC');
select is(has_function_privilege('authenticated','public.customer_redeem_loyalty(uuid,uuid,integer)','execute'),false,'authenticated role denied direct loyalty redemption RPC');

select * from finish();
rollback;
