-- Phase 5: single-store staff operations. All writes use verified actor + fixed commands.
create table private.employee_commands (
 actor_id uuid not null references public.profiles(id), request_key uuid not null,
 command text not null, payload jsonb not null, result jsonb, created_at timestamptz not null default now(),
 primary key(actor_id,request_key)
);
create table public.order_pick_checks (
 order_item_id uuid primary key references public.order_items(id), quantity integer not null check(quantity>=0),
 actor_id uuid not null references public.profiles(id), updated_at timestamptz not null default now()
);
create table public.order_batch_allocations (
 order_item_id uuid not null references public.order_items(id), batch_id uuid not null references public.inventory_batches(id),
 quantity integer not null check(quantity>0), primary key(order_item_id,batch_id)
);
create table public.receiving_discrepancies (
 id uuid primary key default gen_random_uuid(), purchase_order_item_id uuid not null references public.purchase_order_items(id),
 note text not null check(length(trim(note)) between 1 and 1000), actor_id uuid not null references public.profiles(id), created_at timestamptz not null default now()
);
create table public.support_updates (
 id uuid primary key default gen_random_uuid(), ticket_id uuid not null references public.support_tickets(id),
 actor_id uuid not null references public.profiles(id), message text not null check(length(trim(message)) between 1 and 2000), created_at timestamptz not null default now()
);
create table public.employee_shifts (
 id uuid primary key default gen_random_uuid(), employee_id uuid not null references public.employee_profiles(user_id),
 started_at timestamptz not null default now(), ended_at timestamptz, handover_note text,
 check(ended_at is null or ended_at>=started_at)
);
create unique index employee_one_open_shift on public.employee_shifts(employee_id) where ended_at is null;
create index batch_fefo_idx on public.inventory_batches(variant_id,expiry_date,purchase_date,id) where quantity_remaining>0;
create index support_updates_ticket_idx on public.support_updates(ticket_id,created_at);
create index receiving_discrepancy_item_idx on public.receiving_discrepancies(purchase_order_item_id);
alter table private.employee_commands enable row level security;
revoke all on private.employee_commands from public,anon,authenticated;
do $$ declare t text; begin foreach t in array array['order_pick_checks','order_batch_allocations','receiving_discrepancies','support_updates','employee_shifts'] loop
 execute format('alter table public.%I enable row level security',t);
 execute format('revoke all on public.%I from public,anon,authenticated',t);
 execute format('grant select on public.%I to authenticated',t);
end loop; end $$;
create policy pick_check_read on public.order_pick_checks for select to authenticated using((private.has_permission('orders.pick') or private.has_permission('orders.pack')) and exists(select 1 from public.order_items i where i.id=order_item_id and private.can_read_order(i.order_id)));
create policy allocation_read on public.order_batch_allocations for select to authenticated using((private.has_permission('orders.pack') or private.has_permission('inventory.read')) and exists(select 1 from public.order_items i where i.id=order_item_id and private.can_read_order(i.order_id)));
create policy discrepancies_read on public.receiving_discrepancies for select to authenticated using(private.has_permission('suppliers.read'));
create policy support_update_read on public.support_updates for select to authenticated using(exists(select 1 from public.support_tickets t where t.id=ticket_id));
create policy shift_read on public.employee_shifts for select to authenticated using((employee_id=auth.uid() and private.is_portal('employee')) or private.has_permission('employees.read'));
-- No browser writes; verify current database roles, never JWT metadata.
create function private.staff_allowed(p_actor uuid,p_permission text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.profiles p join public.user_roles u on u.user_id=p.id join public.roles r on r.id=u.role_id
 left join public.employee_profiles e on e.user_id=p.id join public.role_permissions rp on rp.role_id=r.id join public.permissions pm on pm.id=rp.permission_id
 where p.id=p_actor and p.is_active and (r.portal='superadmin' or (r.portal='employee' and e.employment_status='active')) and pm.permission_key=p_permission);
