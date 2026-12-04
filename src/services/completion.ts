import { supabase } from '@/lib/supabase';
import { adminInvoke } from '@/services/admin';
import type { BulkCatalogRow } from '../../supabase/functions/_shared/completion-input';

export type TaxCategory = {
  code: string;
  label: string;
  hsn_code: string;
  gst_bps: number;
  tax_inclusive: boolean;
  updated_at: string;
};

export type ReturnInspection = {
  return_request_id: string;
  inspector_id: string;
  condition: 'unopened_resellable' | 'opened_damaged' | 'expired' | 'missing';
  restock_quantity: number;
  waste_quantity: number;
  refund_amount_minor: number;
  notes: string;
  inspected_at: string;
};

export type GstInvoice = {
  id: string;
  order_id: string;
  invoice_number: string;
  invoice_date: string;
  subtotal_minor: number;
  tax_minor: number;
  total_minor: number;
  gstin_snapshot: string | null;
  tax_breakdown: {
    store_name?: string;
    store_address?: string;
    store_gstin?: string;
    store_state?: string;
    intra_state?: boolean;
    taxable_minor?: number;
    cgst_minor?: number;
    sgst_minor?: number;
    igst_minor?: number;
    delivery_fee_minor?: number;
    discount_minor?: number;
    disclaimer?: string;
  };
  invoice_items: {
    order_item_id: string;
    name: string;
    sku: string;
    hsn_code: string;
    quantity: number;
    gst_bps: number;
    taxable_minor: number;
    cgst_minor: number;
    sgst_minor: number;
    igst_minor: number;
    line_total_minor: number;
  }[];
};

export type BiReport = {
  days: number;
  orders_total: number;
  orders_delivered: number;
  orders_cancelled: number;
  completion_rate_pct: number;
  cod_collected_minor: number;
  cod_aov_minor: number;
  gross_margin_estimate_minor: number;
  test_captures_minor: number;
  refunds_succeeded_minor: number;
  total_active_variants: number;
  stockout_variants: number;
  expiry_expired_units: number;
  expiry_loss_estimate_minor: number;
  top_products: { name: string; sku: string; units: number; gross_minor: number; margin_est_minor: number }[];
  slow_moving: { name: string; sku: string; quantity_on_hand: number; units_sold: number }[];
  monthly_sales: { month: string; orders: number; delivered: number; cod_minor: number }[];
  employee_performance: { employee_code: string; full_name: string; picks: number; packs: number; deliveries: number }[];
};

export type NotificationDelivery = {
  id: string;
  channel: 'email' | 'sms' | 'whatsapp';
  recipient: string;
  template: string;
  provider: string;
  status: 'queued' | 'captured_dev' | 'sent' | 'failed';
  provider_message_id: string | null;
  error_message: string | null;
  created_at: string;
};

export type LoyaltyRedemptionResult = {
  code: string;
  discount_minor: number;
  points_redeemed: number;
  remaining_balance: number;
  minimum_order_minor: number;
};

function dbClient() {
  if (!supabase) throw new Error('Supabase not configured');
  return supabase;
}

export async function taxCategories(): Promise<TaxCategory[]> {
  const { data, error } = await dbClient().from('tax_categories').select('*').order('gst_bps').order('code');
  if (error) throw new Error('Unable to load tax categories');
  return (data ?? []) as TaxCategory[];
}

export async function extendedSettings(): Promise<{ key: string; value: unknown; updated_at: string }[]> {
  const { data, error } = await dbClient()
    .from('application_settings')
    .select('key,value,updated_at')
    .in('key', [
      'store.name',
      'store.contact',
      'store.address',
      'store.hours',
      'store.tax_note',
      'store.gstin',
      'store.state_code',
      'loyalty.point_value_paise',
      'loyalty.min_redeem_points',
      'loyalty.max_redeem_points',
    ])
    .order('key');
  if (error) throw new Error('Unable to load settings');
  return (data ?? []) as { key: string; value: unknown; updated_at: string }[];
}

