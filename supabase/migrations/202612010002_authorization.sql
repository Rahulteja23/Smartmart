-- One effective role per account. Employee subroles are first-class roles under the employee portal.
insert into public.roles(name,portal,description) values
 ('customer','customer','Registered customer'),('employee','employee','Unassigned employee; no operational permissions'),
 ('store_manager','employee','Store manager'),('inventory_staff','employee','Inventory and receiving'),
 ('order_staff','employee','Order picking and packing'),('delivery_staff','employee','Assigned deliveries only'),
 ('cashier_support','employee','Assigned support and limited refund workflows'),('superadmin','superadmin','Store administrator');
insert into public.permissions(permission_key,description) values
 ('catalog.read_internal','Read unpublished catalog'),('catalog.manage','Manage catalog'),('catalog.edit_limited','Edit permitted catalog fields'),
 ('inventory.read','Read inventory'),('inventory.adjust','Adjust stock'),('inventory.receive','Receive stock'),('inventory.cost_read','Read purchase costs'),
 ('suppliers.read','Read suppliers and purchase orders'),('suppliers.manage','Manage suppliers and purchase orders'),
 ('orders.read','Read operational order queue'),('orders.read_all','Read every order'),('orders.pick','Pick orders'),('orders.pack','Pack orders'),
 ('delivery.read_all','Read delivery queue'),('delivery.assign','Assign deliveries'),('delivery.update','Update permitted deliveries'),('delivery.update_limited','Limited order-staff delivery actions'),('delivery.assigned','Read/update assigned deliveries only'),
 ('payments.read','Read payment records'),('refunds.manage','Manage eligible refunds'),('refunds.limited','Request permitted refunds'),
 ('reports.sales','Read sales reports'),('reports.inventory_limited','Limited inventory reports'),('reports.cashier_limited','Limited cashier reports'),
 ('customers.read','Read customer profiles'),('support.read_all','Read support queue'),('support.assigned','Read/update assigned tickets'),
 ('employees.read','Read employee records'),('employees.manage_limited','Manage permitted employee records without assigning privileges'),('employees.manage','Manage employee records'),
 ('roles.manage','Assign roles and permissions'),('settings.manage','Manage store settings'),('promotions.manage','Manage coupons'),
 ('loyalty.manage','Manage loyalty rules'),('audit.read','Read audit logs'),('reviews.manage','Moderate reviews');
-- Explicit matrix, not an editable metadata claim. Action permissions are consumed by future
-- validated server functions; granting a permission here does NOT grant direct table writes.
with matrix(role_name,permission_keys) as (values
 ('store_manager',array['catalog.read_internal','catalog.manage','inventory.read','inventory.adjust','inventory.receive','inventory.cost_read','suppliers.read','suppliers.manage','orders.read','orders.read_all','orders.pick','orders.pack','delivery.read_all','delivery.assign','delivery.update','payments.read','refunds.manage','reports.sales','customers.read','support.read_all','employees.read','employees.manage_limited']),
 ('inventory_staff',array['catalog.read_internal','catalog.edit_limited','inventory.read','inventory.adjust','inventory.receive','suppliers.read','reports.inventory_limited']),
 ('order_staff',array['orders.read','orders.pick','orders.pack','delivery.update_limited']),
 ('delivery_staff',array['delivery.assigned']),
 ('cashier_support',array['support.assigned','refunds.limited','reports.cashier_limited'])
)
insert into public.role_permissions(role_id,permission_id)
select r.id,p.id from matrix m join public.roles r on r.name=m.role_name join public.permissions p on p.permission_key=any(m.permission_keys);
insert into public.role_permissions(role_id,permission_id)
select r.id,p.id from public.roles r cross join public.permissions p where r.name='superadmin';

-- New public signups always receive customer privileges, regardless of user_metadata.
create function private.handle_new_user() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into public.profiles(id,full_name) values(new.id,left(coalesce(new.raw_user_meta_data->>'full_name',''),120));
 insert into public.user_roles(user_id,role_id) select new.id,id from public.roles where name='customer';
 return new;
end $$;
create trigger smartmart_new_user after insert on auth.users for each row execute function private.handle_new_user();
-- Backfill identities created during Phase 1 without overwriting existing assignments.
insert into public.profiles(id,full_name) select id,left(coalesce(raw_user_meta_data->>'full_name',''),120) from auth.users on conflict(id) do nothing;
insert into public.user_roles(user_id,role_id) select p.id,r.id from public.profiles p cross join public.roles r where r.name='customer' on conflict(user_id) do nothing;

