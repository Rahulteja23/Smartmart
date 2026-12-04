import { admin, customer, HttpError, json, rpc, serve, uuid } from '../_shared/http.ts';
import { validateImageUploadInput } from '../_shared/completion-input.ts';

serve(async (req) => {
  const actor = await customer(req);
  const canManage = await rpc<boolean>(actor.client, 'has_permission', { permission_key: 'catalog.manage' });
  if (!canManage) throw new HttpError(403, 'Catalog management permission required');

  const b = await json(req);
  const db = admin();

  if (b.action === 'prepare_upload') {
    const productId = uuid(b.productId);
    const check = validateImageUploadInput(b.contentType, b.sizeBytes);
    if (!check.ok) throw new HttpError(400, check.error);
    const { data: prod, error: prodErr } = await db.from('products').select('id').eq('id', productId).maybeSingle();
    if (prodErr || !prod) throw new HttpError(404, 'Product not found');

    const path = `${productId}/${crypto.randomUUID()}.${check.ext}`;
    const { data, error } = await db.storage.from('product-images').createSignedUploadUrl(path);
    if (error || !data) throw new HttpError(503, 'Unable to prepare image upload');
    return { path, signedUrl: data.signedUrl, token: data.token };
  }

  if (b.action === 'confirm_upload') {
    const productId = uuid(b.productId);
    if (typeof b.path !== 'string' || !b.path.startsWith(`${productId}/`) || b.path.includes('..')) {
      throw new HttpError(400, 'Invalid storage path');
    }
    return rpc(db, 'admin_command', {
      p_actor: actor.id,
      p_key: uuid(b.key),
      p_command: 'product_image',
      p_payload: {
        product_id: productId,
        storage_path: b.path,
        alt_text: typeof b.altText === 'string' ? b.altText.slice(0, 200) : '',
        primary: Boolean(b.primary),
      },
    });
  }

  if (b.action === 'delete') {
    const res = await rpc<{ deleted_path?: string }>(db, 'admin_image_manage', {
      p_actor: actor.id,
      p_action: 'delete',
      p_product: uuid(b.productId),
      p_image: uuid(b.imageId),
    });
    if (res?.deleted_path) {
      await db.storage.from('product-images').remove([res.deleted_path]);
    }
    return res;
  }

  if (b.action === 'reorder') {
    if (!Array.isArray(b.imageIds) || b.imageIds.length === 0 || b.imageIds.length > 50) {
      throw new HttpError(400, 'Image ID list required');
    }
    const orderedIds = b.imageIds.map((id: unknown) => uuid(id));
    return rpc(db, 'admin_image_manage', {
      p_actor: actor.id,
      p_action: 'reorder',
      p_product: uuid(b.productId),
      p_ordered_ids: orderedIds,
    });
  }

  throw new HttpError(400, 'Invalid image action');
});
