-- Local development only. Fictional catalog, no real business information or credentials.
insert into public.categories(id,name,slug,is_active) values
 ('10000000-0000-4000-8000-000000000001','Staples (demo)','demo-staples',true),
 ('10000000-0000-4000-8000-000000000002','Unpublished (demo)','demo-hidden',false);
insert into public.brands(id,name,slug,is_active) values ('20000000-0000-4000-8000-000000000001','SmartMart demo','smartmart-demo',true);
insert into public.products(id,category_id,brand_id,name,slug,description,is_active,is_featured) values
 ('30000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','Demo rice','demo-rice','Fictional development product',true,true),
 ('30000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000001','Demo hidden product','demo-hidden-product','Not for public browsing',true,false);
insert into public.product_variants(id,product_id,sku,variant_name,unit,net_quantity,mrp_minor,selling_price_minor,purchase_cost_minor,is_active) values
 ('40000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','DEMO-RICE-1','1 kg','kg',1,9000,8000,6000,true),
 ('40000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000002','DEMO-HIDDEN-1','1 kg','kg',1,9000,8000,6000,true);
insert into public.inventory(variant_id,quantity_on_hand,reorder_level) values ('40000000-0000-4000-8000-000000000001',50,10);

-- Phase 4 fictional local delivery and coupon fixtures. Never load into production.
insert into public.delivery_service_areas(postcode,fee_minor,is_active) values('999999',2500,true);
insert into public.delivery_slots(start_at,end_at,capacity,is_active)
 select date_trunc('day',now())+n*interval '1 day'+interval '4 hours',date_trunc('day',now())+n*interval '1 day'+interval '6 hours',10,true from generate_series(1,7) n;
insert into public.coupons(code,discount_type,discount_value,minimum_order_minor,maximum_discount_minor,usage_limit,per_customer_limit,starts_at,ends_at,is_active)
 values('DEMO10','percentage',1000,1000,10000,100,2,now()-interval '1 day',now()+interval '30 days',true);
-- Phase 5: fictional opening batch matches the original 50 demo rice units.
insert into public.inventory_batches(variant_id,batch_number,quantity_received,quantity_remaining,purchase_date,expiry_date)
values('40000000-0000-4000-8000-000000000001','DEMO-OPENING',50,50,current_date,current_date+180);
