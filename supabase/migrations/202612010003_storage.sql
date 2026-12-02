-- Private buckets; signed URLs may be requested only for objects whose metadata is visible.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values
 ('product-images','product-images',false,5242880,array['image/jpeg','image/png','image/webp']),
 ('invoices','invoices',false,10485760,array['application/pdf']),
 ('delivery-proofs','delivery-proofs',false,5242880,array['image/jpeg','image/png','image/webp']);
create policy smartmart_product_image_read on storage.objects for select to anon,authenticated
using(bucket_id='product-images' and exists(select 1 from public.product_images i where i.storage_path=objects.name));
create policy smartmart_invoice_read on storage.objects for select to authenticated
using(bucket_id='invoices' and exists(select 1 from public.invoices i where i.document_path=objects.name));
create policy smartmart_delivery_proof_read on storage.objects for select to authenticated
using(bucket_id='delivery-proofs' and exists(select 1 from public.deliveries d where d.proof_of_delivery_path=objects.name));
-- No client upload policies until privileged upload/validation workflows are implemented.
