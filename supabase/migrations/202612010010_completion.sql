-- Phase 10 additive completion migration:
-- Preserves migrations 0001-0009 byte-for-byte.
-- Adds return inspection/restock, COD refunds, paid pre-pack cancellation,
-- loyalty redemption & reversal, GST tax rules & invoices, bulk catalog import,
-- stock counts, notification delivery log, and expanded BI analytics.

-- 1. Tax categories & GST invoice extensions
create table if not exists public.tax_categories (
 code text primary key check(code ~ '^[a-z0-9_]{2,40}$'),
 label text not null check(length(trim(label)) between 1 and 120),
 hsn_code text not null default '' check(length(hsn_code) <= 20),
 gst_bps integer not null check(gst_bps between 0 and 2800),
 tax_inclusive boolean not null default true,
 updated_at timestamptz not null default now()
);
alter table public.tax_categories enable row level security;
revoke all on public.tax_categories from public, anon, authenticated;
grant select on public.tax_categories to anon, authenticated;
create policy tax_categories_read on public.tax_categories for select to anon, authenticated using(true);

insert into public.tax_categories(code, label, hsn_code, gst_bps, tax_inclusive) values
 ('unconfigured', 'Unconfigured (0% default)', '', 0, true),
 ('gst_0', 'GST 0% (Exempt staples)', '1006', 0, true),
 ('gst_5', 'GST 5% (Essential packaged)', '0401', 500, true),
 ('gst_12', 'GST 12% (Processed foods)', '2106', 1200, true),
 ('gst_18', 'GST 18% (Household & personal)', '3401', 1800, true),
 ('gst_28', 'GST 28% (Luxury / aerated)', '2202', 2800, true)
on conflict(code) do nothing;

alter table public.product_variants add column if not exists hsn_code text check(hsn_code is null or length(hsn_code) <= 20);
grant select(hsn_code) on public.product_variants to anon, authenticated;

alter table public.invoices add column if not exists gstin_snapshot text;
alter table public.invoices add column if not exists tax_breakdown jsonb not null default '{}'::jsonb;
alter table public.invoices add column if not exists invoice_items jsonb not null default '[]'::jsonb;
alter table public.invoices add column if not exists rounding_minor bigint not null default 0;
alter table public.invoices add column if not exists state_match boolean not null default true;

create sequence if not exists private.invoice_number_seq;
revoke all on sequence private.invoice_number_seq from public, anon, authenticated;

create function public.admin_upsert_tax_category(
 p_actor uuid, p_code text, p_label text, p_hsn text, p_gst_bps integer, p_inclusive boolean
) returns text language plpgsql security definer set search_path='' as $$
begin
 perform private.admin_require(p_actor);
 if p_code is null or p_code !~ '^[a-z0-9_]{2,40}$' then raise exception 'Invalid tax code' using errcode='22023'; end if;
 if p_gst_bps is null or p_gst_bps not between 0 and 2800 then raise exception 'GST basis points must be 0..2800' using errcode='22023'; end if;
 insert into public.tax_categories(code, label, hsn_code, gst_bps, tax_inclusive)
 values(p_code, private.staff_note(p_label, 120), left(trim(coalesce(p_hsn,'')), 20), p_gst_bps, coalesce(p_inclusive, true))
 on conflict(code) do update set label=excluded.label, hsn_code=excluded.hsn_code, gst_bps=excluded.gst_bps, tax_inclusive=excluded.tax_inclusive, updated_at=now();
 insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
 values(p_actor, 'admin.tax_category', 'tax_category', p_code, jsonb_build_object('gst_bps', p_gst_bps, 'tax_inclusive', coalesce(p_inclusive, true)));
 return p_code;
end $$;

create function public.generate_gst_invoice(p_actor uuid, p_order uuid) returns jsonb
 language plpgsql security definer set search_path='' as $$
declare
 o public.orders%rowtype;
 existing public.invoices%rowtype;
 store_gstin text;
 store_state text;
 store_name text;
 store_addr text;
 ship_state text;
 intra_state boolean;
 item record;
 tax_bps integer;
 tax_inc boolean;
 hsn text;
 taxable bigint;
 gst bigint;
 cgst bigint;
 sgst bigint;
 igst bigint;
 total_taxable bigint := 0;
 total_cgst bigint := 0;
 total_sgst bigint := 0;
 total_igst bigint := 0;
 lines jsonb := '[]'::jsonb;
 inv_no text;
 breakdown jsonb;
