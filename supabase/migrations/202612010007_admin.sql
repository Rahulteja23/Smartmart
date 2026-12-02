-- Phase 6: explicit superadmin operations, no browser write grants.
create table private.admin_commands(actor_id uuid not null references public.profiles(id),request_key uuid not null,command text not null,payload jsonb not null,result jsonb not null,created_at timestamptz not null default now(),primary key(actor_id,request_key));
alter table private.admin_commands enable row level security;
revoke all on private.admin_commands from public,anon,authenticated;
create function private.admin_require(p_actor uuid) returns void language plpgsql security definer set search_path='' as $$ begin
 perform 1 from public.profiles where id=p_actor for share;
 perform 1 from public.user_roles where user_id=p_actor for share;
 if not exists(select 1 from public.profiles p join public.user_roles u on u.user_id=p.id join public.roles r on r.id=u.role_id where p.id=p_actor and p.is_active and r.name='superadmin') then raise exception 'Superadmin required' using errcode='42501'; end if;
end $$;
create function private.admin_integer(v jsonb,lo bigint,hi bigint) returns bigint language plpgsql immutable set search_path='' as $$ declare n bigint; begin
 if v is null or jsonb_typeof(v)<>'number' or v::text !~ '^[0-9]+$' then raise exception 'Invalid integer' using errcode='22023'; end if;
 n:=v::text::bigint; if n not between lo and hi then raise exception 'Integer outside allowed range' using errcode='22023'; end if; return n;