$$;
create function private.staff_require(p_actor uuid,p_permission text) returns void language plpgsql security definer set search_path='' as $$ begin
 if not private.staff_allowed(p_actor,p_permission) then raise exception 'Staff permission required' using errcode='42501'; end if;
end $$;
create function private.staff_active(p_actor uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.profiles p join public.user_roles u on u.user_id=p.id join public.roles r on r.id=u.role_id left join public.employee_profiles e on e.user_id=p.id where p.id=p_actor and p.is_active and (r.portal='superadmin' or (r.portal='employee' and e.employment_status='active')));
$$;
create function private.staff_note(p_value text,p_max integer) returns text language plpgsql immutable set search_path='' as $$ begin
 if p_value is null or length(trim(p_value)) not between 1 and p_max then raise exception 'A valid note is required' using errcode='22023'; end if; return trim(p_value);
end $$;
-- Store-local date; expired lots are never allocated. Existing unbatched stock must be reconciled before packing.
create function private.staff_today() returns date language sql stable set search_path='' as $$ select (now() at time zone 'Asia/Kolkata')::date $$;
-- Prevent new tracked reservations above unexpired stock, without silently inventing batches for legacy inventory.
create function private.staff_reservation_guard() returns trigger language plpgsql security definer set search_path='' as $$
declare tracked bigint; sellable bigint; begin
 if new.quantity_reserved>old.quantity_reserved and exists(select 1 from public.inventory_batches where variant_id=new.variant_id) then
 select coalesce(sum(quantity_remaining),0),coalesce(sum(quantity_remaining) filter(where expiry_date is null or expiry_date>=private.staff_today()),0) into tracked,sellable from public.inventory_batches where variant_id=new.variant_id;
 if tracked<>new.quantity_on_hand or new.quantity_reserved>sellable then raise exception 'Batch stock unavailable or unreconciled' using errcode='22023'; end if;
 end if; return new;
end $$;
create trigger employee_reservation_guard before update of quantity_reserved on public.inventory for each row execute function private.staff_reservation_guard();
-- Narrow staff read RPCs: internal stock and order picking need SKU/barcode and batch labels, not purchase costs.
create function public.employee_stock_lookup(p_code text default '',p_limit integer default 100) returns table(variant_id uuid,sku text,barcode text,product_name text,variant_name text,on_hand integer,reserved integer,reorder_level integer,tracked bigint,sellable bigint)
 language plpgsql stable security definer set search_path='' as $$ begin
 if not private.has_permission('inventory.read') then raise exception 'Access denied' using errcode='42501'; end if;
 return query select v.id,v.sku,v.barcode,p.name,v.variant_name,coalesce(i.quantity_on_hand,0),coalesce(i.quantity_reserved,0),coalesce(i.reorder_level,0),coalesce(b.tracked,0),coalesce(b.sellable,0)
 from public.product_variants v join public.products p on p.id=v.product_id left join public.inventory i on i.variant_id=v.id
 left join lateral (select sum(quantity_remaining) tracked,sum(quantity_remaining) filter(where expiry_date is null or expiry_date>=private.staff_today()) sellable from public.inventory_batches where inventory_batches.variant_id=v.id) b on true
 where coalesce(p_code,'')='' or v.sku=p_code or v.barcode=p_code or v.id::text=p_code order by p.name,v.sku limit greatest(1,least(coalesce(p_limit,100),200));
end $$;
create function public.employee_order_pick_list(p_order uuid) returns table(item_id uuid,variant_id uuid,product_name text,sku text,barcode text,quantity integer,picked integer,batches jsonb)
 language plpgsql stable security definer set search_path='' as $$ begin
 if not (private.has_permission('orders.pick') or private.has_permission('orders.pack')) or not private.can_read_order(p_order) then raise exception 'Access denied' using errcode='42501'; end if;
 return query select i.id,i.variant_id,i.product_name_snapshot,i.sku_snapshot,v.barcode,i.quantity,coalesce(c.quantity,0),coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'batch_number',b.batch_number,'expiry_date',b.expiry_date,'quantity',b.quantity_remaining) order by b.expiry_date nulls last,b.purchase_date,b.id) from public.inventory_batches b where b.variant_id=i.variant_id and b.quantity_remaining>0 and (b.expiry_date is null or b.expiry_date>=private.staff_today())),'[]'::jsonb)
 from public.order_items i join public.product_variants v on v.id=i.variant_id left join public.order_pick_checks c on c.order_item_id=i.id where i.order_id=p_order order by i.sku_snapshot;