begin
 select * into o from public.orders where id = p_order for update;
 if not found then raise exception 'Order not found' using errcode='42501'; end if;
 if not ((o.customer_id = p_actor and private.checkout_customer(p_actor)) or private.staff_allowed(p_actor, 'payments.read')) then
  raise exception 'Access denied' using errcode='42501';
 end if;
 if o.status not in ('confirmed','picking','packed','dispatched','delivered') then
  raise exception 'Invoice requires confirmed or fulfilled order' using errcode='22023';
 end if;
 select * into existing from public.invoices where order_id = p_order;
 if found then return to_jsonb(existing); end if;

 select value #>> '{}' into store_gstin from public.application_settings where key = 'store.gstin';
 select value #>> '{}' into store_state from public.application_settings where key = 'store.state_code';
 select value #>> '{}' into store_name from public.application_settings where key = 'store.name';
 select value #>> '{}' into store_addr from public.application_settings where key = 'store.address';

 ship_state := lower(trim(coalesce(o.shipping_address_snapshot->>'state', '')));
 intra_state := (coalesce(trim(store_state), '') = '' or ship_state = '' or lower(trim(store_state)) = ship_state);

 for item in
  select oi.*, v.tax_category, v.hsn_code as variant_hsn, tc.gst_bps, tc.tax_inclusive, tc.hsn_code as cat_hsn
  from public.order_items oi
  join public.product_variants v on v.id = oi.variant_id
  left join public.tax_categories tc on tc.code = v.tax_category
  where oi.order_id = p_order
  order by oi.sku_snapshot, oi.id
 loop
  tax_bps := coalesce(item.gst_bps, 0);
  tax_inc := coalesce(item.tax_inclusive, true);
  hsn := coalesce(nullif(trim(item.variant_hsn), ''), nullif(trim(item.cat_hsn), ''), '');
  if tax_bps = 0 then
   taxable := item.line_total_minor;
   gst := 0;
  elsif tax_inc then
   taxable := ((item.line_total_minor * 10000) + ((10000 + tax_bps) / 2)) / (10000 + tax_bps);
   gst := item.line_total_minor - taxable;
  else
   taxable := item.line_total_minor;
   gst := ((taxable * tax_bps) + 5000) / 10000;
  end if;
  if intra_state then
   cgst := gst / 2;
   sgst := gst - cgst;
   igst := 0;
  else
   cgst := 0;
   sgst := 0;
   igst := gst;
  end if;
  total_taxable := total_taxable + taxable;
  total_cgst := total_cgst + cgst;
  total_sgst := total_sgst + sgst;
  total_igst := total_igst + igst;
  lines := lines || jsonb_build_array(jsonb_build_object(
   'order_item_id', item.id,
   'name', item.product_name_snapshot,
   'sku', item.sku_snapshot,
   'hsn_code', hsn,
   'quantity', item.quantity,
   'gst_bps', tax_bps,
   'taxable_minor', taxable,
   'cgst_minor', cgst,
   'sgst_minor', sgst,
   'igst_minor', igst,
   'line_total_minor', item.line_total_minor
  ));
 end loop;

 inv_no := 'INV-' || to_char(now() at time zone 'Asia/Kolkata', 'YYYY') || '-' || lpad(nextval('private.invoice_number_seq'::regclass)::text, 6, '0');
 breakdown := jsonb_build_object(
  'store_name', coalesce(store_name, 'SmartMart'),
  'store_address', coalesce(store_addr, ''),
  'store_gstin', coalesce(store_gstin, ''),
  'store_state', coalesce(store_state, ''),
  'intra_state', intra_state,
  'taxable_minor', total_taxable,
  'cgst_minor', total_cgst,
  'sgst_minor', total_sgst,
  'igst_minor', total_igst,
  'delivery_fee_minor', o.delivery_fee_minor,
  'discount_minor', o.discount_minor,
  'disclaimer', 'Tax classification and GSTIN settings must be verified by a qualified accountant before production billing.'
 );

 insert into public.invoices(
  order_id, invoice_number, invoice_date, subtotal_minor, tax_minor, total_minor,
  gstin_snapshot, tax_breakdown, invoice_items, rounding_minor, state_match
 ) values (
  o.id, inv_no, private.staff_today(), total_taxable, total_cgst + total_sgst + total_igst, o.total_minor,
  store_gstin, breakdown, lines, 0, intra_state
 ) returning * into existing;

 insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
 values(p_actor, 'invoice.generated', 'invoice', existing.id::text, jsonb_build_object('order_id', o.id, 'invoice_number', inv_no));
 return to_jsonb(existing);
end $$;

-- 2. Return inspection, physical receipt, stock restoration, COD refund, loyalty reversal & paid cancellation
create table if not exists public.return_inspections (
 return_request_id uuid primary key references public.return_requests(id) on delete cascade,
 inspector_id uuid not null references public.profiles(id),
 condition text not null check(condition in ('unopened_resellable','opened_damaged','expired','missing')),
 restock_quantity integer not null default 0 check(restock_quantity >= 0),
 waste_quantity integer not null default 0 check(waste_quantity >= 0),
 refund_amount_minor bigint not null default 0 check(refund_amount_minor >= 0),
 notes text not null check(length(trim(notes)) between 1 and 1000),
 inspected_at timestamptz not null default now()
);
alter table public.return_inspections enable row level security;
revoke all on public.return_inspections from public, anon, authenticated;
grant select on public.return_inspections to authenticated;
create policy return_inspection_read on public.return_inspections for select to authenticated
 using(
  private.has_permission('refunds.manage')
  or private.has_permission('inventory.adjust')
  or exists(select 1 from public.return_requests rr where rr.id = return_request_id and private.owns_order(rr.order_id))
 );

create function private.reverse_order_loyalty(p_order uuid, p_customer uuid, p_ref uuid, p_refund_minor bigint, p_order_total bigint)
 returns bigint language plpgsql security definer set search_path='' as $$
declare
 acc public.loyalty_accounts%rowtype;
 earned bigint;
 rev bigint;
begin
 if p_refund_minor <= 0 or p_order_total <= 0 then return 0; end if;
 if not exists(select 1 from private.loyalty_awards where order_id = p_order and customer_id = p_customer and kind = 'purchase') then return 0; end if;
 select * into acc from public.loyalty_accounts where customer_id = p_customer for update;
 if not found or acc.balance_points <= 0 then return 0; end if;
 if exists(select 1 from public.loyalty_transactions where loyalty_account_id = acc.id and transaction_type = 'reversal' and reference_id = p_ref) then return 0; end if;
 select coalesce(sum(points_delta), 0) into earned from public.loyalty_transactions where loyalty_account_id = acc.id and transaction_type = 'purchase' and reference_id = p_order;
 if earned <= 0 then return 0; end if;
 rev := least(acc.balance_points, greatest(1, floor(earned::numeric * p_refund_minor / p_order_total)::bigint));
 if rev <= 0 then return 0; end if;
 update public.loyalty_accounts set balance_points = balance_points - rev where id = acc.id;
 insert into public.loyalty_transactions(loyalty_account_id, points_delta, transaction_type, reference_id) values(acc.id, -rev, 'reversal', p_ref);
 insert into public.notifications(user_id, type, title, body) values(p_customer, 'loyalty', 'Loyalty points adjusted', rev::text || ' points reversed due to order refund.');
 return rev;