end $$;
create function private.admin_slug(v text) returns text language plpgsql immutable set search_path='' as $$ begin if v is null or v !~ '^[a-z0-9]+(-[a-z0-9]+)*$' or length(v)>100 then raise exception 'Invalid slug' using errcode='22023'; end if; return v; end $$;
create function private.admin_bool(v jsonb) returns boolean language plpgsql immutable set search_path='' as $$ begin if v is null or jsonb_typeof(v)<>'boolean' then raise exception 'Boolean required' using errcode='22023'; end if; return v::text::boolean; end $$;
create function public.admin_command(p_actor uuid,p_key uuid,p_command text,p_payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare old private.admin_commands%rowtype; x uuid; target uuid; roleid uuid; a bigint; b bigint; c bigint; active boolean; nm text; v_slug text; rec record; it jsonb; outval jsonb; begin
 perform private.admin_require(p_actor);
 if p_key is null or p_payload is null or jsonb_typeof(p_payload)<>'object' or length(p_payload::text)>12000 then raise exception 'Invalid command' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtextextended('admin:'||p_actor::text||':'||p_key::text,0));
 select * into old from private.admin_commands where actor_id=p_actor and request_key=p_key;
 if found then if old.command<>p_command or old.payload<>p_payload then raise exception 'Retry key payload mismatch' using errcode='22023'; end if; return old.result; end if;
 x:=nullif(p_payload->>'id','')::uuid;
 case p_command
 when 'category' then
  nm:=private.staff_note(p_payload->>'name',120);v_slug:=private.admin_slug(p_payload->>'slug');active:=private.admin_bool(p_payload->'active');
  if x is null then insert into public.categories(name,slug,description,is_active) values(nm,v_slug,left(p_payload->>'description',1000),active) returning id into x; else update public.categories set name=nm,slug=v_slug,description=left(p_payload->>'description',1000),is_active=active where id=x; if not found then raise exception 'Category not found'; end if; end if;
 when 'brand' then
  nm:=private.staff_note(p_payload->>'name',120);v_slug:=private.admin_slug(p_payload->>'slug');active:=private.admin_bool(p_payload->'active');
  if x is null then insert into public.brands(name,slug,is_active) values(nm,v_slug,active) returning id into x; else update public.brands set name=nm,slug=v_slug,is_active=active where id=x; if not found then raise exception 'Brand not found'; end if; end if;
 when 'product' then
  nm:=private.staff_note(p_payload->>'name',160);v_slug:=private.admin_slug(p_payload->>'slug');active:=private.admin_bool(p_payload->'active');target:=(p_payload->>'category_id')::uuid;
  if p_payload->>'product_type' is null or p_payload->>'product_type' not in ('packaged','fresh','weighted','other') then raise exception 'Invalid product type'; end if;
  if x is null then insert into public.products(name,slug,category_id,brand_id,description,product_type,is_active,is_featured) values(nm,v_slug,target,nullif(p_payload->>'brand_id','')::uuid,left(p_payload->>'description',4000),p_payload->>'product_type',active,private.admin_bool(p_payload->'featured')) returning id into x;
  else update public.products set name=nm,slug=v_slug,category_id=target,brand_id=nullif(p_payload->>'brand_id','')::uuid,description=left(p_payload->>'description',4000),product_type=p_payload->>'product_type',is_active=active,is_featured=private.admin_bool(p_payload->'featured') where id=x; if not found then raise exception 'Product not found'; end if; end if;
 when 'variant' then
  a:=private.admin_integer(p_payload->'mrp_minor',0,100000000); b:=private.admin_integer(p_payload->'selling_price_minor',0,a); c:=private.admin_integer(p_payload->'purchase_cost_minor',0,100000000);
  nm:=private.staff_note(p_payload->>'sku',80); active:=private.admin_bool(p_payload->'active'); target:=(p_payload->>'product_id')::uuid;
  if x is null then insert into public.product_variants(product_id,sku,barcode,variant_name,unit,net_quantity,mrp_minor,selling_price_minor,purchase_cost_minor,is_active) values(target,nm,nullif(left(p_payload->>'barcode',80),''),private.staff_note(p_payload->>'variant_name',100),private.staff_note(p_payload->>'unit',40),private.admin_integer(p_payload->'net_quantity',1,100000),a,b,c,active) returning id into x; insert into public.inventory(variant_id) values(x);
  else -- Never change SKU identity, unit or parent of an existing stock/order record.
   update public.product_variants set mrp_minor=a,selling_price_minor=b,purchase_cost_minor=c,is_active=active where id=x and product_id=target and sku=nm; if not found then raise exception 'Variant identity mismatch'; end if; end if;
 when 'pricing' then
  a:=private.admin_integer(p_payload->'mrp_minor',0,100000000);b:=private.admin_integer(p_payload->'selling_price_minor',0,a);c:=private.admin_integer(p_payload->'purchase_cost_minor',0,100000000);
  update public.product_variants set mrp_minor=a,selling_price_minor=b,purchase_cost_minor=c where id=x; if not found then raise exception 'Variant not found'; end if;
 when 'product_image' then
  target:=(p_payload->>'product_id')::uuid; nm:=private.staff_note(p_payload->>'storage_path',500);
  if not exists(select 1 from storage.objects where bucket_id='product-images' and name=nm) then raise exception 'Upload image to product-images first' using errcode='22023';end if;
  perform 1 from public.products where id=target for update;if not found then raise exception 'Product not found';end if;
  active:=private.admin_bool(p_payload->'primary');if active then update public.product_images set is_primary=false where product_id=target;end if;
  insert into public.product_images(product_id,storage_path,alt_text,is_primary) values(target,nm,left(coalesce(p_payload->>'alt_text',''),200),active) on conflict(product_id,storage_path) do update set alt_text=excluded.alt_text,is_primary=excluded.is_primary returning id into x;
 when 'reorder' then
  update public.inventory set reorder_level=private.admin_integer(p_payload->'reorder_level',0,1000000) where variant_id=x; if not found then raise exception 'Inventory not found'; end if;
 when 'supplier' then
  nm:=private.staff_note(p_payload->>'name',160);active:=private.admin_bool(p_payload->'active');
  if x is null then insert into public.suppliers(name,contact_person,phone,email,address,gstin,is_active) values(nm,left(p_payload->>'contact_person',120),left(p_payload->>'phone',20),left(p_payload->>'email',254),left(p_payload->>'address',500),left(p_payload->>'gstin',15),active) returning id into x;
  else update public.suppliers set name=nm,contact_person=left(p_payload->>'contact_person',120),phone=left(p_payload->>'phone',20),email=left(p_payload->>'email',254),address=left(p_payload->>'address',500),gstin=left(p_payload->>'gstin',15),is_active=active where id=x; if not found then raise exception 'Supplier not found'; end if; end if;
 when 'purchase_order' then
  target:=(p_payload->>'supplier_id')::uuid; if not exists(select 1 from public.suppliers where id=target and is_active) then raise exception 'Active supplier required'; end if;
  if jsonb_typeof(p_payload->'items') is distinct from 'array' or jsonb_array_length(p_payload->'items') not between 1 and 50 then raise exception 'Purchase order requires 1–50 items'; end if;
  x:=gen_random_uuid(); insert into public.purchase_orders(id,supplier_id,purchase_order_number,status,expected_delivery_date,created_by) values(x,target,'PO-'||x::text,'draft',nullif(p_payload->>'expected_delivery_date','')::date,p_actor);
  for it in select value from jsonb_array_elements(p_payload->'items') loop insert into public.purchase_order_items(purchase_order_id,variant_id,quantity_ordered,unit_cost_minor) values(x,(it->>'variant_id')::uuid,private.admin_integer(it->'quantity',1,1000000),private.admin_integer(it->'cost_minor',0,100000000)); end loop;
 when 'purchase_status' then
  perform 1 from public.purchase_orders where id=x for update;
  update public.purchase_orders set status=p_payload->>'status' where id=x and ((status='draft' and p_payload->>'status' in ('ordered','cancelled')) or (status='ordered' and p_payload->>'status'='cancelled' and not exists(select 1 from public.purchase_order_items where purchase_order_id=x and quantity_received>0))); if not found then raise exception 'Invalid purchase order transition' using errcode='22023'; end if;
 when 'employee_provision','employee_role' then
  if x is null or x=p_actor then raise exception 'Invalid staff target'; end if;
  perform pg_advisory_xact_lock(hashtextextended('smartmart-cart:'||x::text,0));
  select id into roleid from public.roles where portal='employee' and name=p_payload->>'role'; if not found then raise exception 'Employee role required' using errcode='42501'; end if;
  perform 1 from public.profiles where id=x and is_active for update; if not found then raise exception 'Active account required'; end if;
  perform 1 from public.user_roles where user_id=x for update;
  if p_command='employee_provision' then
   if not exists(select 1 from auth.users where id=x and email_confirmed_at is not null) or not exists(select 1 from public.user_roles u join public.roles r on r.id=u.role_id where u.user_id=x and r.name='customer') or exists(select 1 from public.orders where customer_id=x) or exists(select 1 from public.carts where customer_id=x) or exists(select 1 from public.customer_addresses where customer_id=x) or exists(select 1 from public.support_tickets where customer_id=x) or exists(select 1 from public.wishlists where customer_id=x) then raise exception 'Dedicated confirmed unused customer account required' using errcode='22023'; end if;
   insert into public.employee_profiles(user_id,employee_code,department,job_title) values(x,private.staff_note(p_payload->>'employee_code',40),private.staff_note(p_payload->>'department',100),private.staff_note(p_payload->>'role',100));
  else if exists(select 1 from public.deliveries where assigned_employee_id=x and status in ('assigned','dispatched','failed')) or exists(select 1 from public.support_tickets where assigned_employee_id=x and status in ('open','in_progress')) then raise exception 'Reassign outstanding work first' using errcode='22023'; end if; if not exists(select 1 from public.user_roles u join public.roles r on r.id=u.role_id join public.employee_profiles e on e.user_id=u.user_id where u.user_id=x and r.portal='employee' and e.employment_status<>'terminated') then raise exception 'Employee required' using errcode='42501'; end if; update public.employee_profiles set job_title=p_payload->>'role' where user_id=x; end if;
  update public.user_roles set role_id=roleid,assigned_by=p_actor,created_at=now() where user_id=x;
 when 'employee_status' then
  perform 1 from public.profiles where id=x for update; perform 1 from public.user_roles where user_id=x for update;
  if p_payload->>'status' not in ('active','suspended','terminated') or not exists(select 1 from public.user_roles u join public.roles r on r.id=u.role_id where u.user_id=x and r.portal='employee') then raise exception 'Invalid employee status'; end if;
  if exists(select 1 from public.deliveries where assigned_employee_id=x and status in ('assigned','dispatched','failed')) or exists(select 1 from public.support_tickets where assigned_employee_id=x and status in ('open','in_progress')) then raise exception 'Reassign outstanding work first' using errcode='22023'; end if;
  update public.employee_profiles set employment_status=p_payload->>'status' where user_id=x and employment_status<>'terminated'; if not found then raise exception 'Employee not found or terminated'; end if;
 when 'customer_status' then
  active:=private.admin_bool(p_payload->'active'); perform pg_advisory_xact_lock(hashtextextended('smartmart-cart:'||x::text,0)); perform 1 from public.profiles where id=x for update; perform 1 from public.user_roles where user_id=x for update;
  if not exists(select 1 from public.user_roles u join public.roles r on r.id=u.role_id where u.user_id=x and r.name='customer') then raise exception 'Customer required'; end if;
  if not active and exists(select 1 from public.orders where customer_id=x and status in ('pending_payment','confirmed','picking','packed','dispatched')) then raise exception 'Resolve active orders first' using errcode='22023'; end if;
  update public.profiles set is_active=active where id=x;
 when 'coupon' then
  nm:=upper(private.staff_note(p_payload->>'code',64)); if nm !~ '^[A-Z0-9_-]+$' or p_payload->>'discount_type' not in ('fixed','percentage') then raise exception 'Invalid coupon'; end if;
  a:=private.admin_integer(p_payload->'discount_value',1,case when p_payload->>'discount_type'='percentage' then 10000 else 100000000 end); b:=private.admin_integer(p_payload->'minimum_order_minor',0,100000000); active:=private.admin_bool(p_payload->'active');
  if x is null then insert into public.coupons(code,discount_type,discount_value,minimum_order_minor,maximum_discount_minor,usage_limit,per_customer_limit,starts_at,ends_at,is_active) values(nm,p_payload->>'discount_type',a,b,case when p_payload->'maximum_discount_minor' is null or p_payload->'maximum_discount_minor'='null' then null else private.admin_integer(p_payload->'maximum_discount_minor',0,100000000) end,private.admin_integer(p_payload->'usage_limit',1,1000000),private.admin_integer(p_payload->'per_customer_limit',1,1000000),(p_payload->>'starts_at')::timestamptz,(p_payload->>'ends_at')::timestamptz,active) returning id into x;
  else -- Existing coupon terms remain immutable; create a new code for new terms.
   update public.coupons set is_active=active where id=x and code=nm; if not found then raise exception 'Coupon not found'; end if; end if;
 when 'delivery_area' then
  nm:=p_payload->>'postcode'; if nm is null or nm !~ '^[1-9][0-9]{5}$' then raise exception 'Invalid PIN code'; end if;
  insert into public.delivery_service_areas(postcode,fee_minor,is_active) values(nm,private.admin_integer(p_payload->'fee_minor',0,10000000),private.admin_bool(p_payload->'active')) on conflict(postcode) do update set fee_minor=excluded.fee_minor,is_active=excluded.is_active;
 when 'delivery_slot' then
  a:=private.admin_integer(p_payload->'capacity',1,100000); active:=private.admin_bool(p_payload->'active');
  if x is null then if (p_payload->>'start_at')::timestamptz<=now() then raise exception 'Future slot required'; end if; insert into public.delivery_slots(start_at,end_at,capacity,is_active) values((p_payload->>'start_at')::timestamptz,(p_payload->>'end_at')::timestamptz,a,active) returning id into x;
  else update public.delivery_slots set capacity=a,is_active=active where id=x and reserved_count<=a; if not found then raise exception 'Capacity cannot be below reservations' using errcode='22023'; end if; end if;
 when 'store_setting' then
  nm:=p_payload->>'key'; if nm is null or nm not in ('store.name','store.contact','store.address','store.hours','store.tax_note') then raise exception 'Unsupported setting'; end if;
  insert into public.application_settings(key,value,updated_by) values(nm,to_jsonb(private.staff_note(p_payload->>'value',500)),p_actor) on conflict(key) do update set value=excluded.value,updated_by=p_actor,updated_at=now();
 else raise exception 'Unsupported admin command' using errcode='22023'; end case;
 outval:=jsonb_build_object('id',x,'command',p_command);
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(p_actor,'admin.'||p_command,'admin_operation',coalesce(x::text,nm),jsonb_build_object('request_key',p_key));
 insert into private.admin_commands values(p_actor,p_key,p_command,p_payload,outval,now());return outval;
