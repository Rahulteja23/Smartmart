export interface BulkCatalogRow {
  category_name: string;
  category_slug: string;
  brand_name?: string;
  brand_slug?: string;
  product_name: string;
  product_slug: string;
  product_type: 'packaged' | 'fresh' | 'weighted' | 'other';
  sku: string;
  barcode?: string;
  variant_name: string;
  unit: string;
  net_quantity: number;
  mrp_minor: number;
  selling_price_minor: number;
  purchase_cost_minor: number;
  tax_category: string;
  hsn_code?: string;
  is_active: boolean;
}

const SLUG_RE = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const TAX_CODE_RE = /^[a-z0-9_]{2,40}$/;

function isNonEmptyStr(v: unknown, max: number): v is string {
  return typeof v === 'string' && v.trim().length > 0 && v.trim().length <= max;
}

function isInt(v: unknown, min: number, max: number): v is number {
  return typeof v === 'number' && Number.isSafeInteger(v) && v >= min && v <= max;
}

export function validateBulkCatalogRows(rows: unknown): { ok: true; rows: BulkCatalogRow[] } | { ok: false; error: string } {
  if (!Array.isArray(rows) || rows.length < 1 || rows.length > 100) {
    return { ok: false, error: 'Import requires between 1 and 100 rows.' };
  }
  const seenSkus = new Set<string>();
  const clean: BulkCatalogRow[] = [];

  for (let idx = 0; idx < rows.length; idx++) {
    const raw = rows[idx];
    if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
      return { ok: false, error: `Row ${idx + 1}: invalid record object.` };
    }
    const r = raw as Record<string, unknown>;
    if (!isNonEmptyStr(r.category_name, 120) || !isNonEmptyStr(r.category_slug, 100) || !SLUG_RE.test(r.category_slug.trim())) {
      return { ok: false, error: `Row ${idx + 1}: valid category_name and lowercase slug required.` };
    }
    const brandSlug = typeof r.brand_slug === 'string' ? r.brand_slug.trim() : '';
    const brandName = typeof r.brand_name === 'string' ? r.brand_name.trim() : '';
    if (brandSlug && !SLUG_RE.test(brandSlug)) {
      return { ok: false, error: `Row ${idx + 1}: invalid brand_slug.` };
    }
    if (!isNonEmptyStr(r.product_name, 160) || !isNonEmptyStr(r.product_slug, 100) || !SLUG_RE.test(r.product_slug.trim())) {
      return { ok: false, error: `Row ${idx + 1}: valid product_name and lowercase slug required.` };
    }
    const ptype = r.product_type === undefined ? 'packaged' : r.product_type;
    if (ptype !== 'packaged' && ptype !== 'fresh' && ptype !== 'weighted' && ptype !== 'other') {
      return { ok: false, error: `Row ${idx + 1}: invalid product_type.` };
    }
    if (!isNonEmptyStr(r.sku, 80)) {
      return { ok: false, error: `Row ${idx + 1}: SKU required.` };
    }
    const sku = r.sku.trim();
    if (seenSkus.has(sku)) {
      return { ok: false, error: `Row ${idx + 1}: duplicate SKU "${sku}" in batch.` };
    }
    seenSkus.add(sku);

    if (!isNonEmptyStr(r.variant_name, 100) || !isNonEmptyStr(r.unit, 40)) {
      return { ok: false, error: `Row ${idx + 1}: variant_name and unit required.` };
    }
    if (typeof r.net_quantity !== 'number' || !Number.isFinite(r.net_quantity) || r.net_quantity <= 0 || r.net_quantity > 100000) {
      return { ok: false, error: `Row ${idx + 1}: positive net_quantity required.` };
    }
    if (!isInt(r.mrp_minor, 0, 100000000) || !isInt(r.selling_price_minor, 0, r.mrp_minor) || !isInt(r.purchase_cost_minor, 0, 100000000)) {
      return { ok: false, error: `Row ${idx + 1}: integer paise prices required (selling <= MRP).` };
    }
    const taxCat = typeof r.tax_category === 'string' && r.tax_category.trim() ? r.tax_category.trim() : 'unconfigured';
    if (!TAX_CODE_RE.test(taxCat)) {
      return { ok: false, error: `Row ${idx + 1}: invalid tax_category code.` };
    }
    const active = r.is_active === undefined ? true : r.is_active;
    if (typeof active !== 'boolean') {
      return { ok: false, error: `Row ${idx + 1}: is_active must be boolean.` };
    }

    clean.push({
      category_name: r.category_name.trim(),
      category_slug: r.category_slug.trim(),
      brand_name: brandName || undefined,
      brand_slug: brandSlug || undefined,
      product_name: r.product_name.trim(),
      product_slug: r.product_slug.trim(),
      product_type: ptype,
      sku,
      barcode: typeof r.barcode === 'string' && r.barcode.trim() ? r.barcode.trim().slice(0, 80) : undefined,
      variant_name: r.variant_name.trim(),
      unit: r.unit.trim(),
      net_quantity: r.net_quantity,
      mrp_minor: r.mrp_minor,
      selling_price_minor: r.selling_price_minor,
      purchase_cost_minor: r.purchase_cost_minor,
      tax_category: taxCat,
      hsn_code: typeof r.hsn_code === 'string' && r.hsn_code.trim() ? r.hsn_code.trim().slice(0, 20) : undefined,
      is_active: active,
    });
  }
  return { ok: true, rows: clean };
}

export const ALLOWED_IMAGE_MIME: Record<string, string> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
};

export function validateImageUploadInput(contentType: unknown, sizeBytes: unknown): { ok: true; ext: string } | { ok: false; error: string } {
  if (typeof contentType !== 'string' || !Object.hasOwn(ALLOWED_IMAGE_MIME, contentType)) {
    return { ok: false, error: 'Only JPEG, PNG, or WebP images are permitted.' };
  }
  if (!isInt(sizeBytes, 1, 5242880)) {
    return { ok: false, error: 'Image size must be between 1 byte and 5 MiB.' };
  }
  return { ok: true, ext: ALLOWED_IMAGE_MIME[contentType] };
}

export function validateReturnInspectionInput(
  action: unknown,
  condition: unknown,
  restock: unknown,
  refundMinor: unknown,
  notes: unknown,
): string | null {
  if (action !== 'receive' && action !== 'inspect') return 'Invalid return action.';
  if (action === 'receive') return null;
  if (condition !== 'unopened_resellable' && condition !== 'opened_damaged' && condition !== 'expired' && condition !== 'missing') {
    return 'Valid inspection condition required.';
  }
  if (!isInt(restock, 0, 100000)) return 'Invalid restock quantity.';
  if (restock > 0 && condition !== 'unopened_resellable') return 'Only unopened resellable items can be restocked.';
  if (!isInt(refundMinor, 0, 100000000)) return 'Invalid refund amount.';
  if (!isNonEmptyStr(notes, 1000)) return 'Inspection notes required (1-1000 characters).';
  return null;
}
