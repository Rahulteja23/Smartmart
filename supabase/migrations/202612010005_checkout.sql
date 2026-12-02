-- Phase 4. All amounts in paise. Catalog selling prices are tax-inclusive;
-- tax_minor is ADDITIONAL tax (zero in this development policy), not a GST breakdown.
create table private.checkout_control (
 order_id uuid primary key references public.orders(id),
 request jsonb not null, expires_at timestamptz not null,
 reservation_state text not null default 'held' check(reservation_state in ('held','released','consumed')),
 gateway_state text not null default 'not_started' check(gateway_state in ('not_started','creating','linked','uncertain')),
 review_required boolean not null default false, last_reconciled_at timestamptz,
 created_at timestamptz not null default now()
);
revoke all on private.checkout_control from public,anon,authenticated;
alter table private.checkout_control enable row level security;
create index checkout_expiry_idx on private.checkout_control(expires_at) where reservation_state='held';
create function private.checkout_customer(p_user uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.profiles p join public.user_roles u on u.user_id=p.id join public.roles r on r.id=u.role_id where p.id=p_user and p.is_active and r.portal='customer');
$$;
-- Same lock as Phase 3 cart writes; lock all inventory rows in variant order.
-- Lock catalog rows too so price/publication cannot change within the transaction.
create function private.checkout_calculate(p_user uuid,p_address uuid,p_slot uuid,p_coupon text) returns jsonb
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
  if not private.published_variant(r.variant_id) or r.product_type='weighted' or r.quantity>r.quantity_on_hand-r.quantity_reserved then raise exception 'Cart contains unavailable or unsupported items' using errcode='22023'; end if;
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
create function public.checkout_quote(p_address uuid,p_slot uuid,p_coupon text default '') returns jsonb
 language plpgsql security definer set search_path='' as $$
declare q jsonb; begin
 if not private.is_customer_owner(auth.uid()) then raise exception 'Customer access required' using errcode='42501'; end if;
 q:=private.checkout_calculate(auth.uid(),p_address,p_slot,p_coupon);
 return q||jsonb_build_object('fingerprint',md5(q::text));
end $$;
-- Service-only create: caller's identity is independently verified by the Edge Function;
-- active customer role is checked again here. Same idempotency key + same input => original order.
create function public.checkout_create(p_user uuid,p_address uuid,p_slot uuid,p_coupon text,p_method text,p_key uuid,p_fingerprint text) returns uuid
 language plpgsql security definer set search_path='' as $$