end $$;
revoke all on function public.admin_command(uuid,uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.admin_command(uuid,uuid,text,jsonb) to service_role;
-- Fixed read projections; bounded pages and stable ordering. No arbitrary table or column input.
create function public.admin_records(p_actor uuid,p_kind text,p_page integer default 0) returns jsonb language plpgsql security definer set search_path='' as $$ declare result jsonb; begin
 perform private.admin_require(p_actor); if p_page is null or p_page not between 0 and 10000 then raise exception 'Invalid page'; end if;
 case p_kind
 when 'categories' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.categories order by name,id limit 50 offset p_page*50) t;
 when 'brands' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.brands order by name,id limit 50 offset p_page*50) t;
 when 'products' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.products order by name,id limit 50 offset p_page*50) t;
 when 'product-images' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.product_images order by product_id,sort_order,id limit 50 offset p_page*50) t;
 when 'variants' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.product_variants order by sku,id limit 50 offset p_page*50) t;
 when 'inventory' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select i.*,v.sku,v.variant_name from public.inventory i join public.product_variants v on v.id=i.variant_id order by v.sku,i.id limit 50 offset p_page*50) t;
 when 'batches' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.inventory_batches order by expiry_date nulls last,id limit 50 offset p_page*50) t;
 when 'movements' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.stock_movements order by created_at desc,id limit 50 offset p_page*50) t;
 when 'suppliers' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.suppliers order by name,id limit 50 offset p_page*50) t;
 when 'purchase-orders' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.purchase_orders order by created_at desc,id limit 50 offset p_page*50) t;
 when 'purchase-items' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.purchase_order_items order by purchase_order_id,id limit 50 offset p_page*50) t;
 when 'employees' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select e.*,p.full_name,r.name as role from public.employee_profiles e join public.profiles p on p.id=e.user_id join public.user_roles u on u.user_id=e.user_id join public.roles r on r.id=u.role_id order by e.employee_code,e.user_id limit 50 offset p_page*50) t;
 when 'customers' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select p.id,p.full_name,p.phone,p.is_active,p.created_at from public.profiles p join public.user_roles u on u.user_id=p.id join public.roles r on r.id=u.role_id where r.name='customer' order by p.created_at desc,p.id limit 50 offset p_page*50) t;
 when 'roles' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.roles order by name,id limit 50 offset p_page*50) t;
 when 'permissions' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select r.name as role,p.permission_key,p.description from public.role_permissions rp join public.roles r on r.id=rp.role_id join public.permissions p on p.id=rp.permission_id order by r.name,p.permission_key limit 50 offset p_page*50) t;
 when 'orders' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select id,order_number,customer_id,status,payment_status,payment_method,total_minor,created_at from public.orders order by created_at desc,id limit 50 offset p_page*50) t;
 when 'order-items' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.order_items order by order_id,id limit 50 offset p_page*50) t;
 when 'deliveries' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select id,order_id,assigned_employee_id,status,dispatched_at,delivered_at from public.deliveries order by id limit 50 offset p_page*50) t;
 when 'payments' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.payments order by created_at desc,id limit 50 offset p_page*50) t;
 when 'reconciliation' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select o.id,o.order_number,o.payment_status,p.provider,p.provider_order_id,c.gateway_state,c.reservation_state,c.review_required,c.expires_at from public.orders o join private.checkout_control c on c.order_id=o.id join public.payments p on p.order_id=o.id where c.review_required or o.status='pending_payment' order by c.review_required desc,c.expires_at,o.id limit 50 offset p_page*50) t;
 when 'refunds' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.refunds order by created_at desc,id limit 50 offset p_page*50) t;
 when 'invoices' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select id,order_id,invoice_number,invoice_date,total_minor,tax_minor from public.invoices order by invoice_date desc,id limit 50 offset p_page*50) t;
 when 'coupons' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.coupons order by code,id limit 50 offset p_page*50) t;
 when 'delivery-areas' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.delivery_service_areas order by postcode limit 50 offset p_page*50) t;
 when 'delivery-slots' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.delivery_slots order by start_at desc,id limit 50 offset p_page*50) t;
 when 'support' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select id,customer_id,subject,status,assigned_employee_id,created_at from public.support_tickets order by created_at desc,id limit 50 offset p_page*50) t;
 when 'loyalty' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select * from public.loyalty_accounts order by created_at desc,id limit 50 offset p_page*50) t;
 when 'audit-logs' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select id,actor_id,action,entity_type,entity_id,created_at from public.audit_logs order by created_at desc,id limit 50 offset p_page*50) t;
 when 'settings' then select coalesce(jsonb_agg(to_jsonb(t)),'[]'::jsonb) into result from (select key,value,updated_at from public.application_settings where key in ('store.name','store.contact','store.address','store.hours','store.tax_note') order by key limit 50 offset p_page*50) t;
 else raise exception 'Unsupported report' using errcode='22023'; end case; return result; end $$;