export async function returnInspections(): Promise<ReturnInspection[]> {
  const { data, error } = await dbClient()
    .from('return_inspections')
    .select('*')
    .order('inspected_at', { ascending: false })
    .limit(50);
  if (error) throw new Error('Unable to load return inspections');
  return (data ?? []) as ReturnInspection[];
}

export async function notificationDeliveries(): Promise<NotificationDelivery[]> {
  const { data, error } = await dbClient()
    .from('notification_deliveries')
    .select('id,channel,recipient,template,provider,status,provider_message_id,error_message,created_at')
    .order('created_at', { ascending: false })
    .limit(50);
  if (error) throw new Error('Unable to load notification deliveries');
  return (data ?? []) as NotificationDelivery[];
}

export const adminBiReport = (days = 30) =>
  adminInvoke<BiReport>('admin-completion', { action: 'bi_report', days });

export const adminProcessReturn = (payload: {
  key: string;
  returnId: string;
  step: 'receive' | 'inspect';
  condition?: 'unopened_resellable' | 'opened_damaged' | 'expired' | 'missing';
  restock?: number;
  refund_minor?: number;
  notes?: string;
}) => adminInvoke<Record<string, unknown>>('admin-completion', { action: 'process_return', ...payload });

export const adminCancelPaidOrder = (orderId: string, reason: string, key: string) =>
  adminInvoke<Record<string, unknown>>('admin-completion', { action: 'cancel_paid_order', orderId, reason, key });

export const adminCancelledRefund = (paymentId: string, amount: number, reason: string, key: string) =>
  adminInvoke<Record<string, unknown>>('admin-completion', { action: 'cancelled_refund', paymentId, amount, reason, key });

export const adminBulkImport = (rows: BulkCatalogRow[], key: string) =>
  adminInvoke<{ imported: number }>('admin-completion', { action: 'bulk_import', rows, key });

export const adminStockCount = (batchId: string, counted: number, note: string, key: string) =>
  adminInvoke<Record<string, unknown>>('admin-completion', { action: 'stock_count', batchId, counted, note, key });

export const adminUpsertTaxCategory = (payload: {
  code: string;
  label: string;
  hsn_code: string;
  gst_bps: number;
  tax_inclusive: boolean;
}) => adminInvoke<{ code: string }>('admin-completion', { action: 'tax_category', ...payload });

export const adminUpdateExtendedSetting = (settingKey: string, value: string, key: string) =>
  adminInvoke<{ key: string; value: string }>('admin-completion', { action: 'extended_setting', settingKey, value, key });

export async function uploadProductImageFile(
  productId: string,
  file: File,
  altText: string,
  primary: boolean,
  key: string,
) {
  const prep = await adminInvoke<{ path: string; signedUrl: string; token: string }>('admin-image-upload', {
    action: 'prepare_upload',
    productId,
    fileName: file.name,
    contentType: file.type,
    sizeBytes: file.size,
  });

  const { error: uploadErr } = await dbClient().storage
    .from('product-images')
    .uploadToSignedUrl(prep.path, prep.token, file, { contentType: file.type });
  if (uploadErr) throw new Error('Image upload to storage failed');

  return adminInvoke<{ id: string }>('admin-image-upload', {
    action: 'confirm_upload',
    productId,
    path: prep.path,
    altText,
    primary,
    key,
  });
}

export const deleteProductImage = (productId: string, imageId: string) =>
  adminInvoke<{ deleted_path: string }>('admin-image-upload', { action: 'delete', productId, imageId });

export const reorderProductImages = (productId: string, imageIds: string[]) =>
  adminInvoke<{ reordered: number }>('admin-image-upload', { action: 'reorder', productId, imageIds });

export const generateGstInvoice = (orderId: string) =>
  adminInvoke<GstInvoice>('generate-invoice', { orderId });

export const redeemLoyaltyPoints = (points: number, key: string) =>
  adminInvoke<LoyaltyRedemptionResult>('redeem-loyalty', { points, key });

export const sendOrderNotification = (payload: {
  channel: 'email' | 'sms' | 'whatsapp';
  recipient: string;
  template: string;
  subject: string;
  body: string;
  orderId?: string;
  userId?: string;
}) => adminInvoke<NotificationDelivery>('send-order-notification', payload);
