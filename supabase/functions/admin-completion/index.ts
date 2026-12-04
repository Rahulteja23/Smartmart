import { admin, customer, HttpError, json, methods, rpc, serve, uuid } from '../_shared/http.ts';
import { mockRefund, razorpayRefund } from '../_shared/refund-provider.ts';
import { validateBulkCatalogRows, validateReturnInspectionInput } from '../_shared/completion-input.ts';

serve(async (req) => {
  const actor = await customer(req);
  const b = await json(req);
  const db = admin();

  if (b.action === 'bi_report') {
    const days = b.days ?? 30;
    if (!Number.isInteger(days) || days < 1 || days > 366) {
      throw new HttpError(400, 'Invalid reporting period');
    }
    return rpc(db, 'admin_bi_report', { p_actor: actor.id, p_days: days });
  }

  if (b.action === 'process_return') {
    const err = validateReturnInspectionInput(b.step, b.condition, b.restock ?? 0, b.refund_minor ?? 0, b.notes ?? '');
    if (err) throw new HttpError(400, err);
    return rpc(db, 'admin_process_return', {
      p_actor: actor.id,
      p_key: uuid(b.key),
      p_return: uuid(b.returnId),
      p_action: b.step,
      p_condition: b.step === 'inspect' ? b.condition : null,
      p_restock: b.step === 'inspect' ? b.restock : 0,
      p_refund_minor: b.step === 'inspect' ? b.refund_minor : 0,
      p_notes: typeof b.notes === 'string' ? b.notes : '',
    });
  }

  if (b.action === 'cancel_paid_order') {
    if (typeof b.reason !== 'string' || !b.reason.trim() || b.reason.length > 500) {
      throw new HttpError(400, 'Cancellation reason required (1-500 characters)');
    }
    return rpc(db, 'admin_cancel_paid_order', {
      p_actor: actor.id,
      p_key: uuid(b.key),
      p_order: uuid(b.orderId),
      p_reason: b.reason.trim(),
    });
  }

  if (b.action === 'cancelled_refund') {
    if (!Number.isSafeInteger(b.amount) || b.amount <= 0 || b.amount > 100000000 || typeof b.reason !== 'string' || !b.reason.trim() || b.reason.length > 500) {
      throw new HttpError(400, 'Invalid refund');
    }
    const r = await rpc<{
      id: string;
      status: string;
      provider: string;
      provider_payment_id: string;
      provider_refund_id: string | null;
      amount_minor: number;
    }>(db, 'admin_cancelled_refund_begin', {
      p_actor: actor.id,
      p_payment: uuid(b.paymentId),
      p_key: uuid(b.key),
      p_amount: b.amount,
      p_reason: b.reason.trim(),
    });
    if (['succeeded', 'failed', 'rejected'].includes(r.status)) {
      return { id: r.id, status: r.status, provider: r.provider };
    }
    const input = {
      id: r.id,
      provider: r.provider,
      paymentRef: r.provider_payment_id,
      amount: r.amount_minor,
      refundRef: r.provider_refund_id,
    };
    let evidence;
    try {
      if (r.provider === 'mock') {
        evidence = mockRefund(input, methods().includes('mock'));
      } else if (r.provider === 'razorpay' && methods().includes('razorpay')) {
        evidence = await razorpayRefund(input, Deno.env.get('RAZORPAY_KEY_ID') ?? '', Deno.env.get('RAZORPAY_KEY_SECRET') ?? '');
      } else {
        throw new Error('Provider disabled');
      }
    } catch {
      throw new HttpError(503, 'Refund remains processing. Retry the same refund record.');
    }
    const status = await rpc(db, 'admin_refund_finish', {
      p_actor: actor.id,
      p_refund: r.id,
      p_ref: evidence.ref,
      p_payment_ref: evidence.paymentRef,
      p_amount: evidence.amount,
      p_status: evidence.status,
    });
    return { id: r.id, status, provider: r.provider };
  }

  if (b.action === 'bulk_import') {
    const valid = validateBulkCatalogRows(b.rows);
    if (!valid.ok) throw new HttpError(400, valid.error);
    return rpc(db, 'admin_bulk_import_catalog', {
      p_actor: actor.id,
      p_key: uuid(b.key),
      p_rows: valid.rows,
    });
  }

  if (b.action === 'stock_count') {
    if (!Number.isSafeInteger(b.counted) || b.counted < 0 || b.counted > 1000000 || typeof b.note !== 'string' || !b.note.trim() || b.note.length > 500) {
      throw new HttpError(400, 'Invalid stock count input');
    }
    return rpc(db, 'admin_stock_count', {
      p_actor: actor.id,
      p_key: uuid(b.key),
      p_batch: uuid(b.batchId),
      p_counted: b.counted,
      p_note: b.note.trim(),
    });
  }

  if (b.action === 'tax_category') {
    if (typeof b.code !== 'string' || typeof b.label !== 'string' || !Number.isInteger(b.gst_bps) || typeof b.tax_inclusive !== 'boolean') {
      throw new HttpError(400, 'Invalid tax category');
    }
    return {
      code: await rpc(db, 'admin_upsert_tax_category', {
        p_actor: actor.id,
        p_code: b.code.trim(),
        p_label: b.label.trim(),
        p_hsn: typeof b.hsn_code === 'string' ? b.hsn_code.trim() : '',
        p_gst_bps: b.gst_bps,
        p_inclusive: b.tax_inclusive,
      }),
    };
  }

  if (b.action === 'extended_setting') {
    if (typeof b.settingKey !== 'string' || typeof b.value !== 'string') {
      throw new HttpError(400, 'Invalid setting');
    }
    return rpc(db, 'admin_update_extended_setting', {
      p_actor: actor.id,
      p_key: uuid(b.key),
      p_setting_key: b.settingKey.trim(),
      p_value: b.value.trim(),
    });
  }

  throw new HttpError(400, 'Invalid admin completion action');
});