create function public.admin_analytics(p_actor uuid,p_days integer default 30) returns jsonb language plpgsql security definer set search_path='' as $$ declare since timestamptz; result jsonb; begin
 perform private.admin_require(p_actor);if p_days is null or p_days not between 1 and 366 then raise exception 'Invalid reporting period';end if;
 since:=((private.staff_today()-p_days+1)::timestamp at time zone 'Asia/Kolkata');
 select jsonb_build_object('days',p_days,'orders',(select count(*) from public.orders where created_at>=since),'delivered',(select count(*) from public.orders where created_at>=since and status='delivered'),'low_stock',(select count(*) from public.inventory where quantity_on_hand-quantity_reserved<=reorder_level),'review',(select count(*) from private.checkout_control where review_required),'cod_collected_minor',(select coalesce(sum(amount_minor),0) from public.payments where provider='cod' and verified_at>=since and status in ('paid','partially_refunded','refunded')),'test_captures_minor',(select coalesce(sum(amount_minor),0) from public.payments where provider in ('mock','razorpay') and verified_at>=since and status in ('paid','partially_refunded','refunded')),'test_refunds_minor',(select coalesce(sum(r.amount_minor),0) from public.refunds r join public.payments p on p.id=r.payment_id where r.status='succeeded' and p.provider in ('mock','razorpay') and r.updated_at>=since),'daily',(select coalesce(jsonb_agg(to_jsonb(d) order by d.day),'[]'::jsonb) from (select (created_at at time zone 'Asia/Kolkata')::date as day,count(*) as orders,count(*) filter(where status='delivered') as delivered from public.orders where created_at>=since group by 1) d)) into result;
 return result;end $$;