declare q jsonb; req jsonb; existing uuid; old_req jsonb; oid uuid; line jsonb; sub bigint; disc bigint; cumulative bigint:=0; allocated bigint:=0; ld bigint; gross bigint; is_cod boolean;
begin
 if not private.checkout_customer(p_user) then raise exception 'Customer access required' using errcode='42501'; end if;
 if p_method is null or p_method not in ('cod','mock','razorpay') or p_key is null or p_fingerprint is null or p_fingerprint !~ '^[0-9a-f]{32}$' then raise exception 'Invalid checkout request' using errcode='22023'; end if;
 req:=jsonb_build_object('address',p_address,'slot',p_slot,'coupon',upper(trim(coalesce(p_coupon,''))),'method',p_method,'fingerprint',p_fingerprint);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smartmart-cart:'||p_user::text,0));
 select o.id,c.request into existing,old_req from public.orders o join private.checkout_control c on c.order_id=o.id where o.customer_id=p_user and o.checkout_idempotency_key=p_key::text;
 if found then
  if old_req<>req then raise exception 'Idempotency key already used for different input' using errcode='22023'; end if;
  return existing;
 end if;
 if (select count(*) from public.orders where customer_id=p_user and status='pending_payment')>=3 then raise exception 'Resolve pending orders before creating more' using errcode='22023'; end if;
 q:=private.checkout_calculate(p_user,p_address,p_slot,p_coupon);
 if md5(q::text)<>p_fingerprint then raise exception 'Quote changed; review current prices and stock' using errcode='22023'; end if;
 is_cod:=p_method='cod'; sub:=(q->>'subtotal_minor')::bigint; disc:=(q->>'discount_minor')::bigint;
 if not is_cod and (q->>'total_minor')::bigint<100 then raise exception 'Online payment minimum is INR 1' using errcode='22023'; end if;
 insert into public.orders(customer_id,status,payment_status,payment_method,subtotal_minor,discount_minor,tax_minor,delivery_fee_minor,total_minor,coupon_id,delivery_slot_id,shipping_address_snapshot,checkout_idempotency_key,placed_at)
 values(p_user,case when is_cod then 'confirmed' else 'pending_payment' end,case when is_cod then 'cod_due' else 'pending' end,p_method,sub,disc,0,(q->>'delivery_fee_minor')::bigint,(q->>'total_minor')::bigint,(q->>'coupon_id')::uuid,p_slot,q->'address',p_key::text,case when is_cod then now() else null end) returning id into oid;
 insert into private.checkout_control(order_id,request,expires_at) values(oid,req,least(now()+interval '15 minutes',(q->>'slot_start')::timestamptz));
 for line in select value from jsonb_array_elements(q->'lines') loop
  gross:=(line->>'quantity')::bigint*(line->>'unit_price_minor')::bigint;
  cumulative:=cumulative+gross;
  ld:=case when sub=0 then 0 else floor(cumulative::numeric*disc/sub)::bigint-allocated end; allocated:=allocated+ld;
  insert into public.order_items(order_id,variant_id,product_name_snapshot,sku_snapshot,unit_snapshot,quantity,unit_price_minor,discount_minor,line_total_minor)
  values(oid,(line->>'variant_id')::uuid,line->>'name',line->>'sku',line->>'unit',(line->>'quantity')::integer,(line->>'unit_price_minor')::bigint,ld,gross-ld);
  update public.inventory set quantity_reserved=quantity_reserved+(line->>'quantity')::integer where variant_id=(line->>'variant_id')::uuid and quantity_on_hand-quantity_reserved>=(line->>'quantity')::integer;
  if not found then raise exception 'Stock changed' using errcode='22023'; end if;
  insert into public.stock_movements(variant_id,movement_type,quantity_delta,reason,reference_type,reference_id,actor_id) values((line->>'variant_id')::uuid,'reserve',(line->>'quantity')::integer,'Checkout reservation','order',oid,p_user);
 end loop;
 update public.delivery_slots set reserved_count=reserved_count+1 where id=p_slot and reserved_count<capacity;
 if not found then raise exception 'Slot full' using errcode='22023'; end if;
 if q->>'coupon_id' is not null then insert into public.coupon_redemptions(coupon_id,customer_id,order_id,discount_minor) values((q->>'coupon_id')::uuid,p_user,oid,disc); end if;
 insert into public.payments(order_id,provider,amount_minor,idempotency_key) values(oid,p_method,(q->>'total_minor')::bigint,oid::text);
 insert into public.order_status_events(order_id,new_status,actor_id,note) values(oid,case when is_cod then 'confirmed' else 'pending_payment' end,p_user,'Checkout created');
 insert into public.deliveries(order_id) values(oid);
 if is_cod then insert into public.notifications(user_id,type,title,body) values(p_user,'order','Order confirmed','Cash on delivery is due at delivery.'); end if;
 update public.carts set status='converted' where id=(q->>'cart_id')::uuid;
 return oid;
end $$;
-- Exact-once release only when payment is known not to have been exposed externally,
-- or when an explicitly simulated mock payment is declined. No timeout-based Razorpay release.
create function private.checkout_release(p_order uuid,p_reason text) returns void language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype; ctl private.checkout_control%rowtype; item record; begin
 select * into o from public.orders where id=p_order for update;
 select * into ctl from private.checkout_control where order_id=p_order for update;
 if not found or ctl.reservation_state<>'held' or o.status<>'pending_payment' or o.payment_status<>'pending' then return; end if;
 perform 1 from public.delivery_slots where id=o.delivery_slot_id for update;
 if o.coupon_id is not null then perform 1 from public.coupons where id=o.coupon_id for update; end if;
 for item in select variant_id,quantity from public.order_items where order_id=p_order order by variant_id loop
  update public.inventory set quantity_reserved=quantity_reserved-item.quantity where variant_id=item.variant_id and quantity_reserved>=item.quantity;
  if not found then raise exception 'Reservation invariant violated'; end if;
  insert into public.stock_movements(variant_id,movement_type,quantity_delta,reason,reference_type,reference_id) values(item.variant_id,'release',-item.quantity,p_reason,'order',p_order);
 end loop;
 update public.delivery_slots set reserved_count=reserved_count-1 where id=o.delivery_slot_id and reserved_count>0;
 if not found then raise exception 'Slot invariant violated'; end if;
 delete from public.coupon_redemptions where order_id=p_order;
 update private.checkout_control set reservation_state='released' where order_id=p_order;
 update public.orders set status='payment_failed',payment_status='failed' where id=p_order;
 update public.payments set status='failed' where order_id=p_order and provider=o.payment_method and status='pending';
 update public.deliveries set status='cancelled' where order_id=p_order;
 insert into public.order_status_events(order_id,previous_status,new_status,note) values(p_order,'pending_payment','payment_failed',p_reason);
 insert into public.notifications(user_id,type,title,body) values(o.customer_id,'order','Order not confirmed','Payment was not completed. Start a new checkout to try again.');