end $$;

create function public.admin_process_return(
 p_actor uuid, p_key uuid, p_return uuid, p_action text,
 p_condition text default null, p_restock integer default 0, p_refund_minor bigint default 0, p_notes text default ''
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 oldcmd private.admin_commands%rowtype;
 payload jsonb;
 rr public.return_requests%rowtype;
 o public.orders%rowtype;
 oi public.order_items%rowtype;
 p public.payments%rowtype;
 inv public.inventory%rowtype;
 alloc record;
 rem integer;
 room integer;
 waste_qty integer := 0;
 used_refund bigint;
 total_succeeded bigint;
 new_refund_id uuid;
 rev_points bigint := 0;
 outval jsonb;
begin
 perform private.staff_require(p_actor, 'refunds.manage');
 if p_key is null or p_return is null or p_action not in ('receive','inspect') then
  raise exception 'Invalid return operation' using errcode='22023';
 end if;
 payload := jsonb_build_object('return', p_return, 'action', p_action, 'condition', p_condition, 'restock', coalesce(p_restock,0), 'refund_minor', coalesce(p_refund_minor,0), 'notes', trim(coalesce(p_notes,'')));
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('admin:' || p_actor::text || ':' || p_key::text, 0));
 select * into oldcmd from private.admin_commands where actor_id = p_actor and request_key = p_key;
 if found then
  if oldcmd.command <> 'process_return' or oldcmd.payload <> payload then raise exception 'Retry key payload mismatch' using errcode='22023'; end if;
  return oldcmd.result;
 end if;

 select * into rr from public.return_requests where id = p_return for update;
 if not found then raise exception 'Return request not found' using errcode='22023'; end if;
 select * into o from public.orders where id = rr.order_id for update;
 select * into oi from public.order_items where id = rr.order_item_id;

 if p_action = 'receive' then
  if rr.status <> 'approved' then raise exception 'Approved return required before physical receipt' using errcode='22023'; end if;
  update public.return_requests set status = 'received' where id = rr.id;
  insert into public.notifications(user_id, type, title, body) values(o.customer_id, 'return', 'Return received', 'Returned items physically received; pending quality inspection.');
  outval := jsonb_build_object('id', rr.id, 'status', 'received');
 else
  if rr.status <> 'received' then raise exception 'Physical receipt required before inspection' using errcode='22023'; end if;
  if p_condition is null or p_condition not in ('unopened_resellable','opened_damaged','expired','missing') then
   raise exception 'Valid inspection condition required' using errcode='22023';
  end if;
  if p_restock is null or p_restock < 0 or p_restock > rr.quantity then
   raise exception 'Invalid restock quantity' using errcode='22023';
  end if;
  if p_restock > 0 and p_condition <> 'unopened_resellable' then
   raise exception 'Only unopened resellable items may be restocked' using errcode='22023';
  end if;
  if p_refund_minor is null or p_refund_minor < 0 or p_refund_minor > oi.line_total_minor then
   raise exception 'Refund cannot exceed ordered item total' using errcode='22023';
  end if;
  waste_qty := rr.quantity - p_restock;
  p_notes := private.staff_note(p_notes, 1000);

  if p_restock > 0 then
   select * into inv from public.inventory where variant_id = oi.variant_id for update;
   rem := p_restock;
   for alloc in
    select a.batch_id, a.quantity as alloc_qty, b.expiry_date, b.quantity_received, b.quantity_remaining
    from public.order_batch_allocations a
    join public.inventory_batches b on b.id = a.batch_id
    where a.order_item_id = oi.id
    order by b.expiry_date desc nulls first, b.id
    for update of b
   loop
    if alloc.expiry_date is null or alloc.expiry_date >= private.staff_today() then
     room := least(rem, alloc.quantity_received - alloc.quantity_remaining, alloc.alloc_qty);
     if room > 0 then
      update public.inventory_batches set quantity_remaining = quantity_remaining + room where id = alloc.batch_id;
      rem := rem - room;
     end if;
    end if;
    exit when rem = 0;
   end loop;
   if rem > 0 then
    raise exception 'Only unexpired originally allocated units can be restocked' using errcode='22023';
   end if;
   update public.inventory set quantity_on_hand = quantity_on_hand + p_restock where variant_id = oi.variant_id;
   insert into public.stock_movements(variant_id, movement_type, quantity_delta, reason, reference_type, reference_id, actor_id)
   values(oi.variant_id, 'return', p_restock, 'Return inspection restock: ' || p_notes, 'return', rr.id, p_actor);
  end if;

  if p_refund_minor > 0 then
   select * into p from public.payments where order_id = o.id and provider = o.payment_method for update;
   if not found or p.status not in ('paid','partially_refunded') then
    raise exception 'Eligible paid payment required for refund' using errcode='22023';
   end if;
   select coalesce(sum(amount_minor), 0) into used_refund from public.refunds where payment_id = p.id and status in ('requested','processing','succeeded');
   if used_refund + p_refund_minor > p.amount_minor then
    raise exception 'Refund exceeds remaining refundable balance' using errcode='22023';
   end if;
   if o.payment_method = 'cod' then
    insert into public.refunds(payment_id, order_id, idempotency_key, amount_minor, status, reason, requested_by)
    values(p.id, o.id, 'return-' || rr.id::text, p_refund_minor, 'succeeded', 'Staff-attested COD return refund: ' || left(p_notes, 400), p_actor)
    returning id into new_refund_id;
    update public.refunds set provider_refund_id = 'cod_refund_' || new_refund_id::text where id = new_refund_id;
    select coalesce(sum(amount_minor), 0) into total_succeeded from public.refunds where payment_id = p.id and status = 'succeeded';
    update public.payments set status = case when total_succeeded = p.amount_minor then 'refunded' else 'partially_refunded' end where id = p.id;
    update public.orders set payment_status = case when total_succeeded = p.amount_minor then 'refunded' else 'partially_refunded' end where id = o.id;
    rev_points := private.reverse_order_loyalty(o.id, o.customer_id, rr.id, p_refund_minor, o.total_minor);
   end if;
  end if;

  insert into public.return_inspections(return_request_id, inspector_id, condition, restock_quantity, waste_quantity, refund_amount_minor, notes)
  values(rr.id, p_actor, p_condition, p_restock, waste_qty, p_refund_minor, p_notes);
  update public.return_requests set status = 'closed' where id = rr.id;
  insert into public.notifications(user_id, type, title, body)
  values(o.customer_id, 'return', 'Return inspection completed',
   case
    when p_refund_minor > 0 and o.payment_method = 'cod' then 'Return inspected; COD refund recorded.'
    when p_refund_minor > 0 then 'Return inspected; gateway refund queued for admin verification.'
    else 'Return inspected and closed.'
   end);
  outval := jsonb_build_object('id', rr.id, 'status', 'closed', 'restocked', p_restock, 'waste', waste_qty, 'refund_id', new_refund_id, 'loyalty_reversed', rev_points);
 end if;

 insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata)
 values(p_actor, 'admin.return.' || p_action, 'return', rr.id::text, outval);
 insert into private.admin_commands values(p_actor, p_key, 'process_return', payload, outval, now());
 return outval;