create function public.admin_reconcile_info(p_actor uuid,p_order uuid) returns jsonb language plpgsql security definer set search_path='' as $$ declare p public.payments%rowtype;begin
 perform private.admin_require(p_actor);select * into p from public.payments where order_id=p_order and provider='razorpay';if not found or p.provider_order_id is null then raise exception 'Linked Razorpay order required' using errcode='22023';end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id) values(p_actor,'admin.reconcile','order',p_order::text);return jsonb_build_object('provider_order_id',p.provider_order_id,'amount_minor',p.amount_minor);end $$;
-- Refunds reserve refundable balance before contacting the gateway. Only delivered, verified test payments.
create function public.admin_refund_begin(p_actor uuid,p_payment uuid,p_key uuid,p_amount bigint,p_reason text) returns jsonb language plpgsql security definer set search_path='' as $$ declare p public.payments%rowtype;o public.orders%rowtype;r public.refunds%rowtype;used bigint;begin
 perform private.admin_require(p_actor);p_reason:=private.staff_note(p_reason,500);if p_key is null or p_amount is null or p_amount<=0 then raise exception 'Invalid refund amount';end if;
 select * into p from public.payments where id=p_payment;if not found then raise exception 'Payment not found';end if;
 select * into o from public.orders where id=p.order_id for update;perform 1 from private.checkout_control where order_id=o.id for update;
 select * into p from public.payments where id=p_payment for update;
 select * into r from public.refunds where payment_id=p_payment and idempotency_key=p_key::text;
 if found then if r.amount_minor<>p_amount or r.reason<>p_reason then raise exception 'Refund retry mismatch' using errcode='22023';end if;
 else
 if o.status<>'delivered' or p.status not in ('paid','partially_refunded') or p.provider not in ('mock','razorpay') or p.provider_payment_id is null or p.verified_at is null or p.amount_minor<>o.total_minor or o.payment_method<>p.provider or not exists(select 1 from private.checkout_control where order_id=o.id and reservation_state='consumed' and not review_required) then raise exception 'Payment not eligible for automated test refund' using errcode='22023';end if;
 select coalesce(sum(amount_minor),0) into used from public.refunds where payment_id=p_payment and status in ('requested','processing','succeeded');if used+p_amount>p.amount_minor then raise exception 'Refund exceeds remaining amount' using errcode='22023';end if;
 insert into public.refunds(payment_id,order_id,idempotency_key,amount_minor,status,reason,requested_by) values(p.id,o.id,p_key::text,p_amount,'processing',p_reason,p_actor) returning * into r;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id) values(p_actor,'admin.refund_requested','refund',r.id::text);
 end if;
 return jsonb_build_object('id',r.id,'status',r.status,'amount_minor',r.amount_minor,'provider',p.provider,'provider_payment_id',p.provider_payment_id,'provider_refund_id',r.provider_refund_id);end $$;
create function public.admin_refund_finish(p_actor uuid,p_refund uuid,p_ref text,p_payment_ref text,p_amount bigint,p_status text) returns text language plpgsql security definer set search_path='' as $$ declare r public.refunds%rowtype;p public.payments%rowtype;total bigint;begin
 -- service-only, supplied only after independently checked provider response; actor was checked before network request.
 select * into r from public.refunds where id=p_refund;if not found then raise exception 'Refund not found';end if;
 perform 1 from public.orders where id=r.order_id for update;perform 1 from private.checkout_control where order_id=r.order_id for update;
 select * into p from public.payments where id=r.payment_id for update;select * into r from public.refunds where id=p_refund for update;
 if p_ref is null or p_payment_ref is distinct from p.provider_payment_id or p_amount is distinct from r.amount_minor or p_status is null or p_status not in ('processing','succeeded','failed') or (r.provider_refund_id is not null and r.provider_refund_id<>p_ref) then raise exception 'Refund evidence mismatch';end if;
 if r.status in ('succeeded','failed','rejected') then return r.status;end if;
 update public.refunds set provider_refund_id=p_ref,status=p_status where id=r.id;
 if p_status='succeeded' then select coalesce(sum(amount_minor),0) into total from public.refunds where payment_id=p.id and status='succeeded';if total>p.amount_minor then raise exception 'Refund invariant violated';end if;
 update public.payments set status=case when total=p.amount_minor then 'refunded' else 'partially_refunded' end where id=p.id;
 update public.orders set payment_status=case when total=p.amount_minor then 'refunded' else 'partially_refunded' end where id=r.order_id;end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(p_actor,'admin.refund_evidence','refund',r.id::text,jsonb_build_object('status',p_status));return p_status;end $$;
