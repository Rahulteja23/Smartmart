-- SmartMart Phase 2: single-store schema. All currency amounts are integer paise.
-- No client grants until the authorization migration. No privileged business RPCs yet.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 full_name text not null default '' check (char_length(full_name)<=120),
 phone text check (phone is null or char_length(phone)<=20), avatar_path text,
 preferred_language text not null default 'en' check (preferred_language in ('en','te','hi')),
 is_active boolean not null default true,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.roles (
 id uuid primary key default gen_random_uuid(), name text unique not null,
 portal text not null check (portal in ('customer','employee','superadmin')), description text not null default ''
);
create table public.permissions (
 id uuid primary key default gen_random_uuid(), permission_key text unique not null, description text not null default ''
);
create table public.role_permissions (
 role_id uuid references public.roles(id) on delete cascade, permission_id uuid references public.permissions(id) on delete cascade,
 primary key(role_id,permission_id)
);
create table public.user_roles (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 role_id uuid not null references public.roles(id), assigned_by uuid references public.profiles(id) on delete set null,
 created_at timestamptz not null default now()
);
create table public.employee_profiles (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 employee_code text unique not null, department text not null, job_title text not null,
 employment_status text not null default 'active' check (employment_status in ('active','suspended','terminated')),
 joined_at date not null default current_date
);
create table public.categories (
 id uuid primary key default gen_random_uuid(), parent_id uuid references public.categories(id),
 name text not null, slug text unique not null, description text, image_path text,
 sort_order integer not null default 0, is_active boolean not null default false,
 check (parent_id is distinct from id)
);
create table public.brands (
 id uuid primary key default gen_random_uuid(), name text not null, slug text unique not null, is_active boolean not null default false
);
create table public.products (
 id uuid primary key default gen_random_uuid(), category_id uuid not null references public.categories(id),
 brand_id uuid references public.brands(id), name text not null, slug text unique not null,
 description text, product_type text not null default 'packaged' check (product_type in ('packaged','fresh','weighted','other')),
 is_active boolean not null default false, is_featured boolean not null default false,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.product_variants (
 id uuid primary key default gen_random_uuid(), product_id uuid not null references public.products(id),
 sku text unique not null, barcode text unique, variant_name text not null, unit text not null,
 net_quantity numeric(12,3) not null check(net_quantity>0), mrp_minor bigint not null check(mrp_minor>=0),
 selling_price_minor bigint not null check(selling_price_minor>=0 and selling_price_minor<=mrp_minor),
 purchase_cost_minor bigint not null default 0 check(purchase_cost_minor>=0), tax_category text not null default 'unconfigured',
 is_active boolean not null default false
);
create table public.product_images (
 id uuid primary key default gen_random_uuid(), product_id uuid not null references public.products(id) on delete cascade,
 storage_path text not null, alt_text text not null default '', sort_order integer not null default 0, is_primary boolean not null default false,
 unique(product_id,storage_path)
);
create unique index product_one_primary_image on public.product_images(product_id) where is_primary;
create table public.product_tags (
 product_id uuid references public.products(id) on delete cascade, tag text not null, primary key(product_id,tag)
);
create table public.inventory (
 id uuid primary key default gen_random_uuid(), variant_id uuid unique not null references public.product_variants(id),
 quantity_on_hand integer not null default 0 check(quantity_on_hand>=0), quantity_reserved integer not null default 0,
 reorder_level integer not null default 0 check(reorder_level>=0), updated_at timestamptz not null default now(),
 check(quantity_reserved>=0 and quantity_reserved<=quantity_on_hand)
);
create table public.suppliers (
 id uuid primary key default gen_random_uuid(), name text not null, contact_person text, phone text, email text, address text, gstin text, is_active boolean not null default true
);
create table public.inventory_batches (
 id uuid primary key default gen_random_uuid(), variant_id uuid not null references public.product_variants(id),
 batch_number text not null, quantity_received integer not null check(quantity_received>0), quantity_remaining integer not null,
 purchase_date date not null, expiry_date date, supplier_id uuid references public.suppliers(id),
 unique(variant_id,batch_number), check(quantity_remaining between 0 and quantity_received), check(expiry_date is null or expiry_date>=purchase_date)
);
create table public.stock_movements (
 id uuid primary key default gen_random_uuid(), variant_id uuid not null references public.product_variants(id),
 movement_type text not null check(movement_type in ('receipt','adjustment','sale','return','waste','reserve','release')),
 quantity_delta integer not null check(quantity_delta<>0), reason text not null check(length(trim(reason))>0),
 reference_type text, reference_id uuid, actor_id uuid references public.profiles(id) on delete set null,
 created_at timestamptz not null default now()
);
create table public.purchase_orders (
 id uuid primary key default gen_random_uuid(), supplier_id uuid not null references public.suppliers(id), purchase_order_number text unique not null,
 status text not null default 'draft' check(status in ('draft','ordered','partially_received','received','cancelled')),
 expected_delivery_date date, created_by uuid references public.profiles(id) on delete set null, created_at timestamptz not null default now()
);
create table public.purchase_order_items (
 id uuid primary key default gen_random_uuid(), purchase_order_id uuid not null references public.purchase_orders(id) on delete cascade,
 variant_id uuid not null references public.product_variants(id), quantity_ordered integer not null check(quantity_ordered>0),
 quantity_received integer not null default 0 check(quantity_received>=0), unit_cost_minor bigint not null check(unit_cost_minor>=0), unique(purchase_order_id,variant_id)
);
create table public.customer_addresses (
 id uuid primary key default gen_random_uuid(), customer_id uuid not null references public.profiles(id) on delete cascade,
 label text not null default 'Home', recipient_name text not null, phone text not null,
 address_line_1 text not null, address_line_2 text, landmark text, city text not null, state text not null,
 postcode text not null check(postcode ~ '^[1-9][0-9]{5}$'), latitude numeric(9,6) check(latitude between -90 and 90),
 longitude numeric(9,6) check(longitude between -180 and 180), is_default boolean not null default false,
 check((latitude is null)=(longitude is null))
);
create unique index customer_one_default_address on public.customer_addresses(customer_id) where is_default;
create table public.carts (
 id uuid primary key default gen_random_uuid(), customer_id uuid not null references public.profiles(id) on delete cascade,
 status text not null default 'active' check(status in ('active','converted','abandoned')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index customer_one_active_cart on public.carts(customer_id) where status='active';
create table public.cart_items (
 id uuid primary key default gen_random_uuid(), cart_id uuid not null references public.carts(id) on delete cascade,
 variant_id uuid not null references public.product_variants(id), quantity integer not null check(quantity between 1 and 999),
 updated_at timestamptz not null default now(), unique(cart_id,variant_id)
);
create table public.wishlists (
 id uuid primary key default gen_random_uuid(), customer_id uuid not null references public.profiles(id) on delete cascade,
 name text not null default 'My wishlist' check(length(trim(name)) between 1 and 100), unique(customer_id,name)
);
create table public.wishlist_items (
 wishlist_id uuid references public.wishlists(id) on delete cascade, variant_id uuid references public.product_variants(id),
 created_at timestamptz not null default now(), primary key(wishlist_id,variant_id)
);
create table public.coupons (
 id uuid primary key default gen_random_uuid(), code text unique not null check(code=upper(code)),
 discount_type text not null check(discount_type in ('fixed','percentage')),
 discount_value bigint not null check(discount_value>0), minimum_order_minor bigint not null default 0 check(minimum_order_minor>=0),
 maximum_discount_minor bigint check(maximum_discount_minor>=0), usage_limit integer check(usage_limit>0),
 per_customer_limit integer check(per_customer_limit>0), starts_at timestamptz not null, ends_at timestamptz not null,
 is_active boolean not null default false, check(ends_at>starts_at), check(discount_type<>'percentage' or discount_value<=10000)
); -- Percentage discounts use basis points (10000 = 100%).
create table public.delivery_slots (
 id uuid primary key default gen_random_uuid(), start_at timestamptz not null, end_at timestamptz not null,
 capacity integer not null check(capacity>0), reserved_count integer not null default 0 check(reserved_count>=0 and reserved_count<=capacity),
 is_active boolean not null default false, check(end_at>start_at), unique(start_at,end_at)
);
create table public.delivery_service_areas (
 postcode text primary key check(postcode ~ '^[1-9][0-9]{5}$'), fee_minor bigint not null default 0 check(fee_minor>=0), is_active boolean not null default false
);
create sequence private.order_number_seq;
create table public.orders (
 id uuid primary key default gen_random_uuid(), order_number text unique not null default ('SM-'||nextval('private.order_number_seq'::regclass)::text),
 customer_id uuid not null references public.profiles(id), status text not null default 'pending_payment' check(status in ('pending_payment','payment_failed','confirmed','picking','packed','dispatched','delivered','cancelled','returned')),
 payment_status text not null default 'pending' check(payment_status in ('pending','authorized','paid','failed','cod_due','partially_refunded','refunded')),
 payment_method text not null check(payment_method in ('razorpay','cashfree','mock','cod')),
 subtotal_minor bigint not null check(subtotal_minor>=0), discount_minor bigint not null default 0 check(discount_minor>=0 and discount_minor<=subtotal_minor),
 tax_minor bigint not null default 0 check(tax_minor>=0), delivery_fee_minor bigint not null default 0 check(delivery_fee_minor>=0),
 total_minor bigint not null check(total_minor=subtotal_minor-discount_minor+tax_minor+delivery_fee_minor), currency text not null default 'INR' check(currency='INR'),
 coupon_id uuid references public.coupons(id), delivery_slot_id uuid references public.delivery_slots(id),
 shipping_address_snapshot jsonb not null check(jsonb_typeof(shipping_address_snapshot)='object'), customer_notes text,
 checkout_idempotency_key text not null, placed_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(customer_id,checkout_idempotency_key)
);
create table public.order_items (
 id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id), variant_id uuid not null references public.product_variants(id),
 product_name_snapshot text not null, sku_snapshot text not null, unit_snapshot text not null, quantity integer not null check(quantity>0),
 unit_price_minor bigint not null check(unit_price_minor>=0), discount_minor bigint not null default 0 check(discount_minor>=0 and discount_minor<=quantity*unit_price_minor),
 tax_minor bigint not null default 0 check(tax_minor>=0), line_total_minor bigint not null check(line_total_minor=quantity*unit_price_minor-discount_minor+tax_minor), unique(order_id,variant_id)
);
create table public.order_status_events (
 id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id), previous_status text, new_status text not null,
 actor_id uuid references public.profiles(id) on delete set null, note text, created_at timestamptz not null default now()
);
create table public.deliveries (
 id uuid primary key default gen_random_uuid(), order_id uuid unique not null references public.orders(id),
 assigned_employee_id uuid references public.employee_profiles(user_id), status text not null default 'unassigned' check(status in ('unassigned','assigned','dispatched','delivered','failed','cancelled')),
 dispatched_at timestamptz, delivered_at timestamptz, proof_of_delivery_path text, delivery_notes text,
 check(delivered_at is null or (dispatched_at is not null and delivered_at>=dispatched_at)), check(status<>'delivered' or delivered_at is not null)
);
create table public.payments (
 id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id), provider text not null check(provider in ('razorpay','cashfree','mock','cod')),
 provider_payment_id text, provider_order_id text, amount_minor bigint not null check(amount_minor>=0), currency text not null default 'INR' check(currency='INR'),
 status text not null default 'pending' check(status in ('pending','authorized','paid','failed','partially_refunded','refunded','expired')),
 idempotency_key text not null, verified_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(provider,idempotency_key), unique(provider,provider_payment_id), unique(provider,provider_order_id),
 check(status not in ('paid','partially_refunded','refunded') or verified_at is not null)
);
create table public.payment_events (
 id uuid primary key default gen_random_uuid(), payment_id uuid not null references public.payments(id), provider text not null,
 provider_event_id text not null, event_type text not null, verification_status text not null check(verification_status in ('verified','rejected')),
 received_at timestamptz not null default now(), unique(provider,provider_event_id)
);
create table public.refunds (
 id uuid primary key default gen_random_uuid(), payment_id uuid not null references public.payments(id), order_id uuid not null references public.orders(id),
 provider_refund_id text, idempotency_key text not null, amount_minor bigint not null check(amount_minor>0),
 status text not null default 'requested' check(status in ('requested','processing','succeeded','failed','rejected')),
 reason text not null, requested_by uuid references public.profiles(id) on delete set null, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(payment_id,idempotency_key), unique(payment_id,provider_refund_id)
);
-- Ensure a refund cannot point to another order's payment.
alter table public.payments add constraint payments_id_order_unique unique(id,order_id);
alter table public.refunds add constraint refund_order_matches_payment foreign key(payment_id,order_id) references public.payments(id,order_id);
create table public.invoices (
 id uuid primary key default gen_random_uuid(), order_id uuid unique not null references public.orders(id), invoice_number text unique not null,
 invoice_date date not null default current_date, subtotal_minor bigint not null check(subtotal_minor>=0), tax_minor bigint not null check(tax_minor>=0),
 total_minor bigint not null check(total_minor>=0), document_path text, created_at timestamptz not null default now()
);
create table public.coupon_redemptions (
 id uuid primary key default gen_random_uuid(), coupon_id uuid not null references public.coupons(id), customer_id uuid not null references public.profiles(id),
 order_id uuid unique not null references public.orders(id), discount_minor bigint not null check(discount_minor>=0), created_at timestamptz not null default now()
);
create table public.loyalty_accounts (
 id uuid primary key default gen_random_uuid(), customer_id uuid unique not null references public.profiles(id), balance_points bigint not null default 0 check(balance_points>=0), created_at timestamptz not null default now()
);
create table public.loyalty_transactions (
 id uuid primary key default gen_random_uuid(), loyalty_account_id uuid not null references public.loyalty_accounts(id), points_delta bigint not null check(points_delta<>0),
 transaction_type text not null, reference_id uuid, created_at timestamptz not null default now()
);
create table public.support_tickets (
 id uuid primary key default gen_random_uuid(), customer_id uuid not null references public.profiles(id), order_id uuid references public.orders(id),
 subject text not null check(length(trim(subject)) between 1 and 200), description text not null check(length(trim(description)) between 1 and 5000),
 status text not null default 'open' check(status in ('open','in_progress','resolved','closed')),
 assigned_employee_id uuid references public.employee_profiles(user_id), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.notifications (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade, type text not null, title text not null, body text not null, read_at timestamptz, created_at timestamptz not null default now()
);
create table public.application_settings (
 key text primary key, value jsonb not null, updated_by uuid references public.profiles(id) on delete set null, updated_at timestamptz not null default now()
);
create table public.audit_logs (
 id uuid primary key default gen_random_uuid(), actor_id uuid references public.profiles(id) on delete set null, action text not null, entity_type text not null,
 entity_id text, metadata jsonb not null default '{}'::jsonb check(jsonb_typeof(metadata)='object'), created_at timestamptz not null default now()
);
-- Supporting tables for later verified purchase reviews and returns.
create table public.reviews (
 id uuid primary key default gen_random_uuid(), customer_id uuid not null references public.profiles(id), order_item_id uuid unique not null references public.order_items(id),
 product_id uuid not null references public.products(id), rating smallint not null check(rating between 1 and 5), body text check(length(body)<=3000),
 is_published boolean not null default false, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.return_requests (
 id uuid primary key default gen_random_uuid(), order_id uuid not null references public.orders(id), order_item_id uuid not null references public.order_items(id),
 quantity integer not null check(quantity>0), reason text not null, status text not null default 'requested' check(status in ('requested','approved','rejected','received','closed')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
alter table public.order_items add constraint order_items_id_order_unique unique(id,order_id);
alter table public.return_requests add constraint return_item_matches_order foreign key(order_item_id,order_id) references public.order_items(id,order_id);

-- Indexes for foreign keys (including composite FK columns as a group), search and reporting.
-- Generate FK indexes from the catalog so newly declared relationships are not missed.
do $$ declare r record; begin
 for r in select c.conrelid::regclass as tbl,c.oid, c.conname, string_agg(quote_ident(a.attname), ', ' order by k.ord) as cols
 from pg_constraint c cross join lateral unnest(c.conkey) with ordinality k(attnum,ord)
 join pg_attribute a on a.attrelid=c.conrelid and a.attnum=k.attnum
 where c.contype='f' and c.connamespace='public'::regnamespace and c.conrelid in (select oid from pg_class where relnamespace='public'::regnamespace and relname in ('profiles', 'roles', 'permissions', 'role_permissions', 'user_roles', 'employee_profiles', 'categories', 'brands', 'products', 'product_variants', 'product_images', 'product_tags', 'inventory', 'suppliers', 'inventory_batches', 'stock_movements', 'purchase_orders', 'purchase_order_items', 'customer_addresses', 'carts', 'cart_items', 'wishlists', 'wishlist_items', 'coupons', 'delivery_slots', 'delivery_service_areas', 'orders', 'order_items', 'order_status_events', 'deliveries', 'payments', 'payment_events', 'refunds', 'invoices', 'coupon_redemptions', 'loyalty_accounts', 'loyalty_transactions', 'support_tickets', 'notifications', 'application_settings', 'audit_logs', 'reviews', 'return_requests'))
 group by c.conrelid,c.oid,c.conname
 loop execute format('create index if not exists %I on %s (%s)', 'fk_'||md5(r.tbl::text||':'||r.conname), r.tbl,r.cols); end loop;
end $$;
create index products_search_idx on public.products using gin(to_tsvector('simple',name||' '||coalesce(description,'')));
create index products_active_category_idx on public.products(category_id,is_active);
create index orders_customer_created_idx on public.orders(customer_id,created_at desc);
create index orders_status_created_idx on public.orders(status,created_at desc);
create index inventory_batches_expiry_idx on public.inventory_batches(expiry_date) where quantity_remaining>0;
create index stock_movements_variant_created_idx on public.stock_movements(variant_id,created_at desc);
create index payments_status_created_idx on public.payments(status,created_at);
create index audit_logs_created_idx on public.audit_logs(created_at desc);
create index notifications_user_read_idx on public.notifications(user_id,read_at,created_at desc);

create function private.touch_updated_at() returns trigger language plpgsql set search_path='' as $$
begin new.updated_at=now(); return new; end $$;
-- Enable RLS and explicitly remove Supabase's default broad API grants immediately.
do $$ declare r record; begin
 for r in select tablename from pg_tables where schemaname='public' and tablename in ('profiles', 'roles', 'permissions', 'role_permissions', 'user_roles', 'employee_profiles', 'categories', 'brands', 'products', 'product_variants', 'product_images', 'product_tags', 'inventory', 'suppliers', 'inventory_batches', 'stock_movements', 'purchase_orders', 'purchase_order_items', 'customer_addresses', 'carts', 'cart_items', 'wishlists', 'wishlist_items', 'coupons', 'delivery_slots', 'delivery_service_areas', 'orders', 'order_items', 'order_status_events', 'deliveries', 'payments', 'payment_events', 'refunds', 'invoices', 'coupon_redemptions', 'loyalty_accounts', 'loyalty_transactions', 'support_tickets', 'notifications', 'application_settings', 'audit_logs', 'reviews', 'return_requests') loop
  execute format('alter table public.%I enable row level security',r.tablename);
  execute format('revoke all on public.%I from public, anon, authenticated',r.tablename);
  if exists(select 1 from information_schema.columns where table_schema='public' and table_name=r.tablename and column_name='updated_at') then
   execute format('create trigger touch_updated_at before update on public.%I for each row execute function private.touch_updated_at()',r.tablename);
  end if;
 end loop;
end $$;
revoke all on all sequences in schema private from public, anon, authenticated;
revoke all on function private.touch_updated_at() from public, anon, authenticated;