end $$;

create function public.admin_cancel_paid_order(p_actor uuid, p_key uuid, p_order uuid, p_reason text)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare
 oldcmd private.admin_commands%rowtype;
 payload jsonb;
 o public.orders%rowtype;
 ctl private.checkout_control%rowtype;
 item record;
 outval jsonb;
begin
 perform private.staff_require(p_actor, 'refunds.manage');
 p_reason := private.staff_note(p_reason, 500);
 if p_key is null or p_order is null then raise exception 'Invalid cancellation request' using errcode='22023'; end if;
 payload := jsonb_build_object('order', p_order, 'reason', p_reason);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('admin:' || p_actor::text || ':' || p_key::text, 0));
 select * into oldcmd from private.admin_commands where actor_id = p_actor and request_key = p_key;
 if found then
  if oldcmd.command <> 'cancel_paid_order' or oldcmd.payload <> payload then raise exception 'Retry key payload mismatch' using errcode='22023'; end if;
  return oldcmd.result;
 end if;

 select * into o from public.orders where id = p_order for update;
 if not found then raise exception 'Order not found' using errcode='22023'; end if;
 select * into ctl from private.checkout_control where order_id = o.id for update;
 if not found or ctl.reservation_state <> 'held' or o.status not in ('confirmed','picking') or o.payment_status <> 'paid' or o.payment_method = 'cod' then
  raise exception 'Only pre-pack paid online orders with held stock may be cancelled here' using errcode='22023';
 end if;

 perform 1 from public.delivery_slots where id = o.delivery_slot_id for update;
 if o.coupon_id is not null then perform 1 from public.coupons where id = o.coupon_id for update; end if;
 for item in select variant_id, quantity from public.order_items where order_id = o.id order by variant_id loop
  update public.inventory set quantity_reserved = quantity_reserved - item.quantity where variant_id = item.variant_id and quantity_reserved >= item.quantity;
  if not found then raise exception 'Reservation invariant violated'; end if;
  insert into public.stock_movements(variant_id, movement_type, quantity_delta, reason, reference_type, reference_id, actor_id)
  values(item.variant_id, 'release', -item.quantity, 'Admin paid order cancellation: ' || left(p_reason, 200), 'order', o.id, p_actor);
 end loop;
 update public.delivery_slots set reserved_count = reserved_count - 1 where id = o.delivery_slot_id and reserved_count > 0;
 delete from public.coupon_redemptions where order_id = o.id;
 update private.checkout_control set reservation_state = 'released' where order_id = o.id;
 update public.orders set status = 'cancelled' where id = o.id;
 update public.deliveries set status = 'cancelled', assigned_employee_id = null where order_id = o.id;
 insert into public.order_status_events(order_id, previous_status, new_status, actor_id, note)
 values(o.id, o.status, 'cancelled', p_actor, 'Admin paid cancellation before packing: ' || p_reason);
 insert into public.notifications(user_id, type, title, body)
 values(o.customer_id, 'order', 'Order cancelled', 'Your paid order was cancelled before packing. Initiate or verify refund through support/admin.');

 outval := jsonb_build_object('order_id', o.id, 'status', 'cancelled', 'reservation_state', 'released');
 insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata) values(p_actor, 'admin.cancel_paid_order', 'order', o.id::text, outval);
 insert into private.admin_commands values(p_actor, p_key, 'cancel_paid_order', payload, outval, now());
 return outval;
end $$;