revoke all on function public.admin_records(uuid,text,integer),public.admin_analytics(uuid,integer),public.admin_reconcile_info(uuid,uuid),public.admin_refund_begin(uuid,uuid,uuid,bigint,text),public.admin_refund_finish(uuid,uuid,text,text,bigint,text) from public,anon,authenticated;
grant execute on function public.admin_records(uuid,text,integer),public.admin_analytics(uuid,integer),public.admin_reconcile_info(uuid,uuid),public.admin_refund_begin(uuid,uuid,uuid,bigint,text),public.admin_refund_finish(uuid,uuid,text,text,bigint,text) to service_role;
revoke all on function private.admin_require(uuid),private.admin_integer(jsonb,bigint,bigint),private.admin_slug(text),private.admin_bool(jsonb) from public,anon,authenticated;

-- Preserve terminal refunded payment state on delayed capture events.
create or replace function public.checkout_payment_event(p_provider text,p_ref text,p_payment text,p_event text,p_kind text,p_amount bigint,p_currency text) returns text language plpgsql security definer set search_path='' as $$
declare p public.payments%rowtype; o public.orders%rowtype; ctl private.checkout_control%rowtype; eid uuid; begin
 if p_provider is null or p_provider not in ('mock','razorpay') or p_kind is null or p_kind not in ('captured','failed','authorized') or nullif(p_event,'') is null or nullif(p_payment,'') is null then raise exception 'Invalid payment event'; end if;
 select * into p from public.payments where provider=p_provider and provider_order_id=p_ref;
 if not found then raise exception 'Unknown gateway order'; end if;
 select * into o from public.orders where id=p.order_id for update;
 select * into ctl from private.checkout_control where order_id=o.id for update;
 if not found then raise exception 'Unknown checkout'; end if;
 select pay.* into p from public.payments pay where pay.id=p.id for update;
 if p.amount_minor is distinct from p_amount or o.total_minor is distinct from p_amount or p_currency is distinct from 'INR' or o.payment_method<>p_provider then raise exception 'Payment amount or currency mismatch'; end if;
 insert into public.payment_events(payment_id,provider,provider_event_id,event_type,verification_status) values(p.id,p_provider,p_event,p_kind,'verified') on conflict(provider,provider_event_id) do nothing returning id into eid;
 if eid is null then return 'duplicate'; end if;
 if p.status in ('paid','partially_refunded','refunded') then
  if p_kind='captured' and p.provider_payment_id is distinct from p_payment then update private.checkout_control set review_required=true where order_id=o.id; insert into public.audit_logs(action,entity_type,entity_id,metadata) values('payment.additional_capture','order',o.id::text,jsonb_build_object('provider_payment_id',p_payment)); return 'manual_review'; end if;
  return 'already_paid';
 end if;
 if p_kind='captured' then
  if o.status<>'pending_payment' or ctl.reservation_state<>'held' or exists(select 1 from public.delivery_slots where id=o.delivery_slot_id and start_at<=now()) then update private.checkout_control set review_required=true where order_id=o.id; insert into public.audit_logs(action,entity_type,entity_id,metadata) values('payment.late_capture','order',o.id::text,jsonb_build_object('provider_payment_id',p_payment)); return 'manual_review'; end if;
  update public.payments set status='paid',provider_payment_id=p_payment,verified_at=now() where id=p.id;
  update public.orders set status='confirmed',payment_status='paid',placed_at=now() where id=o.id;
  insert into public.order_status_events(order_id,previous_status,new_status,note) values(o.id,'pending_payment','confirmed',case when p_provider='mock' then 'Simulated development payment' else 'Verified Razorpay test capture' end);
  insert into public.notifications(user_id,type,title,body) values(o.customer_id,'order','Order confirmed',case when p_provider='mock' then 'Simulated payment only; no money was transferred.' else 'Razorpay test payment verified; no real money transferred.' end);
  return 'confirmed';
 end if;
 if p_provider='mock' and p_kind='failed' then perform private.checkout_release(o.id,'Simulated payment declined'); return 'failed'; end if;
 return 'pending';
end $$;
create function private.admin_assignment_guard() returns trigger language plpgsql security definer set search_path='' as $$ begin
 if new.assigned_employee_id is not null then
  if tg_op='UPDATE' then if new.assigned_employee_id is not distinct from old.assigned_employee_id then return new;end if;end if;
  perform 1 from public.profiles where id=new.assigned_employee_id for share;
  perform 1 from public.user_roles where user_id=new.assigned_employee_id for share;
  perform 1 from public.employee_profiles where user_id=new.assigned_employee_id for share;
  if not private.staff_allowed(new.assigned_employee_id,case when tg_table_name='deliveries' then 'delivery.assigned' else 'support.assigned' end) then raise exception 'Assignee no longer eligible' using errcode='22023';end if;
 end if;return new;end $$;