end $$;
-- Explicit allowlist; no arbitrary table names, SQL, role grants, prices, or online payment changes.
create function public.employee_command(p_actor uuid,p_key uuid,p_command text,p_payload jsonb) returns jsonb
 language plpgsql security definer set search_path='' as $$
declare oldcmd private.employee_commands%rowtype; target uuid; oid uuid; o public.orders%rowtype; ctl private.checkout_control%rowtype; d public.deliveries%rowtype; item public.order_items%rowtype; inv public.inventory%rowtype; batch public.inventory_batches%rowtype; po public.purchase_orders%rowtype; pi public.purchase_order_items%rowtype; ticket public.support_tickets%rowtype; pay public.payments%rowtype; qty integer; remaining integer; take integer; tracked bigint; assignee uuid; reason text; newstatus text; oldstatus text; v_result jsonb; r record; bid uuid; exp date; bnum text; amount bigint; expected_alloc jsonb:='{}'::jsonb; purchase_day date;
begin
 if not private.staff_active(p_actor) then raise exception 'Staff access required' using errcode='42501'; end if;
 if p_key is null or p_command is null or p_payload is null or jsonb_typeof(p_payload)<>'object' or length(p_payload::text)>12000 then raise exception 'Invalid command' using errcode='22023'; end if;
 -- Permissions rechecked even for replay; serialize actor role/account changes with row locks.
 perform 1 from public.profiles where id=p_actor for share; perform 1 from public.user_roles where user_id=p_actor for share; perform 1 from public.employee_profiles where user_id=p_actor for share;
 if not private.staff_active(p_actor) then raise exception 'Staff access required' using errcode='42501'; end if;
 case p_command
 when 'start_pick','pick_item' then perform private.staff_require(p_actor,'orders.pick');
 when 'pack' then perform private.staff_require(p_actor,'orders.pack');
 when 'opening_batch','adjust_stock' then perform private.staff_require(p_actor,'inventory.adjust');
 when 'receive','receiving_note' then perform private.staff_require(p_actor,'inventory.receive');
 when 'assign_delivery' then perform private.staff_require(p_actor,'delivery.assign');
 when 'dispatch','deliver','delivery_failed' then if not (private.staff_allowed(p_actor,'delivery.update') or private.staff_allowed(p_actor,'delivery.assigned') or (p_command='dispatch' and private.staff_allowed(p_actor,'delivery.update_limited'))) then raise exception 'Delivery permission required' using errcode='42501'; end if;
 when 'support_assign' then perform private.staff_require(p_actor,'support.read_all');
 when 'support_update' then if not (private.staff_allowed(p_actor,'support.read_all') or private.staff_allowed(p_actor,'support.assigned')) then raise exception 'Support permission required' using errcode='42501'; end if;
 when 'shift_start','shift_end' then if not exists(select 1 from public.employee_profiles where user_id=p_actor and employment_status='active') then raise exception 'Employee required' using errcode='42501'; end if;
 else raise exception 'Unsupported employee command' using errcode='22023'; end case;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smartmart-employee:'||p_actor::text||':'||p_key::text,0));
 select * into oldcmd from private.employee_commands where actor_id=p_actor and request_key=p_key;
 if found then if oldcmd.command<>p_command or oldcmd.payload<>p_payload then raise exception 'Idempotency key conflict' using errcode='22023'; end if; return oldcmd.result; end if;
 insert into private.employee_commands(actor_id,request_key,command,payload) values(p_actor,p_key,p_command,p_payload);
 target:=(p_payload->>'id')::uuid;
 v_result:=jsonb_build_object('ok',true);
 if p_command in ('start_pick','pick_item','pack','assign_delivery','dispatch','deliver','delivery_failed') then
  oid:=target;
  select * into o from public.orders where id=oid for update;
  if not found then raise exception 'Order unavailable' using errcode='22023'; end if;
  select * into ctl from private.checkout_control where order_id=oid for update;
  if not found or ctl.review_required then raise exception 'Order needs payment review' using errcode='22023'; end if;
  if not ((o.payment_method='cod' and o.payment_status='cod_due') or (o.payment_method<>'cod' and o.payment_status='paid')) then raise exception 'Order payment not eligible' using errcode='22023'; end if;
  select * into d from public.deliveries where order_id=oid for update;
  if not found then raise exception 'Delivery record unavailable' using errcode='22023'; end if;
  oldstatus:=o.status; newstatus:=o.status;
  if p_command in ('start_pick','pick_item','pack') and ctl.reservation_state<>'held' then raise exception 'Order has no held reservation' using errcode='22023'; end if;
  if p_command='start_pick' then
   if o.status<>'confirmed' then raise exception 'Order must be confirmed' using errcode='22023'; end if; newstatus:='picking';
  elsif p_command='pick_item' then
   if o.status<>'picking' then raise exception 'Order must be picking' using errcode='22023'; end if;
   select * into item from public.order_items where id=(p_payload->>'item_id')::uuid and order_id=oid;
   qty:=(p_payload->>'quantity')::integer;
   if not found or qty is null or qty<0 or qty>item.quantity then raise exception 'Invalid picked quantity' using errcode='22023'; end if;
   if nullif(p_payload->>'code','') is not null and not exists(select 1 from public.product_variants v where v.id=item.variant_id and (v.sku=p_payload->>'code' or v.barcode=p_payload->>'code')) then raise exception 'Barcode/SKU mismatch' using errcode='22023'; end if;
   insert into public.order_pick_checks(order_item_id,quantity,actor_id) values(item.id,qty,p_actor) on conflict(order_item_id) do update set quantity=excluded.quantity,actor_id=excluded.actor_id,updated_at=now();
  elsif p_command='pack' then
   if o.status<>'picking' or p_payload->'confirmed' is distinct from 'true'::jsonb or not exists(select 1 from public.order_items where order_id=oid) or exists(select 1 from public.order_items i left join public.order_pick_checks c on c.order_item_id=i.id where i.order_id=oid and c.quantity is distinct from i.quantity) then raise exception 'Verify all item quantities and packing checklist first' using errcode='22023'; end if;
   -- Lock inventory in the same variant order as checkout. Batch writes always lock inventory first.
   for item in select * from public.order_items where order_id=oid order by variant_id loop
    select * into inv from public.inventory where variant_id=item.variant_id for update;
    if not found or inv.quantity_reserved<item.quantity then raise exception 'Reservation invariant violated' using errcode='22023'; end if;
    select coalesce(sum(quantity_remaining),0) into tracked from public.inventory_batches where variant_id=item.variant_id;
    if tracked<>inv.quantity_on_hand then raise exception 'Reconcile opening batches before packing' using errcode='22023'; end if;
    remaining:=item.quantity;
    for batch in select * from public.inventory_batches where variant_id=item.variant_id and quantity_remaining>0 and (expiry_date is null or expiry_date>=private.staff_today()) order by expiry_date nulls last,purchase_date,id for update loop
     take:=least(remaining,batch.quantity_remaining); exit when take=0;
     update public.inventory_batches set quantity_remaining=quantity_remaining-take where id=batch.id;
     insert into public.order_batch_allocations(order_item_id,batch_id,quantity) values(item.id,batch.id,take);
     expected_alloc:=expected_alloc||jsonb_build_object(item.id::text||':'||batch.id::text,take);
     remaining:=remaining-take;
    end loop;
    if remaining<>0 then raise exception 'Insufficient unexpired stock; escalate to manager' using errcode='22023'; end if;
    update public.inventory set quantity_on_hand=quantity_on_hand-item.quantity,quantity_reserved=quantity_reserved-item.quantity where variant_id=item.variant_id;
    insert into public.stock_movements(variant_id,movement_type,quantity_delta,reason,reference_type,reference_id,actor_id) values(item.variant_id,'sale',-item.quantity,'Packed order; FEFO allocation','order',oid,p_actor);
   end loop;
   if p_payload->'allocations' is distinct from expected_alloc then raise exception 'FEFO allocations changed; review and recount before packing' using errcode='22023'; end if;
   update private.checkout_control set reservation_state='consumed' where order_id=oid; newstatus:='packed';
  elsif p_command='assign_delivery' then
   if o.status not in ('confirmed','picking','packed','dispatched') or d.status not in ('unassigned','assigned','failed') then raise exception 'Delivery cannot be assigned' using errcode='22023'; end if;
   assignee:=(p_payload->>'employee_id')::uuid;
   if not private.staff_allowed(assignee,'delivery.assigned') then raise exception 'Choose active delivery staff' using errcode='22023'; end if;
   update public.deliveries set assigned_employee_id=assignee,status='assigned' where id=d.id;
  else
   if not (private.staff_allowed(p_actor,'delivery.update') or (p_command='dispatch' and private.staff_allowed(p_actor,'delivery.update_limited')) or (private.staff_allowed(p_actor,'delivery.assigned') and d.assigned_employee_id=p_actor)) then raise exception 'Delivery not assigned to you' using errcode='42501'; end if;
   if ctl.reservation_state<>'consumed' then raise exception 'Pack the order first' using errcode='22023'; end if;
   if p_command='dispatch' then
    if o.status not in ('packed','dispatched') or d.status<>'assigned' or not private.staff_allowed(d.assigned_employee_id,'delivery.assigned') then raise exception 'Packed order and active assignee required' using errcode='22023'; end if;
    if exists(select 1 from public.order_batch_allocations a join public.order_items i on i.id=a.order_item_id join public.inventory_batches b on b.id=a.batch_id where i.order_id=oid and b.expiry_date<private.staff_today()) then raise exception 'Packed batch expired; manual recovery required' using errcode='22023'; end if;
    update public.deliveries set status='dispatched',dispatched_at=now() where id=d.id; newstatus:='dispatched';
   elsif p_command='delivery_failed' then
    if o.status<>'dispatched' or d.status<>'dispatched' then raise exception 'Order not dispatched' using errcode='22023'; end if;
    reason:=private.staff_note(p_payload->>'note',500); update public.deliveries set status='failed',delivery_notes=reason where id=d.id;
    insert into public.order_status_events(order_id,previous_status,new_status,actor_id,note) values(oid,o.status,o.status,p_actor,'Delivery attempt unsuccessful; staff review required');
    insert into public.notifications(user_id,type,title,body) values(o.customer_id,'order','Delivery update','Delivery attempt unsuccessful. Staff will review the next steps.');
   else
    if o.status<>'dispatched' or d.status<>'dispatched' then raise exception 'Order not dispatched' using errcode='22023'; end if;
    reason:=private.staff_note(p_payload->>'note',500);
    if exists(select 1 from public.order_batch_allocations a join public.order_items i on i.id=a.order_item_id join public.inventory_batches b on b.id=a.batch_id where i.order_id=oid and b.expiry_date<private.staff_today()) then raise exception 'Packed batch expired; manual recovery required' using errcode='22023'; end if;
    if o.payment_method='cod' then
     amount:=(p_payload->>'cash_minor')::bigint;
     if amount is distinct from o.total_minor then raise exception 'Actual cash must equal outstanding order total' using errcode='22023'; end if;
     select * into pay from public.payments where order_id=oid and provider='cod' for update;
     if not found or pay.status<>'pending' or pay.amount_minor<>amount then raise exception 'COD payment mismatch' using errcode='22023'; end if;
     update public.payments set status='paid',verified_at=now(),provider_payment_id='cod-'||oid::text where id=pay.id;
     insert into public.payment_events(payment_id,provider,provider_event_id,event_type,verification_status) values(pay.id,'cod','cod-'||oid::text,'cash_recorded_by_staff','verified');
     update public.orders set payment_status='paid' where id=oid;
    elsif p_payload ? 'cash_minor' then raise exception 'Online orders cannot accept COD' using errcode='22023'; end if;
    update public.deliveries set status='delivered',delivered_at=now(),delivery_notes=reason where id=d.id; newstatus:='delivered';
   end if;
  end if;
  if newstatus<>oldstatus then
   update public.orders set status=newstatus where id=oid;
   insert into public.order_status_events(order_id,previous_status,new_status,actor_id,note) values(oid,oldstatus,newstatus,p_actor,'Employee fulfillment');
   insert into public.notifications(user_id,type,title,body) values(o.customer_id,'order','Order update','Order '||o.order_number||': '||newstatus);
  end if;
  v_result:=v_result||jsonb_build_object('order_id',oid,'status',newstatus);
 elsif p_command in ('opening_batch','adjust_stock','receive','receiving_note') then
  if p_command in ('receive','receiving_note') then
   select * into pi from public.purchase_order_items where id=target;
   if not found then raise exception 'Purchase item unavailable' using errcode='22023'; end if;
   select * into po from public.purchase_orders where id=pi.purchase_order_id for update;
   select * into pi from public.purchase_order_items where id=target for update;
   if po.status not in ('ordered','partially_received') then raise exception 'Purchase order is not open' using errcode='22023'; end if;
   if p_command='receiving_note' then
    reason:=private.staff_note(p_payload->>'note',1000); insert into public.receiving_discrepancies(purchase_order_item_id,note,actor_id) values(target,reason,p_actor);
   end if;
  end if;
  if p_command<>'receiving_note' then
   if p_command='receive' then bid:=pi.variant_id; else bid:=target; end if;
   if bid is null or not exists(select 1 from public.product_variants where id=bid) then raise exception 'Variant unavailable' using errcode='22023'; end if;
   qty:=(p_payload->>'quantity')::integer; reason:=private.staff_note(p_payload->>'note',500);
   if qty is null or qty=0 or qty not between -100000 and 100000 or (p_command<>'adjust_stock' and qty<0) then raise exception 'Invalid stock quantity' using errcode='22023'; end if;
   insert into public.inventory(variant_id) values(bid) on conflict(variant_id) do nothing;
   select * into inv from public.inventory where variant_id=bid for update;
   select coalesce(sum(quantity_remaining),0) into tracked from public.inventory_batches where variant_id=bid;
   if p_command='opening_batch' then
    if qty>inv.quantity_on_hand-tracked then raise exception 'Opening batch exceeds untracked stock' using errcode='22023'; end if;
   elsif tracked<>inv.quantity_on_hand then raise exception 'Reconcile opening stock first' using errcode='22023'; end if;
   if p_command='receive' and qty>pi.quantity_ordered-pi.quantity_received then raise exception 'Receipt exceeds ordered remainder; record discrepancy' using errcode='22023'; end if;
   if qty>0 then
    bnum:=private.staff_note(p_payload->>'batch_number',100); exp:=nullif(p_payload->>'expiry_date','')::date;
    purchase_day:=case when p_command='opening_batch' then nullif(p_payload->>'purchase_date','')::date else private.staff_today() end;
    if purchase_day is null or purchase_day>private.staff_today() or exp<purchase_day or (p_command<>'opening_batch' and exp<private.staff_today()) or (exp is null and exists(select 1 from public.product_variants v join public.products p on p.id=v.product_id where v.id=bid and p.product_type='fresh')) then raise exception 'Valid expiry required for fresh stock; expired receipts rejected' using errcode='22023'; end if;
    insert into public.inventory_batches(variant_id,batch_number,quantity_received,quantity_remaining,purchase_date,expiry_date,supplier_id) values(bid,bnum,qty,qty,purchase_day,exp,case when p_command='receive' then po.supplier_id else null end);
   else
    select * into batch from public.inventory_batches where id=(p_payload->>'batch_id')::uuid and variant_id=bid for update;
    if not found or batch.quantity_remaining< -qty or inv.quantity_on_hand+qty<inv.quantity_reserved then raise exception 'Adjustment would consume reserved or unavailable stock' using errcode='22023'; end if;
    -- Do not remove sellable units that back existing reservations.
    if (batch.expiry_date is null or batch.expiry_date>=private.staff_today()) and (select coalesce(sum(quantity_remaining),0) from public.inventory_batches where variant_id=bid and (expiry_date is null or expiry_date>=private.staff_today()))+qty<inv.quantity_reserved then raise exception 'Adjustment would consume sellable reserved stock' using errcode='22023'; end if;
    update public.inventory_batches set quantity_remaining=quantity_remaining+qty where id=batch.id;
   end if;
   if p_command<>'opening_batch' then
    update public.inventory set quantity_on_hand=quantity_on_hand+qty where variant_id=bid;
    insert into public.stock_movements(variant_id,movement_type,quantity_delta,reason,reference_type,reference_id,actor_id) values(bid,case when p_command='receive' then 'receipt' else 'adjustment' end,qty,reason,case when p_command='receive' then 'purchase_order' else 'employee_command' end,case when p_command='receive' then po.id else p_key end,p_actor);
   end if;
   if p_command='receive' then
    update public.purchase_order_items set quantity_received=quantity_received+qty where id=target;
    update public.purchase_orders set status=case when exists(select 1 from public.purchase_order_items where purchase_order_id=po.id and quantity_received<quantity_ordered) then 'partially_received' else 'received' end where id=po.id;
   end if;
   v_result:=v_result||jsonb_build_object('variant_id',bid,'quantity',qty);
  end if;
 elsif p_command in ('support_assign','support_update') then
  select * into ticket from public.support_tickets where id=target for update;
  if not found then raise exception 'Ticket unavailable' using errcode='22023'; end if;
  if p_command='support_assign' then
   assignee:=(p_payload->>'employee_id')::uuid;
   if ticket.status in ('resolved','closed') or not private.staff_allowed(assignee,'support.assigned') then raise exception 'Choose active support staff for an open ticket' using errcode='22023'; end if;
   update public.support_tickets set assigned_employee_id=assignee where id=target;
  else
   if not (private.staff_allowed(p_actor,'support.read_all') or (private.staff_allowed(p_actor,'support.assigned') and ticket.assigned_employee_id=p_actor)) then raise exception 'Ticket not assigned to you' using errcode='42501'; end if;
   newstatus:=p_payload->>'status'; reason:=private.staff_note(p_payload->>'note',2000);
   if not coalesce((ticket.status='open' and newstatus in ('open','in_progress')) or (ticket.status='in_progress' and newstatus in ('in_progress','resolved')) or (ticket.status='resolved' and newstatus='closed' and private.staff_allowed(p_actor,'support.read_all')),false) then raise exception 'Invalid support transition' using errcode='22023'; end if;
   insert into public.support_updates(ticket_id,actor_id,message) values(target,p_actor,reason);
   update public.support_tickets set status=newstatus where id=target;
   insert into public.notifications(user_id,type,title,body) values(ticket.customer_id,'support','Support ticket updated','Your support request status: '||newstatus);
  end if;
 elsif p_command='shift_start' then
  insert into public.employee_shifts(employee_id) values(p_actor) returning id into target;
 elsif p_command='shift_end' then
  reason:=private.staff_note(p_payload->>'note',1000);
  update public.employee_shifts set ended_at=now(),handover_note=reason where id=target and employee_id=p_actor and ended_at is null;
  if not found then raise exception 'No matching open shift' using errcode='22023'; end if;
 end if;
 insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata) values(p_actor,'employee.'||p_command,'employee_operation',coalesce(target::text,p_actor::text),jsonb_build_object('request_key',p_key,'result',v_result)||jsonb_strip_nulls(jsonb_build_object('item_id',p_payload->'item_id','quantity',p_payload->'quantity','employee_id',p_payload->'employee_id','cash_minor',p_payload->'cash_minor','batch_id',p_payload->'batch_id'))||case when p_command='opening_batch' then jsonb_build_object('batch_number',bnum,'reason',reason) else '{}'::jsonb end);
 update private.employee_commands c set result=v_result where c.actor_id=p_actor and c.request_key=p_key;
 return v_result;