create function public.admin_cancelled_refund_begin(p_actor uuid, p_payment uuid, p_key uuid, p_amount bigint, p_reason text)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare p public.payments%rowtype; o public.orders%rowtype; r public.refunds%rowtype; used bigint; begin
 perform private.admin_require(p_actor); p_reason := private.staff_note(p_reason, 500);
 if p_key is null or p_amount is null or p_amount <= 0 then raise exception 'Invalid refund amount'; end if;
 select * into p from public.payments where id = p_payment; if not found then raise exception 'Payment not found'; end if;
 select * into o from public.orders where id = p.order_id for update;
 perform 1 from private.checkout_control where order_id = o.id for update;
 select * into p from public.payments where id = p_payment for update;
 select * into r from public.refunds where payment_id = p_payment and idempotency_key = p_key::text;
 if found then
  if r.amount_minor <> p_amount or r.reason <> p_reason then raise exception 'Refund retry mismatch' using errcode='22023'; end if;
 else
  if not ((o.status = 'delivered' and exists(select 1 from private.checkout_control where order_id=o.id and reservation_state='consumed' and not review_required)) or (o.status = 'cancelled' and exists(select 1 from private.checkout_control where order_id=o.id and reservation_state='released' and not review_required)))
   or p.status not in ('paid','partially_refunded') or p.provider not in ('mock','razorpay') or p.provider_payment_id is null or p.verified_at is null or p.amount_minor <> o.total_minor or o.payment_method <> p.provider then
   raise exception 'Payment not eligible for gateway refund' using errcode='22023';
  end if;
  select coalesce(sum(amount_minor),0) into used from public.refunds where payment_id = p_payment and status in ('requested','processing','succeeded');
  if used + p_amount > p.amount_minor then raise exception 'Refund exceeds remaining amount' using errcode='22023'; end if;
  insert into public.refunds(payment_id, order_id, idempotency_key, amount_minor, status, reason, requested_by) values(p.id, o.id, p_key::text, p_amount, 'processing', p_reason, p_actor) returning * into r;
  insert into public.audit_logs(actor_id, action, entity_type, entity_id) values(p_actor, 'admin.refund_requested', 'refund', r.id::text);
 end if;
 return jsonb_build_object('id', r.id, 'status', r.status, 'amount_minor', r.amount_minor, 'provider', p.provider, 'provider_payment_id', p.provider_payment_id, 'provider_refund_id', r.provider_refund_id);
end $$;

-- 3. Loyalty redemption & configurable settings
create table if not exists private.loyalty_redemptions (
 customer_id uuid not null references public.profiles(id),
 request_key uuid not null,
 result jsonb not null,
 created_at timestamptz not null default now(),
 primary key(customer_id, request_key)
);
alter table private.loyalty_redemptions enable row level security;
revoke all on private.loyalty_redemptions from public, anon, authenticated;

create function public.customer_redeem_loyalty(p_actor uuid, p_key uuid, p_points integer)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare
 prev private.loyalty_redemptions%rowtype;
 acc public.loyalty_accounts%rowtype;
 min_pts integer := 10;
 max_pts integer := 500;
 val_paise integer := 100;
 v_str text;
 disc bigint;
 code_str text;
 outval jsonb;
begin
 if not private.checkout_customer(p_actor) then raise exception 'Customer access required' using errcode='42501'; end if;
 if p_key is null or p_points is null then raise exception 'Invalid loyalty redemption request' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smartmart-loyalty:' || p_actor::text, 0));
 select * into prev from private.loyalty_redemptions where customer_id = p_actor and request_key = p_key;
 if found then return prev.result; end if;

 select value #>> '{}' into v_str from public.application_settings where key = 'loyalty.min_redeem_points';
 if v_str ~ '^[0-9]+$' then min_pts := greatest(1, v_str::integer); end if;
 select value #>> '{}' into v_str from public.application_settings where key = 'loyalty.max_redeem_points';
 if v_str ~ '^[0-9]+$' then max_pts := greatest(min_pts, v_str::integer); end if;
 select value #>> '{}' into v_str from public.application_settings where key = 'loyalty.point_value_paise';
 if v_str ~ '^[0-9]+$' then val_paise := greatest(10, v_str::integer); end if;

 if p_points < min_pts or p_points > max_pts then
  raise exception 'Points must be between % and %', min_pts, max_pts using errcode='22023';
 end if;

 select * into acc from public.loyalty_accounts where customer_id = p_actor for update;
 if not found or acc.balance_points < p_points then
  raise exception 'Insufficient loyalty balance' using errcode='22023';
 end if;

 disc := p_points::bigint * val_paise::bigint;
 code_str := 'LOY-' || upper(left(replace(gen_random_uuid()::text, '-', ''), 8));
 update public.loyalty_accounts set balance_points = balance_points - p_points where id = acc.id;
 insert into public.coupons(code, discount_type, discount_value, minimum_order_minor, maximum_discount_minor, usage_limit, per_customer_limit, starts_at, ends_at, is_active)
 values(code_str, 'fixed', disc, disc * 2, disc, 1, 1, now() - interval '1 minute', now() + interval '30 days', true);
 insert into public.loyalty_transactions(loyalty_account_id, points_delta, transaction_type, reference_id)
 values(acc.id, -p_points, 'redemption', null);
 insert into public.notifications(user_id, type, title, body)
 values(p_actor, 'loyalty', 'Loyalty voucher created', 'Voucher ' || code_str || ' created for ' || p_points::text || ' points.');

 outval := jsonb_build_object('code', code_str, 'discount_minor', disc, 'points_redeemed', p_points, 'remaining_balance', acc.balance_points - p_points, 'minimum_order_minor', disc * 2);
 insert into private.loyalty_redemptions values(p_actor, p_key, outval, now());
 return outval;
end $$;

create function public.admin_update_extended_setting(p_actor uuid, p_key uuid, p_setting_key text, p_value text)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare oldcmd private.admin_commands%rowtype; payload jsonb; outval jsonb; begin
 perform private.admin_require(p_actor);
 if p_key is null or p_setting_key not in ('store.gstin','store.state_code','loyalty.point_value_paise','loyalty.min_redeem_points','loyalty.max_redeem_points') then
  raise exception 'Unsupported extended setting' using errcode='22023';
 end if;
 p_value := private.staff_note(p_value, 200);
 if p_setting_key like 'loyalty.%' and p_value !~ '^[1-9][0-9]{0,5}$' then raise exception 'Positive integer required' using errcode='22023'; end if;
 payload := jsonb_build_object('key', p_setting_key, 'value', p_value);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('admin:' || p_actor::text || ':' || p_key::text, 0));
 select * into oldcmd from private.admin_commands where actor_id = p_actor and request_key = p_key;
 if found then if oldcmd.command <> 'extended_setting' or oldcmd.payload <> payload then raise exception 'Retry key payload mismatch' using errcode='22023'; end if; return oldcmd.result; end if;
 insert into public.application_settings(key, value, updated_by) values(p_setting_key, to_jsonb(p_value), p_actor)
 on conflict(key) do update set value=excluded.value, updated_by=p_actor, updated_at=now();
 outval := jsonb_build_object('key', p_setting_key, 'value', p_value);
 insert into public.audit_logs(actor_id, action, entity_type, entity_id) values(p_actor, 'admin.extended_setting', 'application_settings', p_setting_key);
 insert into private.admin_commands values(p_actor, p_key, 'extended_setting', payload, outval, now());
 return outval;
