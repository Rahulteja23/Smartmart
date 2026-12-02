-- Phase 3: narrow public projections; no access to internal stock/cost records.
create function public.storefront_catalog(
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
 v.variant_name,v.unit,v.mrp_minor,v.selling_price_minor,coalesce(i.quantity_on_hand-i.quantity_reserved,0) as available,
 img.storage_path,img.alt_text,p.created_at
 from public.product_variants v join public.products p on p.id=v.product_id join public.categories c on c.id=p.category_id
 left join public.brands b on b.id=p.brand_id left join public.inventory i on i.variant_id=v.id
 left join lateral (select pi.storage_path,pi.alt_text from public.product_images pi where pi.product_id=p.id order by pi.is_primary desc,pi.sort_order,pi.id limit 1) img on true
 where private.published_variant(v.id)
 and (p_category is null or c.id in (select id from category_tree))
 and (p_brand is null or p.brand_id=p_brand)
 and (p_min is null or v.selling_price_minor>=p_min) and (p_max is null or v.selling_price_minor<=p_max)
 and (not coalesce(p_in_stock,false) or coalesce(i.quantity_on_hand-i.quantity_reserved,0)>0)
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
revoke all on function public.storefront_catalog(text,text,uuid,bigint,bigint,boolean,boolean,boolean,text,uuid[],text,integer,integer) from public,anon,authenticated;
grant execute on function public.storefront_catalog(text,text,uuid,bigint,bigint,boolean,boolean,boolean,text,uuid[],text,integer,integer) to anon,authenticated;

create function public.storefront_reviews(p_product uuid,p_offset integer default 0)
 returns table(rating smallint,body text,created_at timestamptz) language sql stable security definer set search_path='' as $$
 select r.rating,r.body,r.created_at from public.reviews r where r.product_id=p_product and r.is_published and private.published_product(p_product)
 order by r.created_at desc,r.id limit 20 offset greatest(0,least(coalesce(p_offset,0),100000));
$$;
revoke all on function public.storefront_reviews(uuid,integer) from public,anon,authenticated;
grant execute on function public.storefront_reviews(uuid,integer) to anon,authenticated;

-- Cart mutation serializes requests for the same customer. No reservations or orders are created here.
create function public.storefront_cart_change(p_variant uuid,p_quantity integer,p_mode text default 'set') returns integer
 language plpgsql security definer set search_path='' as $$
 declare uid uuid:=auth.uid(); cid uuid; old_quantity integer; wanted integer; available integer;
 begin
 if not private.is_customer_owner(uid) then raise exception 'Customer access required' using errcode='42501'; end if;
 if p_variant is null or p_quantity is null or p_quantity<0 or p_quantity>999 or p_mode is null or p_mode not in ('set','add') then raise exception 'Invalid cart quantity' using errcode='22023'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smartmart-cart:'||uid::text,0));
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
 select quantity_on_hand-quantity_reserved into available from public.inventory where variant_id=p_variant;
 if wanted>999 or wanted>coalesce(available,0) then raise exception 'Requested quantity exceeds available stock' using errcode='22023'; end if;
 insert into public.cart_items(cart_id,variant_id,quantity) values(cid,p_variant,wanted)
 on conflict(cart_id,variant_id) do update set quantity=excluded.quantity;
 update public.carts set updated_at=now() where id=cid;
 return wanted;
 end;
$$;
revoke all on function public.storefront_cart_change(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.storefront_cart_change(uuid,integer,text) to authenticated;
-- Route all cart writes through the stock-aware RPC; read grants stay intact.
revoke insert(customer_id) on public.carts from authenticated;
revoke insert(cart_id,variant_id,quantity),update(quantity) on public.cart_items from authenticated;
revoke delete on public.cart_items from authenticated;

create function public.storefront_wishlist_set(p_variant uuid,p_saved boolean) returns boolean
 language plpgsql security definer set search_path='' as $$
 declare uid uuid:=auth.uid(); wid uuid;
 begin
 if not private.is_customer_owner(uid) then raise exception 'Customer access required' using errcode='42501'; end if;
 if p_variant is null or p_saved is null then raise exception 'Invalid wishlist request' using errcode='22023'; end if;
 if p_saved and not private.published_variant(p_variant) then raise exception 'Product is unavailable' using errcode='22023'; end if;
 if p_saved then
 insert into public.wishlists(customer_id,name) values(uid,'My wishlist') on conflict(customer_id,name) do nothing;
 end if;
 select id into wid from public.wishlists where customer_id=uid and name='My wishlist' for update;
 if wid is null then return false; end if;
 if p_saved then insert into public.wishlist_items(wishlist_id,variant_id) values(wid,p_variant) on conflict do nothing;
 else delete from public.wishlist_items where wishlist_id=wid and variant_id=p_variant; end if;
 return p_saved;
 end;
$$;
revoke all on function public.storefront_wishlist_set(uuid,boolean) from public,anon,authenticated;
grant execute on function public.storefront_wishlist_set(uuid,boolean) to authenticated;

create function public.storefront_default_address(p_address uuid) returns void
 language plpgsql security definer set search_path='' as $$
 declare uid uuid:=auth.uid();
 begin
 if not private.is_customer_owner(uid) then raise exception 'Customer access required' using errcode='42501'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('smartmart-address:'||uid::text,0));
 if not exists(select 1 from public.customer_addresses where id=p_address and customer_id=uid) then raise exception 'Address not found' using errcode='42501'; end if;
 update public.customer_addresses set is_default=false where customer_id=uid and is_default;
 update public.customer_addresses set is_default=true where id=p_address and customer_id=uid;
 end;
$$;
revoke all on function public.storefront_default_address(uuid) from public,anon,authenticated;
grant execute on function public.storefront_default_address(uuid) to authenticated;