create trigger admin_delivery_assignment_guard before insert or update of assigned_employee_id on public.deliveries for each row execute function private.admin_assignment_guard();
create trigger admin_support_assignment_guard before insert or update of assigned_employee_id on public.support_tickets for each row execute function private.admin_assignment_guard();
revoke all on function private.admin_assignment_guard() from public,anon,authenticated;
-- Availability for tracked stock excludes expired batches and blocks unreconciled totals.
-- Legacy inventory with no batch records remains compatible with Phases 1–5; reconcile before production.
create function private.admin_sellable(p_variant uuid,p_on_hand integer,p_reserved integer) returns integer language sql stable security definer set search_path='' as $$
 select case when count(*)=0 then greatest(0,coalesce(p_on_hand,0)-coalesce(p_reserved,0)) when sum(quantity_remaining)<>p_on_hand then 0 else greatest(0,coalesce(sum(quantity_remaining) filter(where expiry_date is null or expiry_date>=private.staff_today()),0)-p_reserved)::integer end from public.inventory_batches where variant_id=p_variant;
$$;
revoke all on function private.admin_sellable(uuid,integer,integer) from public,anon,authenticated;

create or replace function public.storefront_catalog(
 p_query text default '', p_category text default null, p_brand uuid default null,
 p_min bigint default null, p_max bigint default null, p_in_stock boolean default false,
 p_deals boolean default false, p_featured boolean default false, p_slug text default null,
 p_variants uuid[] default null, p_sort text default 'name', p_limit integer default 24, p_offset integer default 0
) returns table(variant_id uuid, product_id uuid, slug text, name text, description text, category_name text, category_slug text,
 brand_name text, variant_name text, unit text, mrp_minor bigint, selling_price_minor bigint, available_quantity integer,
 image_path text, image_alt text, total_count bigint)
 language sql stable security definer set search_path='' as $$
 with recursive category_tree(id) as (
   select c.id from public.categories c where c.slug=p_category and c.is_active
   union select c.id from public.categories c join category_tree t on t.id=c.parent_id where c.is_active
 ), catalog as (
 select v.id as vid,p.id as pid,p.slug,p.name,p.description,c.name as category_name,c.slug as category_slug,b.name as brand_name,
 v.variant_name,v.unit,v.mrp_minor,v.selling_price_minor,private.admin_sellable(v.id,i.quantity_on_hand,i.quantity_reserved) as available,
 img.storage_path,img.alt_text,p.created_at
 from public.product_variants v join public.products p on p.id=v.product_id join public.categories c on c.id=p.category_id
 left join public.brands b on b.id=p.brand_id left join public.inventory i on i.variant_id=v.id
 left join lateral (select pi.storage_path,pi.alt_text from public.product_images pi where pi.product_id=p.id order by pi.is_primary desc,pi.sort_order,pi.id limit 1) img on true
 where private.published_variant(v.id)
 and (p_category is null or c.id in (select id from category_tree))
 and (p_brand is null or p.brand_id=p_brand)
 and (p_min is null or v.selling_price_minor>=p_min) and (p_max is null or v.selling_price_minor<=p_max)
 and (not coalesce(p_in_stock,false) or private.admin_sellable(v.id,i.quantity_on_hand,i.quantity_reserved)>0)
 and (not coalesce(p_deals,false) or v.selling_price_minor<v.mrp_minor)
 and (not coalesce(p_featured,false) or p.is_featured)
 and (p_slug is null or p.slug=p_slug) and (p_variants is null or v.id=any(p_variants))
 and (coalesce(trim(p_query),'')='' or strpos(lower(concat_ws(' ',p.name,p.description,b.name,c.name,v.variant_name,v.sku)),lower(left(trim(p_query),120)))>0
 or exists(select 1 from public.product_tags t where t.product_id=p.id and strpos(lower(t.tag),lower(left(trim(p_query),120)))>0))
 ) select a.vid,a.pid,a.slug,a.name,a.description,a.category_name,a.category_slug,a.brand_name,a.variant_name,a.unit,a.mrp_minor,a.selling_price_minor,a.available,a.storage_path,a.alt_text,count(*) over()
 from catalog a order by
 case when p_sort='price_asc' then a.selling_price_minor end asc,
 case when p_sort='price_desc' then a.selling_price_minor end desc,
 case when p_sort='newest' then a.created_at end desc,
 lower(a.name),a.vid limit greatest(1,least(coalesce(p_limit,24),100)) offset greatest(0,least(coalesce(p_offset,0),100000));
$$;

create or replace function public.storefront_cart_change(p_variant uuid,p_quantity integer,p_mode text default 'set') returns integer
 language plpgsql security definer set search_path='' as $$
 declare uid uuid:=auth.uid(); cid uuid; old_quantity integer; wanted integer; available integer;
 begin
 if not private.is_customer_owner(uid) then raise exception 'Customer access required' using errcode='42501'; end if;
 if p_variant is null or p_quantity is null or p_quantity<0 or p_quantity>999 or p_mode is null or p_mode not in ('set','add') then raise exception 'Invalid cart quantity' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smartmart-cart:'||uid::text,0));
 if not private.is_customer_owner(uid) then raise exception 'Customer access required' using errcode='42501'; end if;
 select id into cid from public.carts where customer_id=uid and status='active' for update;
 if cid is null then
   if p_quantity=0 then return 0; end if;
   insert into public.carts(customer_id) values(uid) on conflict(customer_id) where status='active' do nothing;
   select id into cid from public.carts where customer_id=uid and status='active' for update;
 end if;
 select quantity into old_quantity from public.cart_items where cart_id=cid and variant_id=p_variant for update;
 wanted:=case when p_mode='add' then coalesce(old_quantity,0)+p_quantity else p_quantity end;
 if wanted=0 then delete from public.cart_items where cart_id=cid and variant_id=p_variant; return 0; end if;
 if not private.published_variant(p_variant) then raise exception 'Product is unavailable' using errcode='22023'; end if;
 select private.admin_sellable(p_variant,quantity_on_hand,quantity_reserved) into available from public.inventory where variant_id=p_variant;
 if wanted>999 or wanted>coalesce(available,0) then raise exception 'Requested quantity exceeds available stock' using errcode='22023'; end if;
 insert into public.cart_items(cart_id,variant_id,quantity) values(cid,p_variant,wanted)
 on conflict(cart_id,variant_id) do update set quantity=excluded.quantity;
 update public.carts set updated_at=now() where id=cid;
 return wanted;
 end;