end $$;

-- 4. Notification delivery ledger
create table if not exists public.notification_deliveries (
 id uuid primary key default gen_random_uuid(),
 user_id uuid references public.profiles(id) on delete set null,
 order_id uuid references public.orders(id) on delete set null,
 channel text not null check(channel in ('email','sms','whatsapp')),
 recipient text not null check(length(trim(recipient)) between 1 and 200),
 template text not null check(length(trim(template)) between 1 and 80),
 payload jsonb not null default '{}'::jsonb,
 provider text not null,
 status text not null check(status in ('queued','captured_dev','sent','failed')),
 provider_message_id text,
 error_message text,
 created_at timestamptz not null default now()
);
alter table public.notification_deliveries enable row level security;
revoke all on public.notification_deliveries from public, anon, authenticated;
grant select on public.notification_deliveries to authenticated;
create policy notification_delivery_admin_read on public.notification_deliveries for select to authenticated using(private.has_permission('audit.read'));

-- 5. Bulk catalog import, stock count, product image management & expanded BI
create function public.admin_bulk_import_catalog(p_actor uuid, p_key uuid, p_rows jsonb)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare
 oldcmd private.admin_commands%rowtype;
 r jsonb;
 cat_id uuid;
 brand_id uuid;
 prod_id uuid;
 var_id uuid;
 seen_skus text[] := '{}';
 imported integer := 0;
 mrp bigint;
 sell bigint;
 cost bigint;
 nq numeric(12,3);
 outval jsonb;
begin
 perform private.admin_require(p_actor);
 if p_key is null or p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) not between 1 and 100 then
  raise exception 'Bulk import requires 1 to 100 rows' using errcode='22023';
 end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('admin:' || p_actor::text || ':' || p_key::text, 0));
 select * into oldcmd from private.admin_commands where actor_id = p_actor and request_key = p_key;
 if found then if oldcmd.command <> 'bulk_import' or oldcmd.payload <> p_rows then raise exception 'Retry key payload mismatch' using errcode='22023'; end if; return oldcmd.result; end if;

 for r in select value from jsonb_array_elements(p_rows) loop
  if coalesce(r->>'sku','') = any(seen_skus) then raise exception 'Duplicate SKU in import batch: %', r->>'sku' using errcode='22023'; end if;
  seen_skus := array_append(seen_skus, r->>'sku');
  mrp := private.admin_integer(r->'mrp_minor', 0, 100000000);
  sell := private.admin_integer(r->'selling_price_minor', 0, mrp);
  cost := private.admin_integer(r->'purchase_cost_minor', 0, 100000000);
  nq := greatest(0.001, (r->>'net_quantity')::numeric(12,3));

  insert into public.categories(name, slug, is_active)
  values(private.staff_note(r->>'category_name', 120), private.admin_slug(r->>'category_slug'), true)
  on conflict(slug) do update set name = excluded.name returning id into cat_id;

  brand_id := null;
  if nullif(trim(coalesce(r->>'brand_slug','')), '') is not null then
   insert into public.brands(name, slug, is_active)
   values(private.staff_note(coalesce(nullif(r->>'brand_name',''), r->>'brand_slug'), 120), private.admin_slug(r->>'brand_slug'), true)
   on conflict(slug) do update set name = excluded.name returning id into brand_id;
  end if;

  insert into public.products(category_id, brand_id, name, slug, product_type, is_active)
  values(cat_id, brand_id, private.staff_note(r->>'product_name', 160), private.admin_slug(r->>'product_slug'), coalesce(nullif(r->>'product_type',''), 'packaged'), coalesce((r->>'is_active')::boolean, true))
  on conflict(slug) do update set name = excluded.name, category_id = excluded.category_id, brand_id = excluded.brand_id, is_active = excluded.is_active
  returning id into prod_id;

  insert into public.product_variants(product_id, sku, barcode, variant_name, unit, net_quantity, mrp_minor, selling_price_minor, purchase_cost_minor, tax_category, hsn_code, is_active)
  values(prod_id, private.staff_note(r->>'sku', 80), nullif(left(trim(coalesce(r->>'barcode','')), 80), ''), private.staff_note(r->>'variant_name', 100), private.staff_note(r->>'unit', 40), nq, mrp, sell, cost, coalesce(nullif(r->>'tax_category',''), 'unconfigured'), nullif(left(trim(coalesce(r->>'hsn_code','')), 20), ''), coalesce((r->>'is_active')::boolean, true))
  on conflict(sku) do update set mrp_minor = excluded.mrp_minor, selling_price_minor = excluded.selling_price_minor, purchase_cost_minor = excluded.purchase_cost_minor, tax_category = excluded.tax_category, hsn_code = excluded.hsn_code, is_active = excluded.is_active
  returning id into var_id;

  insert into public.inventory(variant_id) values(var_id) on conflict(variant_id) do nothing;
  imported := imported + 1;
 end loop;

 outval := jsonb_build_object('imported', imported);
 insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata) values(p_actor, 'admin.bulk_import', 'catalog', 'batch', outval);
 insert into private.admin_commands values(p_actor, p_key, 'bulk_import', p_rows, outval, now());
 return outval;