end $$;
-- Customer support creation is ownership checked; no staff privileges or arbitrary customer ID supplied.
create function public.employee_create_support(p_actor uuid,p_key uuid,p_subject text,p_description text,p_order uuid default null) returns uuid language plpgsql security definer set search_path='' as $$
declare payload jsonb; cmd private.employee_commands%rowtype; tid uuid; begin
 if not private.checkout_customer(p_actor) then raise exception 'Customer required' using errcode='42501'; end if;
 if p_key is null or (p_order is not null and not exists(select 1 from public.orders where id=p_order and customer_id=p_actor)) then raise exception 'Invalid support request' using errcode='42501'; end if;
 payload:=jsonb_build_object('subject',private.staff_note(p_subject,200),'description',private.staff_note(p_description,5000),'order_id',p_order);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smartmart-employee:'||p_actor::text||':'||p_key::text,0));
 select * into cmd from private.employee_commands where actor_id=p_actor and request_key=p_key;
 if found then if cmd.command<>'customer_support' or cmd.payload<>payload then raise exception 'Idempotency key conflict' using errcode='22023'; end if; return (cmd.result->>'id')::uuid; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smartmart-support:'||p_actor::text,0));
 if (select count(*) from public.support_tickets where customer_id=p_actor and created_at>now()-interval '1 day')>=10 then raise exception 'Daily support limit reached' using errcode='22023'; end if;
 insert into public.support_tickets(customer_id,order_id,subject,description) values(p_actor,p_order,p_subject,p_description) returning id into tid;
 insert into private.employee_commands(actor_id,request_key,command,payload,result) values(p_actor,p_key,'customer_support',payload,jsonb_build_object('id',tid)); return tid;