end $$;
-- Serialize gateway initialization using order then control locks. A remote POST may
-- succeed despite a lost response: only one caller may ever send it automatically.
create function public.checkout_payment_claim(p_user uuid,p_order uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype; ctl private.checkout_control%rowtype; p public.payments%rowtype; begin
 if not private.checkout_customer(p_user) then raise exception 'Customer access required' using errcode='42501'; end if;
 select * into o from public.orders where id=p_order and customer_id=p_user for update;
 if not found then raise exception 'Order not found' using errcode='42501'; end if;
 select * into ctl from private.checkout_control where order_id=p_order for update;
 if not found then raise exception 'Unsupported order' using errcode='22023'; end if;
 select * into strict p from public.payments where order_id=p_order and provider=o.payment_method;
 if o.status<>'pending_payment' then return jsonb_build_object('action','closed','status',o.status); end if;
 if ctl.review_required or (ctl.gateway_state='linked' and exists(select 1 from public.delivery_slots where id=o.delivery_slot_id and start_at<=now())) then return jsonb_build_object('action','uncertain'); end if;
 if ctl.gateway_state='linked' then return jsonb_build_object('action','linked','provider',p.provider,'provider_order_id',p.provider_order_id,'amount_minor',p.amount_minor); end if;
 if ctl.gateway_state<>'not_started' then return jsonb_build_object('action','uncertain'); end if;
 if ctl.expires_at<=now() then perform private.checkout_release(p_order,'Unstarted checkout expired'); return jsonb_build_object('action','closed','status','payment_failed'); end if;
 update private.checkout_control set gateway_state='creating' where order_id=p_order;
 return jsonb_build_object('action','create','provider',p.provider,'amount_minor',p.amount_minor,'receipt',p_order::text);
end $$;
create function public.checkout_payment_link(p_order uuid,p_provider text,p_ref text,p_amount bigint,p_currency text) returns void language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype; ctl private.checkout_control%rowtype; begin
 select * into o from public.orders where id=p_order for update;
 select * into ctl from private.checkout_control where order_id=p_order for update;
 if not found or o.status<>'pending_payment' or o.payment_method<>p_provider or o.total_minor<>p_amount or p_currency is distinct from 'INR' or nullif(p_ref,'') is null or ctl.gateway_state not in ('creating','uncertain','linked') then raise exception 'Payment link mismatch'; end if;
 update public.payments set provider_order_id=p_ref where order_id=p_order and provider=p_provider and (provider_order_id is null or provider_order_id=p_ref);
 if not found then raise exception 'Payment reference mismatch'; end if;
 update private.checkout_control set gateway_state='linked' where order_id=p_order;
end $$;
create function public.checkout_payment_uncertain(p_order uuid) returns void language plpgsql security definer set search_path='' as $$
begin perform 1 from public.orders where id=p_order for update;
 update private.checkout_control set gateway_state='uncertain' where order_id=p_order and gateway_state='creating'; end $$;
-- Only service-role callers after cryptographic/provider verification. Ignore non-final
-- Razorpay attempts; a failed attempt does not mean the whole gateway order is closed.
create function public.checkout_payment_event(p_provider text,p_ref text,p_payment text,p_event text,p_kind text,p_amount bigint,p_currency text) returns text language plpgsql security definer set search_path='' as $$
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
 if p.status='paid' then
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
create function public.checkout_reconcile_info(p_user uuid,p_order uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare o public.orders%rowtype; ctl private.checkout_control%rowtype; p public.payments%rowtype; begin
 if not private.checkout_customer(p_user) then raise exception 'Customer access required' using errcode='42501'; end if;
 select * into o from public.orders where id=p_order and customer_id=p_user for update;
 if not found then raise exception 'Order not found' using errcode='42501'; end if;
 select * into ctl from private.checkout_control where order_id=p_order for update;
 if not found then raise exception 'Unsupported order'; end if;
 if o.status='pending_payment' and ctl.expires_at<=now() and (ctl.gateway_state='not_started' or (o.payment_method='mock')) then
  perform private.checkout_release(p_order,'Development or unstarted checkout expired');
  select * into o from public.orders where id=p_order;
 end if;
 select * into strict p from public.payments where order_id=p_order and provider=o.payment_method;
 return jsonb_build_object('status',o.status,'payment_status',o.payment_status,'provider',p.provider,'provider_order_id',p.provider_order_id,'amount_minor',p.amount_minor,'gateway_state',ctl.gateway_state,'expires_at',ctl.expires_at,'review_required',ctl.review_required);
end $$;
-- Bounded background sweep. Customer reconciliations handle gateway status; this only
-- releases orders for which external money cannot have been taken.
create function public.checkout_expire_unstarted() returns integer language plpgsql security definer set search_path='' as $$
declare r record; n integer:=0; ctl private.checkout_control%rowtype; begin
 for r in select o.id,o.payment_method from public.orders o join private.checkout_control c on c.order_id=o.id where o.status='pending_payment' and c.expires_at<=now() and (c.gateway_state='not_started' or o.payment_method='mock') order by o.id limit 100 for update of o skip locked loop
  select * into ctl from private.checkout_control where order_id=r.id for update;
  if ctl.gateway_state='not_started' or r.payment_method='mock' then perform private.checkout_release(r.id,'Checkout expired without real payment exposure'); n:=n+1; end if;
 end loop; return n;
end $$;
-- Narrow execution grants. No browser can call privileged payment mutation RPCs.
revoke all on function private.checkout_customer(uuid),private.checkout_calculate(uuid,uuid,uuid,text),private.checkout_release(uuid,text) from public,anon,authenticated;
revoke all on function public.checkout_quote(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.checkout_quote(uuid,uuid,text) to authenticated;
revoke all on function public.checkout_create(uuid,uuid,uuid,text,text,uuid,text),public.checkout_payment_claim(uuid,uuid),public.checkout_payment_link(uuid,text,text,bigint,text),public.checkout_payment_uncertain(uuid),public.checkout_payment_event(text,text,text,text,text,bigint,text),public.checkout_reconcile_info(uuid,uuid),public.checkout_expire_unstarted() from public,anon,authenticated;
grant execute on function public.checkout_create(uuid,uuid,uuid,text,text,uuid,text),public.checkout_payment_claim(uuid,uuid),public.checkout_payment_link(uuid,text,text,bigint,text),public.checkout_payment_uncertain(uuid),public.checkout_payment_event(text,text,text,text,text,bigint,text),public.checkout_reconcile_info(uuid,uuid),public.checkout_expire_unstarted() to service_role;

-- Background reconciliation work queue. A short lease prevents hot-looping on one order.
create function public.checkout_reconcile_batch() returns table(order_id uuid,provider_order_id text,amount_minor bigint)
 language sql security definer set search_path='' as $$
 with picked as (
 select c.order_id from private.checkout_control c join public.orders o on o.id=c.order_id
 join public.payments p on p.order_id=o.id and p.provider='razorpay'
 where o.status='pending_payment' and c.gateway_state='linked' and not c.review_required
 and p.provider_order_id is not null and (c.last_reconciled_at is null or c.last_reconciled_at<now()-interval '5 minutes')
 order by c.last_reconciled_at nulls first,c.order_id limit 5 for update of c skip locked
 ), leased as (update private.checkout_control c set last_reconciled_at=now() from picked where c.order_id=picked.order_id returning c.order_id)
 select l.order_id,p.provider_order_id,p.amount_minor from leased l join public.payments p on p.order_id=l.order_id and p.provider='razorpay';
$$;
revoke all on function public.checkout_reconcile_batch() from public,anon,authenticated;
grant execute on function public.checkout_reconcile_batch() to service_role;