end $$;

create function public.admin_stock_count(p_actor uuid, p_key uuid, p_batch uuid, p_counted integer, p_note text)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare
 oldcmd private.admin_commands%rowtype;
 payload jsonb;
 b public.inventory_batches%rowtype;
 inv public.inventory%rowtype;
 delta integer;
 sellable bigint;
 outval jsonb;
begin
 perform private.staff_require(p_actor, 'inventory.adjust');
 p_note := private.staff_note(p_note, 500);
 if p_key is null or p_batch is null or p_counted is null or p_counted < 0 then raise exception 'Invalid stock count input' using errcode='22023'; end if;
 payload := jsonb_build_object('batch', p_batch, 'counted', p_counted, 'note', p_note);
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('admin:' || p_actor::text || ':' || p_key::text, 0));
 select * into oldcmd from private.admin_commands where actor_id = p_actor and request_key = p_key;
 if found then if oldcmd.command <> 'stock_count' or oldcmd.payload <> payload then raise exception 'Retry key payload mismatch' using errcode='22023'; end if; return oldcmd.result; end if;

 select * into b from public.inventory_batches where id = p_batch;
 if not found then raise exception 'Batch not found' using errcode='22023'; end if;
 select * into inv from public.inventory where variant_id = b.variant_id for update;
 select * into b from public.inventory_batches where id = p_batch for update;
 delta := p_counted - b.quantity_remaining;
 if p_counted > b.quantity_received then raise exception 'Count exceeds original batch receipt' using errcode='22023'; end if;
 if delta <> 0 then
  if inv.quantity_on_hand + delta < inv.quantity_reserved then raise exception 'Count adjustment violates reserved stock' using errcode='22023'; end if;
  select coalesce(sum(quantity_remaining), 0) into sellable from public.inventory_batches where variant_id = b.variant_id and (expiry_date is null or expiry_date >= private.staff_today());
  if (b.expiry_date is null or b.expiry_date >= private.staff_today()) and sellable + delta < inv.quantity_reserved then
   raise exception 'Count adjustment violates sellable reserved stock' using errcode='22023';
  end if;
  update public.inventory_batches set quantity_remaining = p_counted where id = b.id;
  update public.inventory set quantity_on_hand = quantity_on_hand + delta where variant_id = b.variant_id;
  insert into public.stock_movements(variant_id, movement_type, quantity_delta, reason, reference_type, reference_id, actor_id)
  values(b.variant_id, 'adjustment', delta, 'Physical stock count: ' || p_note, 'stock_count', b.id, p_actor);
 end if;
 outval := jsonb_build_object('batch_id', b.id, 'variant_id', b.variant_id, 'previous', b.quantity_remaining, 'counted', p_counted, 'delta', delta);
 insert into public.audit_logs(actor_id, action, entity_type, entity_id, metadata) values(p_actor, 'admin.stock_count', 'inventory_batch', b.id::text, outval);
 insert into private.admin_commands values(p_actor, p_key, 'stock_count', payload, outval, now());
 return outval;
end $$;

create function public.admin_image_manage(p_actor uuid, p_action text, p_product uuid, p_image uuid default null, p_ordered_ids uuid[] default null)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare deleted_path text; idx integer := 0; img_id uuid; begin
 perform private.staff_require(p_actor, 'catalog.manage');
 if p_action = 'delete' then
  delete from public.product_images where id = p_image and product_id = p_product returning storage_path into deleted_path;
  if not found then raise exception 'Image not found' using errcode='22023'; end if;
  insert into public.audit_logs(actor_id, action, entity_type, entity_id) values(p_actor, 'admin.product_image.delete', 'product_image', p_image::text);
  return jsonb_build_object('deleted_path', deleted_path);
 elsif p_action = 'reorder' then
  if p_ordered_ids is null or array_length(p_ordered_ids, 1) is null then raise exception 'Order IDs required' using errcode='22023'; end if;
  update public.product_images set is_primary = false where product_id = p_product;
  foreach img_id in array p_ordered_ids loop
   update public.product_images set sort_order = idx, is_primary = (idx = 0) where id = img_id and product_id = p_product;
   idx := idx + 1;
  end loop;
  insert into public.audit_logs(actor_id, action, entity_type, entity_id) values(p_actor, 'admin.product_image.reorder', 'product', p_product::text);
  return jsonb_build_object('reordered', idx);
 else raise exception 'Invalid image action' using errcode='22023'; end if;
end $$;

create function public.admin_bi_report(p_actor uuid, p_days integer default 30)
 returns jsonb language plpgsql security definer set search_path='' as $$