-- Trusted role lookup checks the current database record on every request. No caller-supplied user ID.
create function private.effective_role() returns public.roles language sql stable security definer set search_path='' as $$
 select r.* from public.user_roles ur join public.roles r on r.id=ur.role_id join public.profiles p on p.id=ur.user_id
 left join public.employee_profiles e on e.user_id=p.id
 where ur.user_id=auth.uid() and p.is_active and (r.portal<>'employee' or e.employment_status='active')
$$;
create function private.is_portal(wanted text) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce((private.effective_role()).portal=wanted,false)
$$;
create function private.has_permission(wanted text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.role_permissions rp join public.permissions p on p.id=rp.permission_id where rp.role_id=(private.effective_role()).id and p.permission_key=wanted)
$$;
create function private.is_customer_owner(owner_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select coalesce(owner_id=auth.uid() and private.is_portal('customer'),false)
$$;
create function private.can_read_order(wanted uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.orders o where o.id=wanted and (
 private.is_customer_owner(o.customer_id) or private.has_permission('orders.read_all') or
 (private.has_permission('orders.read') and o.status in ('confirmed','picking','packed','dispatched','delivered')) or
 (private.has_permission('delivery.assigned') and exists(select 1 from public.deliveries d where d.order_id=o.id and d.assigned_employee_id=auth.uid() and d.status in ('assigned','dispatched','delivered','failed')))))
$$;
create function private.owns_order(wanted uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.orders o where o.id=wanted and private.is_customer_owner(o.customer_id))
$$;
create function private.owns_cart(wanted uuid, active_only boolean) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.carts c where c.id=wanted and private.is_customer_owner(c.customer_id) and (not active_only or c.status='active'))
$$;
create function private.owns_wishlist(wanted uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.wishlists w where w.id=wanted and private.is_customer_owner(w.customer_id))
$$;
create function private.published_product(wanted uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.products p join public.categories c on c.id=p.category_id left join public.brands b on b.id=p.brand_id
 where p.id=wanted and p.is_active and c.is_active and (p.brand_id is null or b.is_active))
$$;
create function private.published_variant(wanted uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.product_variants v where v.id=wanted and v.is_active and private.published_product(v.product_id))
$$;
create function private.is_employee_record(wanted uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.employee_profiles e where e.user_id=wanted)
$$;
create function private.is_customer_record(wanted uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.user_roles ur join public.roles r on r.id=ur.role_id where ur.user_id=wanted and r.portal='customer')
$$;
-- Public RPCs return only the current caller's access summary; no arbitrary user lookup.
create function public.current_access() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('userId',auth.uid(),'role',r.name,'portal',r.portal,'permissions',coalesce((select jsonb_agg(p.permission_key order by p.permission_key) from public.role_permissions rp join public.permissions p on p.id=rp.permission_id where rp.role_id=r.id),'[]'::jsonb))
 from private.effective_role() r where r.id is not null
$$;
create function public.has_permission(permission_key text) returns boolean language sql stable security definer set search_path='' as $$
 select private.has_permission(permission_key)
$$;
revoke all on function public.current_access(),public.has_permission(text) from public,anon,authenticated;
grant execute on function public.current_access(),public.has_permission(text) to authenticated;
revoke all on all functions in schema private from public,anon,authenticated;
grant usage on schema private to anon,authenticated;
-- Private schema is deliberately not exposed through PostgREST. Grant only policy predicates.
grant execute on function private.published_product(uuid),private.published_variant(uuid),private.has_permission(text) to anon,authenticated;
grant execute on function private.is_portal(text),private.is_customer_owner(uuid),private.can_read_order(uuid),private.owns_order(uuid),private.owns_cart(uuid,boolean),private.owns_wishlist(uuid),private.is_employee_record(uuid),private.is_customer_record(uuid) to authenticated;

