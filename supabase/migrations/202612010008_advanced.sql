-- Phase 7. No changes to previous migrations or financial/stock transaction rules.
create table public.shopping_lists(id uuid primary key default gen_random_uuid(),customer_id uuid not null references public.profiles(id),name text not null check(length(trim(name)) between 1 and 100),items jsonb not null check(jsonb_typeof(items)='array' and jsonb_array_length(items) between 1 and 50),created_at timestamptz not null default now());
create index shopping_lists_owner on public.shopping_lists(customer_id,created_at desc);
alter table public.shopping_lists enable row level security;
revoke all on public.shopping_lists from public,anon,authenticated;
grant select,delete on public.shopping_lists to authenticated;
create policy shopping_lists_read on public.shopping_lists for select to authenticated using(private.is_customer_owner(customer_id));
create policy shopping_lists_delete on public.shopping_lists for delete to authenticated using(private.is_customer_owner(customer_id));
create table private.advanced_cart_requests(customer_id uuid references public.profiles(id),request_key uuid,payload jsonb not null,result jsonb not null,primary key(customer_id,request_key));
create table private.assistant_limits(customer_id uuid references public.profiles(id),bucket date,requests integer not null,primary key(customer_id,bucket));
create table private.referral_codes(customer_id uuid primary key references public.profiles(id),code uuid not null unique default gen_random_uuid());
create table private.referrals(customer_id uuid primary key references public.profiles(id),referrer_id uuid not null references public.profiles(id),rewarded_order uuid unique references public.orders(id),check(customer_id<>referrer_id));
create table private.loyalty_awards(order_id uuid references public.orders(id),customer_id uuid references public.profiles(id),kind text,primary key(order_id,customer_id,kind));
create table private.alert_keys(user_id uuid references public.profiles(id),kind text,entity_id uuid,day date,primary key(user_id,kind,entity_id,day));
revoke all on private.advanced_cart_requests,private.assistant_limits,private.referral_codes,private.referrals,private.loyalty_awards,private.alert_keys from public,anon,authenticated;
alter table private.advanced_cart_requests enable row level security;
alter table private.assistant_limits enable row level security;
alter table private.referral_codes enable row level security;
alter table private.referrals enable row level security;
alter table private.loyalty_awards enable row level security;
alter table private.alert_keys enable row level security;
create function private.advanced_customer() returns uuid language plpgsql security definer set search_path='' as $$begin if not private.is_customer_owner(auth.uid()) then raise exception 'Customer access required' using errcode='42501';end if;return auth.uid();end$$;
create function private.advanced_items(p_items jsonb) returns void language plpgsql set search_path='' as $$declare r jsonb;begin
 if p_items is null or jsonb_typeof(p_items)<>'array' then raise exception 'Invalid list' using errcode='22023';end if;
 if jsonb_array_length(p_items) not between 1 and 50 then raise exception 'List must contain 1 to 50 items' using errcode='22023';end if;
 for r in select value from jsonb_array_elements(p_items) loop
 if jsonb_typeof(r)<>'object' or coalesce(r->>'variant_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or jsonb_typeof(r->'quantity') is distinct from 'number' or coalesce(r->>'quantity','') !~ '^[1-9][0-9]{0,2}$' then raise exception 'Invalid list item' using errcode='22023';end if;
 if (r - 'variant_id' - 'quantity') <> '{}'::jsonb then raise exception 'Unexpected item fields' using errcode='22023';end if;
 end loop;
 if (select count(distinct (value->>'variant_id')::uuid) from jsonb_array_elements(p_items))<>jsonb_array_length(p_items) then raise exception 'Duplicate variants' using errcode='22023';end if;
end$$;
create function public.advanced_save_list(p_name text,p_items jsonb) returns uuid language plpgsql security definer set search_path='' as $$declare uid uuid:=private.advanced_customer();lid uuid;clean jsonb;begin
 perform private.advanced_items(p_items);perform pg_advisory_xact_lock(hashtextextended('smartmart-list:'||uid::text,0));
 if p_name is null or length(trim(p_name)) not between 1 and 100 or (select count(*) from public.shopping_lists where customer_id=uid)>=100 then raise exception 'Invalid name or list limit reached' using errcode='22023';end if;
 if exists(select 1 from jsonb_array_elements(p_items) r where not private.published_variant((r->>'variant_id')::uuid)) then raise exception 'Product unavailable' using errcode='22023';end if;
 select jsonb_agg(jsonb_build_object('variant_id',(r->>'variant_id')::uuid,'quantity',(r->>'quantity')::integer) order by (r->>'variant_id')::uuid) into clean from jsonb_array_elements(p_items) r;
 insert into public.shopping_lists(customer_id,name,items) values(uid,trim(p_name),clean) returning id into lid;return lid;
end$$;
create function public.advanced_reorder(p_order uuid) returns jsonb language plpgsql security definer set search_path='' as $$declare uid uuid:=private.advanced_customer();result jsonb;begin
 if not exists(select 1 from public.orders where id=p_order and customer_id=uid and status='delivered') then raise exception 'Delivered order not found' using errcode='42501';end if;
 select coalesce(jsonb_agg(jsonb_build_object('variant_id',variant_id,'quantity',quantity) order by variant_id),'[]'::jsonb) into result from public.order_items where order_id=p_order;return result;
end$$;
create function public.advanced_apply_cart(p_key uuid,p_items jsonb,p_budget bigint default null) returns jsonb language plpgsql security definer set search_path='' as $$declare uid uuid:=private.advanced_customer();r jsonb;prev private.advanced_cart_requests%rowtype;cost numeric:=0;result jsonb;payload jsonb;begin
 perform private.advanced_items(p_items);if p_key is null or (p_budget is not null and (p_budget<0 or p_budget>100000000)) then raise exception 'Invalid request' using errcode='22023';end if;
 payload:=jsonb_build_object('items',p_items,'budget',p_budget);perform pg_advisory_xact_lock(hashtextextended('smartmart-cart:'||uid::text,0));
 select * into prev from private.advanced_cart_requests where customer_id=uid and request_key=p_key;if found then if prev.payload<>payload then raise exception 'Request key already used' using errcode='22023';end if;return prev.result;end if;
 -- Lock prices for this batch; the existing cart command checks current availability and combined cart quantity.
 for r in select value from jsonb_array_elements(p_items) order by (value->>'variant_id')::uuid loop
 perform 1 from public.product_variants where id=(r->>'variant_id')::uuid for share;
 perform public.storefront_cart_change((r->>'variant_id')::uuid,(r->>'quantity')::integer,'add');
 cost:=cost+(select selling_price_minor from public.product_variants where id=(r->>'variant_id')::uuid)*(r->>'quantity')::integer;
 end loop;
 if p_budget is not null and cost>p_budget then raise exception 'Current list prices exceed budget' using errcode='22023';end if;
 result:=jsonb_build_object('added',jsonb_array_length(p_items),'subtotal_minor',cost);insert into private.advanced_cart_requests values(uid,p_key,payload,result);return result;
end$$;
create function public.advanced_assistant_quota() returns integer language plpgsql security definer set search_path='' as $$declare uid uuid:=private.advanced_customer();n integer;begin
 insert into private.assistant_limits values(uid,private.staff_today(),1) on conflict(customer_id,bucket) do update set requests=private.assistant_limits.requests+1 where private.assistant_limits.requests<20 returning requests into n;
 if n is null then raise exception 'Daily assistant limit reached' using errcode='22023';end if;return n;end$$;
create function public.advanced_referral(p_code uuid default null) returns jsonb language plpgsql security definer set search_path='' as $$declare uid uuid:=private.advanced_customer();own uuid;ref uuid;begin
 perform pg_advisory_xact_lock(hashtextextended('smartmart-cart:'||uid::text,0));
 perform pg_advisory_xact_lock(hashtextextended('smartmart-loyalty',0));
 insert into private.referral_codes(customer_id) values(uid) on conflict(customer_id) do nothing;select code into own from private.referral_codes where customer_id=uid;
 if p_code is not null then
 select c.customer_id into ref from private.referral_codes c join public.profiles p on p.id=c.customer_id where c.code=p_code and p.is_active and private.is_customer_record(c.customer_id);
 if ref is null or ref=uid or exists(select 1 from public.orders where customer_id=uid) or exists(select 1 from private.referrals where customer_id=uid) then raise exception 'Referral not eligible' using errcode='22023';end if;
 insert into private.referrals(customer_id,referrer_id) values(uid,ref);
 end if;
 return jsonb_build_object('code',own,'enrolled',exists(select 1 from private.referrals where customer_id=uid),'rewarded', (select count(*) from private.referrals where referrer_id=uid and rewarded_order is not null));end$$;
create function private.award_points(p_order uuid,p_user uuid,p_kind text,p_points bigint) returns void language plpgsql security definer set search_path='' as $$declare aid uuid;begin
 if p_points<=0 then return;end if;
 insert into private.loyalty_awards values(p_order,p_user,p_kind) on conflict do nothing;if not found then return;end if;
 insert into public.loyalty_accounts(customer_id) values(p_user) on conflict(customer_id) do nothing;
 update public.loyalty_accounts set balance_points=balance_points+p_points where customer_id=p_user returning id into aid;
 insert into public.loyalty_transactions(loyalty_account_id,points_delta,transaction_type,reference_id) values(aid,p_points,p_kind,p_order);
 insert into public.notifications(user_id,type,title,body) values(p_user,'loyalty','Loyalty points earned',p_points::text||' points earned.');end$$;
create function private.advanced_loyalty_trigger() returns trigger language plpgsql security definer set search_path='' as $$declare ref uuid;begin
 -- Only staff-attested COD; online test payments never earn points. No redemption or COD refund path yet.
 if new.status='delivered' and new.payment_status='paid' and new.payment_method='cod' and private.is_customer_record(new.customer_id) and (old.status,old.payment_status) is distinct from (new.status,new.payment_status) then
 if not exists(select 1 from public.deliveries d where d.order_id=new.id and d.status='delivered' and d.delivered_at is not null) or not exists(select 1 from public.payments p where p.order_id=new.id and p.provider='cod' and p.status='paid' and p.amount_minor=new.total_minor and p.verified_at is not null and exists(select 1 from public.payment_events e where e.payment_id=p.id and e.event_type='cash_recorded_by_staff' and e.verification_status='verified')) then return new;end if;
 perform pg_advisory_xact_lock(hashtextextended('smartmart-loyalty',0));
 perform private.award_points(new.id,new.customer_id,'purchase',greatest(0,new.subtotal_minor-new.discount_minor)/10000);
 if new.subtotal_minor-new.discount_minor>=10000 then
 update private.referrals r set rewarded_order=new.id where r.customer_id=new.customer_id and r.rewarded_order is null and exists(select 1 from public.profiles p where p.id=r.referrer_id and p.is_active and private.is_customer_record(p.id)) returning referrer_id into ref;
 if ref is not null then perform private.award_points(new.id,ref,'referral',20);perform private.award_points(new.id,new.customer_id,'referral_welcome',20);end if;
 end if;end if;return new;end$$;
create trigger advanced_loyalty after update of status,payment_status on public.orders for each row execute function private.advanced_loyalty_trigger();
-- Forecast: complete local calendar days, COD only, recorded delivered units, not latent demand.
create function public.advanced_forecast(p_actor uuid,p_lead integer default 7,p_safety integer default 3,p_page integer default 0) returns jsonb language plpgsql security definer set search_path='' as $$declare today date:=private.staff_today();result jsonb;begin
 perform private.admin_require(p_actor);if p_lead is null or p_lead not between 1 and 60 or p_safety is null or p_safety not between 0 and 30 or p_page is null or p_page not between 0 and 10000 then raise exception 'Invalid forecast parameters' using errcode='22023';end if;
 with eligible as (select o.id,(d.delivered_at at time zone 'Asia/Kolkata')::date as day from public.orders o join public.deliveries d on d.order_id=o.id where o.status='delivered' and o.payment_status='paid' and o.payment_method='cod' and d.status='delivered' and exists(select 1 from public.payments p where p.order_id=o.id and p.provider='cod' and p.status='paid' and p.verified_at is not null and p.amount_minor=o.total_minor and exists(select 1 from public.payment_events pe where pe.payment_id=p.id and pe.event_type='cash_recorded_by_staff' and pe.verification_status='verified'))),
 history as (select min(day) first_day from eligible), sales as (select i.variant_id,sum(i.quantity)::bigint units,count(distinct e.day) sale_days from eligible e join public.order_items i on i.order_id=e.id where e.day>=today-28 and e.day<today group by i.variant_id),
 rows as (select v.id variant_id,p.name,v.variant_name,coalesce(s.units,0) units_28d,coalesce(s.sale_days,0) sale_days,private.admin_sellable(v.id,i.quantity_on_hand,i.quantity_reserved) available,coalesce(h.first_day<=today-28 and s.sale_days>=3,false) sufficient from public.product_variants v join public.products p on p.id=v.product_id left join public.inventory i on i.variant_id=v.id left join sales s on s.variant_id=v.id cross join history h where private.published_variant(v.id) order by v.id limit 100 offset p_page*100)
 select coalesce(jsonb_agg(to_jsonb(r)||jsonb_build_object('forecast_units',case when sufficient then ceil(units_28d::numeric*p_lead/28) end,'reorder_units',case when sufficient then greatest(0,ceil(units_28d::numeric*(p_lead+p_safety)/28)-available) end) order by variant_id),'[]'::jsonb) into result from rows r;
 return jsonb_build_object('window_days',28,'through',today-1,'lead_days',p_lead,'safety_days',p_safety,'rows',result);end$$;
create function public.advanced_expiry(p_actor uuid,p_page integer default 0) returns jsonb language plpgsql security definer set search_path='' as $$declare result jsonb;begin perform private.admin_require(p_actor);if p_page is null or p_page not between 0 and 10000 then raise exception 'Invalid page' using errcode='22023';end if;
 select coalesce(jsonb_agg(to_jsonb(r) order by expiry_date,batch_id),'[]'::jsonb) into result from (select b.id batch_id,p.name,v.variant_name,b.batch_number,b.expiry_date,b.quantity_remaining,b.expiry_date-private.staff_today() days_left from public.inventory_batches b join public.product_variants v on v.id=b.variant_id join public.products p on p.id=v.product_id where b.quantity_remaining>0 and b.expiry_date<=private.staff_today()+30 order by b.expiry_date,b.id limit 100 offset p_page*100) r;return result;end$$;
create function public.advanced_alerts() returns integer language plpgsql security definer set search_path='' as $$declare n integer;begin
 with recipients as (select p.id from public.profiles p join public.user_roles u on u.user_id=p.id join public.roles r on r.id=u.role_id left join public.employee_profiles e on e.user_id=p.id where p.is_active and (r.portal='superadmin' or (r.portal='employee' and e.employment_status='active' and exists(select 1 from public.role_permissions rp join public.permissions pe on pe.id=rp.permission_id where rp.role_id=r.id and pe.permission_key='inventory.adjust')))),
 alerts as (select 'low_stock'::text kind,i.variant_id entity_id,'Low stock'::text title,'Review inventory for '||p.name||' / '||v.variant_name body from public.inventory i join public.product_variants v on v.id=i.variant_id join public.products p on p.id=v.product_id where private.published_variant(v.id) and private.admin_sellable(v.id,i.quantity_on_hand,i.quantity_reserved)<=i.reorder_level union all select 'expiry',b.id,'Batch expiry alert','Review batch '||b.batch_number||' for '||p.name from public.inventory_batches b join public.product_variants v on v.id=b.variant_id join public.products p on p.id=v.product_id where b.quantity_remaining>0 and b.expiry_date<=private.staff_today()+7),
 keys as (insert into private.alert_keys select r.id,a.kind,a.entity_id,private.staff_today() from recipients r cross join alerts a on conflict do nothing returning user_id,kind,entity_id)
 insert into public.notifications(user_id,type,title,body) select k.user_id,a.kind,a.title,a.body from keys k join alerts a on a.kind=k.kind and a.entity_id=k.entity_id;get diagnostics n=row_count;return n;end$$;
revoke all on function private.advanced_customer(),private.advanced_items(jsonb),private.award_points(uuid,uuid,text,bigint),private.advanced_loyalty_trigger() from public,anon,authenticated;
revoke all on function public.advanced_save_list(text,jsonb),public.advanced_reorder(uuid),public.advanced_apply_cart(uuid,jsonb,bigint),public.advanced_assistant_quota(),public.advanced_referral(uuid),public.advanced_forecast(uuid,integer,integer,integer),public.advanced_expiry(uuid,integer),public.advanced_alerts() from public,anon,authenticated;
grant execute on function public.advanced_save_list(text,jsonb),public.advanced_reorder(uuid),public.advanced_apply_cart(uuid,jsonb,bigint),public.advanced_assistant_quota(),public.advanced_referral(uuid) to authenticated;
grant execute on function public.advanced_forecast(uuid,integer,integer,integer),public.advanced_expiry(uuid,integer),public.advanced_alerts() to service_role;
