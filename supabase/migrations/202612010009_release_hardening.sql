-- Additive release hardening. No online capture/refund or physical stock writes here.
create table private.edge_rate_limits(user_id uuid primary key references public.profiles(id) on delete cascade, bucket timestamptz not null, hits integer not null check(hits>0));
alter table private.edge_rate_limits enable row level security;
revoke all on private.edge_rate_limits from public,anon,authenticated;
create function public.edge_rate_allow(p_user uuid) returns boolean language plpgsql security definer set search_path='' as $$
declare n integer; b timestamptz:=date_trunc('minute',clock_timestamp());begin
 insert into private.edge_rate_limits as r(user_id,bucket,hits) values(p_user,b,1)
 on conflict(user_id) do update set hits=case when r.bucket>=excluded.bucket then least(r.hits+1,121) else 1 end,bucket=greatest(r.bucket,excluded.bucket) returning hits into n;
 return n<=120;
end$$;
-- Only unstarted online checkout or confirmed, unpaid COD before picking.
-- Same order -> control -> slot -> coupon -> sorted inventory lock order as checkout_release.
create function public.customer_cancel_order(p_actor uuid,p_order uuid) returns text language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype; ctl private.checkout_control%rowtype; p public.payments%rowtype; item record;begin
 perform 1 from public.profiles where id=p_actor for share;
 perform 1 from public.user_roles where user_id=p_actor for share;
 if not private.checkout_customer(p_actor) then raise exception 'Customer access required' using errcode='42501'; end if;
 select * into o from public.orders where id=p_order and customer_id=p_actor for update;
 if not found then raise exception 'Order not found' using errcode='42501';end if;
 select * into ctl from private.checkout_control where order_id=o.id for update;
 if not found then raise exception 'Unsupported order' using errcode='22023';end if;
 if o.status='cancelled' and ctl.reservation_state='released' then return 'cancelled';end if;
 if ctl.reservation_state<>'held' or ctl.review_required or ctl.gateway_state<>'not_started' or not ((o.status='confirmed' and o.payment_method='cod' and o.payment_status='cod_due') or (o.status='pending_payment' and o.payment_method in ('mock','razorpay') and o.payment_status='pending')) then raise exception 'Cancellation requires staff review' using errcode='22023';end if;
 select * into p from public.payments where order_id=o.id and provider=o.payment_method for update;
 if not found or p.status<>'pending' or p.provider_order_id is not null or p.provider_payment_id is not null then raise exception 'Payment requires review' using errcode='22023';end if;
 perform 1 from public.delivery_slots where id=o.delivery_slot_id for update;
 if o.coupon_id is not null then perform 1 from public.coupons where id=o.coupon_id for update;end if;
 for item in select variant_id,quantity from public.order_items where order_id=o.id order by variant_id loop
  update public.inventory set quantity_reserved=quantity_reserved-item.quantity where variant_id=item.variant_id and quantity_reserved>=item.quantity;
  if not found then raise exception 'Reservation invariant violated';end if;
  insert into public.stock_movements(variant_id,movement_type,quantity_delta,reason,reference_type,reference_id,actor_id) values(item.variant_id,'release',-item.quantity,'Customer cancellation','order',o.id,p_actor);
 end loop;
 update public.delivery_slots set reserved_count=reserved_count-1 where id=o.delivery_slot_id and reserved_count>0;
 if not found then raise exception 'Slot invariant violated';end if;
 delete from public.coupon_redemptions where order_id=o.id;
 update private.checkout_control set reservation_state='released' where order_id=o.id;
 update public.payments set status='failed' where id=p.id;
 update public.orders set status='cancelled',payment_status='failed' where id=o.id;
 update public.deliveries set status='cancelled',assigned_employee_id=null where order_id=o.id;
 insert into public.order_status_events(order_id,previous_status,new_status,actor_id,note) values(o.id,o.status,'cancelled',p_actor,'Customer cancellation before fulfillment or payment initiation');
 insert into public.audit_logs(actor_id,action,entity_type,entity_id) values(p_actor,'customer.cancel','order',o.id::text);
 insert into public.notifications(user_id,type,title,body) values(p_actor,'order','Order cancelled','No payment was collected. Stock reservation released.');
 return 'cancelled';end$$;