-- Public catalog: inactive products never leak via child tables. No purchase cost in browser grants.
grant select on public.categories,public.brands,public.products,public.product_images,public.product_tags to anon,authenticated;
grant select(id,product_id,sku,barcode,variant_name,unit,net_quantity,mrp_minor,selling_price_minor,tax_category,is_active) on public.product_variants to anon,authenticated;
create policy category_read on public.categories for select to anon,authenticated using(is_active or private.has_permission('catalog.read_internal'));
create policy brand_read on public.brands for select to anon,authenticated using(is_active or private.has_permission('catalog.read_internal'));
create policy product_read on public.products for select to anon,authenticated using(private.published_product(id) or private.has_permission('catalog.read_internal'));
create policy variant_read on public.product_variants for select to anon,authenticated using(private.published_variant(id) or private.has_permission('catalog.read_internal'));
create policy image_read on public.product_images for select to anon,authenticated using(private.published_product(product_id) or private.has_permission('catalog.read_internal'));
create policy tag_read on public.product_tags for select to anon,authenticated using(private.published_product(product_id) or private.has_permission('catalog.read_internal'));
-- Explicit column grants prevent a customer changing account activation, IDs or role records.
grant select on public.profiles,public.employee_profiles to authenticated;
grant update(full_name,phone,avatar_path,preferred_language) on public.profiles to authenticated;
create policy profile_read on public.profiles for select to authenticated using((id=auth.uid() and (private.is_portal('customer') or private.is_portal('employee') or private.is_portal('superadmin'))) or (private.has_permission('employees.read') and private.is_employee_record(id)) or (private.has_permission('customers.read') and private.is_customer_record(id)));
create policy profile_update on public.profiles for update to authenticated using(id=auth.uid() and (private.is_portal('customer') or private.is_portal('employee') or private.is_portal('superadmin'))) with check(id=auth.uid());
create policy employee_read on public.employee_profiles for select to authenticated using((user_id=auth.uid() and private.is_portal('employee')) or private.has_permission('employees.read'));
-- Identity tables remain inaccessible directly to ordinary API clients. current_access() is the interface.
-- Customers may mutate only their own active carts, address book and wishlists.
grant select,delete on public.customer_addresses to authenticated;
grant insert(customer_id,label,recipient_name,phone,address_line_1,address_line_2,landmark,city,state,postcode,latitude,longitude,is_default),update(label,recipient_name,phone,address_line_1,address_line_2,landmark,city,state,postcode,latitude,longitude,is_default) on public.customer_addresses to authenticated;
create policy address_owner on public.customer_addresses for all to authenticated using(private.is_customer_owner(customer_id)) with check(private.is_customer_owner(customer_id));
grant select on public.carts to authenticated;
grant insert(customer_id) on public.carts to authenticated;
create policy cart_read on public.carts for select to authenticated using(private.is_customer_owner(customer_id));
create policy cart_create on public.carts for insert to authenticated with check(private.is_customer_owner(customer_id) and status='active');
grant select,delete on public.cart_items to authenticated;
grant insert(cart_id,variant_id,quantity),update(quantity) on public.cart_items to authenticated;
create policy cart_item_read on public.cart_items for select to authenticated using(private.owns_cart(cart_id,false));
create policy cart_item_add on public.cart_items for insert to authenticated with check(private.owns_cart(cart_id,true) and private.published_variant(variant_id));
create policy cart_item_change on public.cart_items for update to authenticated using(private.owns_cart(cart_id,true)) with check(private.owns_cart(cart_id,true) and private.published_variant(variant_id));
create policy cart_item_remove on public.cart_items for delete to authenticated using(private.owns_cart(cart_id,true));
grant select,delete on public.wishlists,public.wishlist_items to authenticated;
grant insert(customer_id,name),update(name) on public.wishlists to authenticated;
grant insert(wishlist_id,variant_id) on public.wishlist_items to authenticated;
create policy wishlist_owner on public.wishlists for all to authenticated using(private.is_customer_owner(customer_id)) with check(private.is_customer_owner(customer_id));
create policy wishlist_item_read on public.wishlist_items for select to authenticated using(private.owns_wishlist(wishlist_id));
create policy wishlist_item_add on public.wishlist_items for insert to authenticated with check(private.owns_wishlist(wishlist_id) and private.published_variant(variant_id));
create policy wishlist_item_remove on public.wishlist_items for delete to authenticated using(private.owns_wishlist(wishlist_id));
-- Operational data is read-only from the browser. Phase 4+ writes require atomic trusted commands.
grant select on public.inventory,public.inventory_batches,public.stock_movements,public.suppliers,public.purchase_orders to authenticated;
grant select(id,purchase_order_id,variant_id,quantity_ordered,quantity_received) on public.purchase_order_items to authenticated;
create policy inventory_read on public.inventory for select to authenticated using(private.has_permission('inventory.read'));
create policy batch_read on public.inventory_batches for select to authenticated using(private.has_permission('inventory.read'));
create policy movement_read on public.stock_movements for select to authenticated using(private.has_permission('inventory.read'));
create policy suppliers_read on public.suppliers for select to authenticated using(private.has_permission('suppliers.read'));
create policy purchase_orders_read on public.purchase_orders for select to authenticated using(private.has_permission('suppliers.read'));
create policy purchase_order_items_read on public.purchase_order_items for select to authenticated using(private.has_permission('suppliers.read'));
-- Cost columns remain inaccessible to browsers; scoped server reads arrive with admin reports.
grant select on public.delivery_service_areas to anon,authenticated;
grant select(id,start_at,end_at,capacity,reserved_count,is_active) on public.delivery_slots to authenticated;
create policy service_area_read on public.delivery_service_areas for select to anon,authenticated using(is_active or private.has_permission('settings.manage'));
create policy slots_read on public.delivery_slots for select to authenticated using((is_active and start_at>now() and private.is_portal('customer')) or private.has_permission('delivery.read_all'));
grant select on public.orders,public.order_items,public.order_status_events to authenticated;
create policy order_read on public.orders for select to authenticated using(private.can_read_order(id));
create policy order_item_read on public.order_items for select to authenticated using(private.can_read_order(order_id));
create policy order_event_read on public.order_status_events for select to authenticated using(private.can_read_order(order_id));
-- Deliveries contain internal notes/proof paths; customers use the order timeline instead.
grant select on public.deliveries to authenticated;
create policy delivery_read on public.deliveries for select to authenticated using(private.has_permission('delivery.read_all') or (private.has_permission('delivery.assigned') and assigned_employee_id=auth.uid()));
grant select on public.payments,public.payment_events,public.refunds,public.invoices to authenticated;
-- Payment rows contain provider references; customers see payment status on their own order.
create policy payment_read on public.payments for select to authenticated using(private.has_permission('payments.read'));
create policy payment_event_read on public.payment_events for select to authenticated using(private.has_permission('payments.read'));
create policy refund_read on public.refunds for select to authenticated using(private.owns_order(order_id) or private.has_permission('refunds.manage'));
create policy invoice_read on public.invoices for select to authenticated using(private.owns_order(order_id) or private.has_permission('payments.read'));
grant select on public.coupons,public.coupon_redemptions,public.loyalty_accounts,public.loyalty_transactions to authenticated;
create policy coupon_read on public.coupons for select to authenticated using(private.has_permission('promotions.manage'));
create policy redemption_read on public.coupon_redemptions for select to authenticated using(private.is_customer_owner(customer_id) or private.has_permission('promotions.manage'));
create policy loyalty_read on public.loyalty_accounts for select to authenticated using(private.is_customer_owner(customer_id) or private.has_permission('loyalty.manage'));
create policy loyalty_transaction_read on public.loyalty_transactions for select to authenticated using(exists(select 1 from public.loyalty_accounts a where a.id=loyalty_account_id));
grant select on public.support_tickets,public.notifications,public.application_settings,public.audit_logs,public.reviews,public.return_requests to authenticated;
grant update(read_at) on public.notifications to authenticated;
create policy ticket_read on public.support_tickets for select to authenticated using(private.is_customer_owner(customer_id) or private.has_permission('support.read_all') or (private.has_permission('support.assigned') and assigned_employee_id=auth.uid()));
create policy notification_read on public.notifications for select to authenticated using(user_id=auth.uid() and (private.is_portal('customer') or private.is_portal('employee') or private.is_portal('superadmin')));
create policy notification_mark_read on public.notifications for update to authenticated using(user_id=auth.uid() and (private.is_portal('customer') or private.is_portal('employee') or private.is_portal('superadmin'))) with check(user_id=auth.uid());
create policy settings_read on public.application_settings for select to authenticated using(private.has_permission('settings.manage'));
create policy audit_read on public.audit_logs for select to authenticated using(private.has_permission('audit.read'));
create policy review_read on public.reviews for select to authenticated using(private.is_customer_owner(customer_id) or private.has_permission('reviews.manage'));
create policy return_read on public.return_requests for select to authenticated using(private.owns_order(order_id) or private.has_permission('refunds.manage'));
-- No direct insert/update/delete policies for operational or authorization tables.