$$;

create or replace function private.checkout_calculate(p_user uuid,p_address uuid,p_slot uuid,p_coupon text) returns jsonb
 language plpgsql security definer set search_path='' as $$
declare cid uuid; a public.customer_addresses%rowtype; s public.delivery_slots%rowtype; fee bigint; cp public.coupons%rowtype;
 r record; lines jsonb:='[]'; sub bigint:=0; disc bigint:=0; n integer; total bigint;
begin
 if not private.checkout_customer(p_user) then raise exception 'Customer access required' using errcode='42501'; end if;
 if p_address is null or p_slot is null or length(coalesce(p_coupon,''))>64 then raise exception 'Invalid checkout input' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smartmart-cart:'||p_user::text,0));
 select * into a from public.customer_addresses where id=p_address and customer_id=p_user for share;
 if not found then raise exception 'Address not found' using errcode='42501'; end if;
 if length(trim(a.recipient_name))=0 or length(trim(a.address_line_1))=0 or length(trim(a.city))=0 or length(trim(a.state))=0 or a.phone !~ '^\+?[0-9][0-9 ()-]{6,19}$' then raise exception 'Incomplete delivery address' using errcode='22023'; end if;
 select fee_minor into fee from public.delivery_service_areas where postcode=a.postcode and is_active for share;
 if not found then raise exception 'PIN code not serviceable' using errcode='22023'; end if;
 select id into cid from public.carts where customer_id=p_user and status='active' for update;
 select count(*) into n from public.cart_items where cart_id=cid;
 if n=0 or n>100 then raise exception 'Cart must contain 1 to 100 variants' using errcode='22023'; end if;
 select * into s from public.delivery_slots where id=p_slot for update;
 if not found or not s.is_active or s.start_at<=now() or s.reserved_count>=s.capacity then raise exception 'Delivery slot unavailable' using errcode='22023'; end if;
 if nullif(trim(p_coupon),'') is not null then
  select * into cp from public.coupons where code=upper(trim(p_coupon)) for update;
  if not found or not cp.is_active or now()<cp.starts_at or now()>=cp.ends_at then raise exception 'Coupon unavailable' using errcode='22023'; end if;
  if cp.usage_limit is not null and (select count(*) from public.coupon_redemptions where coupon_id=cp.id)>=cp.usage_limit then raise exception 'Coupon usage limit reached' using errcode='22023'; end if;
  if cp.per_customer_limit is not null and (select count(*) from public.coupon_redemptions where coupon_id=cp.id and customer_id=p_user)>=cp.per_customer_limit then raise exception 'Customer coupon limit reached' using errcode='22023'; end if;
 end if;
 perform 1 from public.brands b where b.id in (select p.brand_id from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id where ci.cart_id=cid) order by b.id for share;
 for r in select ci.quantity,v.id as variant_id,v.selling_price_minor,v.sku,v.unit,v.variant_name,p.name,p.product_type,i.quantity_on_hand,i.quantity_reserved
 from public.cart_items ci join public.product_variants v on v.id=ci.variant_id join public.products p on p.id=v.product_id
 join public.categories c on c.id=p.category_id join public.inventory i on i.variant_id=v.id
 where ci.cart_id=cid order by v.id for update of i for share of v,p,c
 loop
  if not private.published_variant(r.variant_id) or r.product_type='weighted' or r.quantity>private.admin_sellable(r.variant_id,r.quantity_on_hand,r.quantity_reserved) then raise exception 'Cart contains unavailable or unsupported items' using errcode='22023'; end if;
  if r.selling_price_minor>100000000 then raise exception 'Item price outside checkout limit' using errcode='22023'; end if;
  sub:=sub+r.quantity*r.selling_price_minor;
  lines:=lines||jsonb_build_array(jsonb_build_object('variant_id',r.variant_id,'quantity',r.quantity,'unit_price_minor',r.selling_price_minor,'name',r.name,'sku',r.sku,'unit',r.variant_name||' ('||r.unit||')'));
 end loop;
 if jsonb_array_length(lines)<>n then raise exception 'Cart contains unavailable items' using errcode='22023'; end if;
 if cp.id is not null then
  if sub<cp.minimum_order_minor then raise exception 'Coupon minimum not met' using errcode='22023'; end if;
  disc:=least(sub,case when cp.discount_type='fixed' then cp.discount_value else floor(sub::numeric*cp.discount_value/10000)::bigint end,coalesce(cp.maximum_discount_minor,sub));
 end if;
 total:=sub-disc+fee;
 if total>100000000 then raise exception 'Order exceeds checkout limit' using errcode='22023'; end if;
 return jsonb_build_object('cart_id',cid,'lines',lines,'address',to_jsonb(a)-'customer_id'-'latitude'-'longitude'-'is_default','slot_id',s.id,'slot_start',s.start_at,'slot_end',s.end_at,'coupon_id',cp.id,'subtotal_minor',sub,'discount_minor',disc,'tax_minor',0,'delivery_fee_minor',fee,'total_minor',total,'currency','INR');
end $$;