-- Return intake only: one request per item; no physical stock restoration or refund.
create function public.customer_request_return(p_actor uuid,p_item uuid,p_quantity integer,p_reason text) returns uuid language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype; i public.order_items%rowtype; old public.return_requests%rowtype; result uuid; delivered timestamptz;begin
 perform 1 from public.profiles where id=p_actor for share;
 perform 1 from public.user_roles where user_id=p_actor for share;
 if not private.checkout_customer(p_actor) then raise exception 'Customer access required' using errcode='42501';end if;
 select oi.* into i from public.order_items oi join public.orders ord on ord.id=oi.order_id where oi.id=p_item and ord.customer_id=p_actor;
 if not found then raise exception 'Item not found' using errcode='42501';end if;
 select * into o from public.orders where id=i.order_id for update;
 if p_quantity is null or p_quantity<1 or p_quantity>i.quantity or p_reason is null or length(trim(p_reason)) not between 1 and 1000 then raise exception 'Invalid return request' using errcode='22023';end if;
 select * into old from public.return_requests where order_item_id=i.id order by created_at,id limit 1;
 if found then if old.quantity=p_quantity and old.reason=trim(p_reason) then return old.id;end if;raise exception 'Return already requested; contact support' using errcode='22023';end if;
 select delivered_at into delivered from public.deliveries where order_id=o.id and status='delivered';
 if o.status<>'delivered' or delivered is null or delivered<now()-interval '7 days' then raise exception 'Return requires support review' using errcode='22023';end if;
 insert into public.return_requests(order_id,order_item_id,quantity,reason) values(o.id,i.id,p_quantity,trim(p_reason)) returning id into result;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id) values(p_actor,'customer.return_requested','return',result::text);
 return result;end$$;
-- Verified purchase review, unpublished pending moderation. Product ID derived from ordered SKU.
create function public.customer_submit_review(p_actor uuid,p_item uuid,p_rating integer,p_body text) returns uuid language plpgsql security definer set search_path='' as $$
declare i public.order_items%rowtype; o public.orders%rowtype; product uuid; result uuid;begin
 perform 1 from public.profiles where id=p_actor for share;
 perform 1 from public.user_roles where user_id=p_actor for share;
 if not private.checkout_customer(p_actor) then raise exception 'Customer access required' using errcode='42501';end if;
 if p_rating is null or p_rating not between 1 and 5 or p_body is null or length(p_body)>3000 then raise exception 'Invalid review' using errcode='22023';end if;
 select oi.* into i from public.order_items oi join public.orders ord on ord.id=oi.order_id where oi.id=p_item and ord.customer_id=p_actor;
 if not found then raise exception 'Item not found' using errcode='42501';end if;
 select * into o from public.orders where id=i.order_id for update;
 if o.status<>'delivered' then raise exception 'Delivered purchase required' using errcode='22023';end if;
 select product_id into product from public.product_variants where id=i.variant_id;
 insert into public.reviews(customer_id,order_item_id,product_id,rating,body) values(p_actor,i.id,product,p_rating,p_body)
 on conflict(order_item_id) do update set rating=excluded.rating,body=excluded.body,is_published=false returning id into result;
 return result;end$$;
revoke all on function public.edge_rate_allow(uuid),public.customer_cancel_order(uuid,uuid),public.customer_request_return(uuid,uuid,integer,text),public.customer_submit_review(uuid,uuid,integer,text) from public,anon,authenticated;
grant execute on function public.edge_rate_allow(uuid),public.customer_cancel_order(uuid,uuid),public.customer_request_return(uuid,uuid,integer,text),public.customer_submit_review(uuid,uuid,integer,text) to service_role;
-- Return triage and review moderation; intentionally no refund/inspection/stock operation.
create function public.admin_aftercare(p_actor uuid,p_kind text,p_id uuid,p_action text,p_version timestamptz) returns text language plpgsql security definer set search_path='' as $$
declare old_status text; cust uuid;begin
 perform private.admin_require(p_actor);
 if p_kind='review' and p_action in ('publish','hide') then
  perform 1 from public.reviews where id=p_id and updated_at=p_version for update;
  if not found then raise exception 'Review changed; reload before moderation' using errcode='22023';end if;
  update public.reviews set is_published=(p_action='publish') where id=p_id and is_published is distinct from (p_action='publish');
  if not found then if exists(select 1 from public.reviews where id=p_id and is_published=(p_action='publish')) then return p_action;end if;raise exception 'Review not found' using errcode='22023';end if;
 elsif p_kind='return' and p_action in ('approved','rejected') then
  select status into old_status from public.return_requests where id=p_id for update;
  if not found then raise exception 'Return not found' using errcode='22023';end if;
  if old_status=p_action then return p_action;end if;
  if old_status<>'requested' then raise exception 'Return already reviewed' using errcode='22023';end if;
  update public.return_requests set status=p_action where id=p_id;
  select o.customer_id into cust from public.orders o join public.return_requests r on r.order_id=o.id where r.id=p_id;
  insert into public.notifications(user_id,type,title,body) values(cust,'return','Return request reviewed',case when p_action='approved' then 'Return approved for inspection. No refund has been issued.' else 'Return request rejected. Contact support for help.' end);
 else raise exception 'Invalid moderation action' using errcode='22023';end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id) values(p_actor,'admin.aftercare.'||p_action,p_kind,p_id::text);
 return p_action;end$$;
revoke all on function public.admin_aftercare(uuid,text,uuid,text,timestamptz) from public,anon,authenticated;
grant execute on function public.admin_aftercare(uuid,text,uuid,text,timestamptz) to service_role;