end $$;
revoke all on function private.staff_allowed(uuid,text),private.staff_require(uuid,text),private.staff_active(uuid),private.staff_note(text,integer),private.staff_today(),private.staff_reservation_guard() from public,anon,authenticated;
revoke all on function public.employee_command(uuid,uuid,text,jsonb),public.employee_create_support(uuid,uuid,text,text,uuid),public.employee_stock_lookup(text,integer),public.employee_order_pick_list(uuid) from public,anon,authenticated;
grant execute on function public.employee_command(uuid,uuid,text,jsonb),public.employee_create_support(uuid,uuid,text,text,uuid) to service_role;
grant execute on function public.employee_stock_lookup(text,integer),public.employee_order_pick_list(uuid) to authenticated;
-- Aggregate shift activity only, no customer addresses, payment references or staff notes.
create function public.employee_shift_summary(p_shift uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s public.employee_shifts%rowtype; begin
 select * into s from public.employee_shifts where id=p_shift;
 if not found or not ((s.employee_id=auth.uid() and private.is_portal('employee')) or private.has_permission('employees.read')) then raise exception 'Access denied' using errcode='42501'; end if;
 return coalesce((select jsonb_object_agg(action,n) from (select action,count(*) n from public.audit_logs where actor_id=s.employee_id and action like 'employee.%' and created_at>=s.started_at and created_at<=coalesce(s.ended_at,now()) group by action) a),'{}'::jsonb);
end $$;
revoke all on function public.employee_shift_summary(uuid) from public,anon,authenticated;
grant execute on function public.employee_shift_summary(uuid) to authenticated;
revoke select on public.support_updates from authenticated;
grant select(id,ticket_id,message,created_at) on public.support_updates to authenticated;