declare since timestamptz; result jsonb; begin
 perform private.admin_require(p_actor);
 if p_days is null or p_days not between 1 and 366 then raise exception 'Invalid reporting period' using errcode='22023'; end if;
 since := ((private.staff_today() - p_days + 1)::timestamp at time zone 'Asia/Kolkata');

 with period_orders as (
  select * from public.orders where created_at >= since
 ),
 cod_delivered as (
  select o.id, o.total_minor, o.subtotal_minor, o.discount_minor
  from period_orders o
  join public.payments p on p.order_id = o.id and p.provider = 'cod' and p.status in ('paid','partially_refunded','refunded') and p.verified_at is not null
  where o.status = 'delivered' and o.payment_method = 'cod'
 ),
 sold_variants as (
  select oi.variant_id, sum(oi.quantity)::bigint as units, sum(oi.line_total_minor)::bigint as gross_minor,
   sum(greatest(0::bigint, oi.line_total_minor - (oi.quantity::bigint * pv.purchase_cost_minor)))::bigint as margin_est_minor
  from period_orders o
  join public.order_items oi on oi.order_id = o.id
  join public.product_variants pv on pv.id = oi.variant_id
  where o.status = 'delivered' and o.payment_method = 'cod' and o.payment_status in ('paid','partially_refunded','refunded')
  group by oi.variant_id
 )
 select jsonb_build_object(
  'days', p_days,
  'orders_total', (select count(*) from period_orders),
  'orders_delivered', (select count(*) from period_orders where status = 'delivered'),
  'orders_cancelled', (select count(*) from period_orders where status = 'cancelled'),
  'completion_rate_pct', coalesce((select round(100.0 * count(*) filter(where status='delivered') / nullif(count(*),0), 1) from period_orders), 0),
  'cod_collected_minor', (select coalesce(sum(total_minor), 0) from cod_delivered),
  'cod_aov_minor', coalesce((select round(avg(total_minor))::bigint from cod_delivered), 0),
  'gross_margin_estimate_minor', (select coalesce(sum(margin_est_minor), 0) from sold_variants),
  'test_captures_minor', (select coalesce(sum(amount_minor), 0) from public.payments where provider in ('mock','razorpay') and verified_at >= since and status in ('paid','partially_refunded','refunded')),
  'refunds_succeeded_minor', (select coalesce(sum(amount_minor), 0) from public.refunds where status = 'succeeded' and updated_at >= since),
  'total_active_variants', (select count(*) from public.product_variants where is_active),
  'stockout_variants', (select count(*) from public.product_variants v left join public.inventory i on i.variant_id = v.id where v.is_active and private.admin_sellable(v.id, i.quantity_on_hand, i.quantity_reserved) = 0),
  'expiry_expired_units', (select coalesce(sum(quantity_remaining), 0) from public.inventory_batches where quantity_remaining > 0 and expiry_date < private.staff_today()),
  'expiry_loss_estimate_minor', (select coalesce(sum(b.quantity_remaining::bigint * pv.purchase_cost_minor), 0) from public.inventory_batches b join public.product_variants pv on pv.id = b.variant_id where b.quantity_remaining > 0 and b.expiry_date < private.staff_today()),
  'top_products', coalesce((select jsonb_agg(to_jsonb(t)) from (select p.name, pv.sku, sv.units, sv.gross_minor, sv.margin_est_minor from sold_variants sv join public.product_variants pv on pv.id = sv.variant_id join public.products p on p.id = pv.product_id order by sv.units desc limit 10) t), '[]'::jsonb),
  'slow_moving', coalesce((select jsonb_agg(to_jsonb(s)) from (select p.name, pv.sku, i.quantity_on_hand, coalesce(sv.units, 0) as units_sold from public.inventory i join public.product_variants pv on pv.id = i.variant_id join public.products p on p.id = pv.product_id left join sold_variants sv on sv.variant_id = pv.id where pv.is_active and i.quantity_on_hand > 0 and coalesce(sv.units, 0) <= 1 order by coalesce(sv.units, 0), i.quantity_on_hand desc limit 10) s), '[]'::jsonb),
  'monthly_sales', coalesce((select jsonb_agg(to_jsonb(m) order by m.month) from (select to_char(created_at at time zone 'Asia/Kolkata', 'YYYY-MM') as month, count(*) as orders, count(*) filter(where status='delivered') as delivered, coalesce(sum(total_minor) filter(where status='delivered' and payment_method='cod' and payment_status in ('paid','partially_refunded','refunded')), 0) as cod_minor from period_orders group by 1) m), '[]'::jsonb),
  'employee_performance', coalesce((select jsonb_agg(to_jsonb(e)) from (select ep.employee_code, pr.full_name, count(*) filter(where al.action='employee.pick_item') as picks, count(*) filter(where al.action='employee.pack') as packs, count(*) filter(where al.action='employee.deliver') as deliveries from public.employee_profiles ep join public.profiles pr on pr.id = ep.user_id left join public.audit_logs al on al.actor_id = ep.user_id and al.created_at >= since and al.action in ('employee.pick_item','employee.pack','employee.deliver') group by ep.employee_code, pr.full_name order by ep.employee_code limit 50) e), '[]'::jsonb)
 ) into result;
 return result;
end $$;

revoke all on function
 private.reverse_order_loyalty(uuid,uuid,uuid,bigint,bigint),
 public.admin_upsert_tax_category(uuid,text,text,text,integer,boolean),
 public.generate_gst_invoice(uuid,uuid),
 public.admin_process_return(uuid,uuid,uuid,text,text,integer,bigint,text),
 public.admin_cancel_paid_order(uuid,uuid,uuid,text),
 public.admin_cancelled_refund_begin(uuid,uuid,uuid,bigint,text),
 public.customer_redeem_loyalty(uuid,uuid,integer),
 public.admin_update_extended_setting(uuid,uuid,text,text),
 public.admin_bulk_import_catalog(uuid,uuid,jsonb),
 public.admin_stock_count(uuid,uuid,uuid,integer,text),
 public.admin_image_manage(uuid,text,uuid,uuid,uuid[]),
 public.admin_bi_report(uuid,integer)
from public, anon, authenticated;

grant execute on function
 public.admin_upsert_tax_category(uuid,text,text,text,integer,boolean),
 public.generate_gst_invoice(uuid,uuid),
 public.admin_process_return(uuid,uuid,uuid,text,text,integer,bigint,text),
 public.admin_cancel_paid_order(uuid,uuid,uuid,text),
 public.admin_cancelled_refund_begin(uuid,uuid,uuid,bigint,text),
 public.customer_redeem_loyalty(uuid,uuid,integer),
 public.admin_update_extended_setting(uuid,uuid,text,text),
 public.admin_bulk_import_catalog(uuid,uuid,jsonb),
 public.admin_stock_count(uuid,uuid,uuid,integer,text),
 public.admin_image_manage(uuid,text,uuid,uuid,uuid[]),
 public.admin_bi_report(uuid,integer)
to service_role;
