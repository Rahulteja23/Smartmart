import { useState, type ChangeEvent } from 'react';
import { Link, useParams } from 'react-router-dom';
import { Button } from '@/components/ui/button';
import * as adminApi from '@/services/admin';
import * as api from '@/services/completion';
import { Data, Header, field, panel, useAdminAction, useAdminQuery, exportPage } from './shared';
import { EmployeeOrderDetail } from '@/pages/employee/orders';
import { money, humanStatus } from '@/lib/storefront-utils';
import { validateBulkCatalogRows, type BulkCatalogRow } from '../../../supabase/functions/_shared/completion-input';

export function AdminBiPanel() {
  const [days, setDays] = useState(30);
  const q = useAdminQuery(['bi-report', days], () => api.adminBiReport(days));

  return (
    <section className="space-y-5 mt-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-xl font-bold text-primary">Business intelligence &amp; operational metrics</h2>
          <p className="text-xs text-slate-600">
            Derived from live PostgreSQL queries. Staff-attested COD metrics are separated from test captures; margin and expiry losses use recorded variant purchase cost.
          </p>
        </div>
        <label className="text-sm flex items-center gap-2">
          Window
          <select className={field} value={days} onChange={(e) => setDays(Number(e.target.value))}>
            {[7, 30, 90, 365].map((n) => (
              <option key={n} value={n}>
                {n} days
              </option>
            ))}
          </select>
        </label>
      </div>
      <Data query={q}>
        {(d) => (
          <>
            <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
              {[
                ['Completion rate', `${d.completion_rate_pct}% (${d.orders_delivered}/${d.orders_total})`],
                ['COD average order value', money(d.cod_aov_minor)],
                ['Gross margin est. (COD)', money(d.gross_margin_estimate_minor)],
                ['Stockout variants', `${d.stockout_variants} / ${d.total_active_variants}`],
                ['Cancelled orders', String(d.orders_cancelled)],
                ['Succeeded refunds', money(d.refunds_succeeded_minor)],
                ['Expired stock units', String(d.expiry_expired_units)],
                ['Expiry loss est.', money(d.expiry_loss_estimate_minor)],
              ].map(([label, val]) => (
                <div key={label} className={panel}>
                  <p className="text-xs text-slate-600">{label}</p>
                  <strong className="text-xl text-primary">{val}</strong>
                </div>
              ))}
            </div>

            <div className="grid lg:grid-cols-2 gap-4">
              <section className={panel}>
                <div className="flex justify-between items-center">
                  <h3 className="font-bold">Top-selling products (COD delivered)</h3>
                  <Button
                    variant="outline"
                    disabled={!d.top_products.length}
                    onClick={() => exportPage(d.top_products, ['name', 'sku', 'units', 'gross_minor', 'margin_est_minor'], 'top-products')}
                  >
                    CSV
                  </Button>
                </div>
                {d.top_products.length ? (
                  <table className="w-full text-xs text-left">
                    <thead>
                      <tr className="border-b">
                        <th className="py-1">Product</th>
                        <th>SKU</th>
                        <th>Units</th>
                        <th>Gross</th>
                        <th>Margin est.</th>
                      </tr>
                    </thead>
                    <tbody>
                      {d.top_products.map((r) => (
                        <tr key={r.sku} className="border-b">
                          <td className="py-1">{r.name}</td>
                          <td>{r.sku}</td>
                          <td>{r.units}</td>
                          <td>{money(r.gross_minor)}</td>
                          <td>{money(r.margin_est_minor)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                ) : (
                  <p className="text-sm text-slate-600">No delivered COD sales in period.</p>
                )}
              </section>

              <section className={panel}>
                <div className="flex justify-between items-center">
                  <h3 className="font-bold">Slow-moving inventory</h3>
                  <Button
                    variant="outline"
                    disabled={!d.slow_moving.length}
                    onClick={() => exportPage(d.slow_moving, ['name', 'sku', 'quantity_on_hand', 'units_sold'], 'slow-moving')}
                  >
                    CSV
                  </Button>
                </div>
                {d.slow_moving.length ? (
                  <table className="w-full text-xs text-left">
                    <thead>
                      <tr className="border-b">
                        <th className="py-1">Product</th>
                        <th>SKU</th>
                        <th>On hand</th>
                        <th>Sold</th>
                      </tr>
                    </thead>
                    <tbody>
                      {d.slow_moving.map((r) => (
                        <tr key={r.sku} className="border-b">
                          <td className="py-1">{r.name}</td>
                          <td>{r.sku}</td>
                          <td>{r.quantity_on_hand}</td>
                          <td>{r.units_sold}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                ) : (
                  <p className="text-sm text-slate-600">No slow-moving stock flagged.</p>
                )}
              </section>

              <section className={panel}>
                <h3 className="font-bold">Monthly sales summary</h3>
                {d.monthly_sales.length ? (
                  <table className="w-full text-xs text-left">
                    <thead>
                      <tr className="border-b">
                        <th className="py-1">Month</th>
                        <th>Orders</th>
                        <th>Delivered</th>
                        <th>COD gross</th>
                      </tr>
                    </thead>
                    <tbody>
                      {d.monthly_sales.map((m) => (
                        <tr key={m.month} className="border-b">
                          <td className="py-1">{m.month}</td>
                          <td>{m.orders}</td>
                          <td>{m.delivered}</td>
                          <td>{money(m.cod_minor)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                ) : (
                  <p className="text-sm text-slate-600">No orders recorded.</p>
                )}
              </section>

              <section className={panel}>
                <h3 className="font-bold">Employee fulfillment operations</h3>
                <p className="text-xs text-slate-600">Operational audit counts only (not attendance/payroll).</p>
                {d.employee_performance.length ? (
                  <table className="w-full text-xs text-left">
                    <thead>
                      <tr className="border-b">
                        <th className="py-1">Code</th>
                        <th>Name</th>
                        <th>Picks</th>
                        <th>Packs</th>
                        <th>Deliveries</th>
                      </tr>
                    </thead>
                    <tbody>
                      {d.employee_performance.map((e) => (
                        <tr key={e.employee_code} className="border-b">
                          <td className="py-1">{e.employee_code}</td>
                          <td>{e.full_name || '—'}</td>
                          <td>{e.picks}</td>
                          <td>{e.packs}</td>
                          <td>{e.deliveries}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                ) : (
                  <p className="text-sm text-slate-600">No active employee profiles.</p>
                )}
              </section>
            </div>
          </>
        )}
      </Data>
    </section>
  );
}

const CSV_TEMPLATE =
  'category_name,category_slug,brand_name,brand_slug,product_name,product_slug,product_type,sku,barcode,variant_name,unit,net_quantity,mrp_minor,selling_price_minor,purchase_cost_minor,tax_category,hsn_code,is_active\n' +
  'Staples,staples,SmartMart Demo,smartmart-demo,Demo Basmati Rice,demo-basmati-rice,packaged,DEMO-BASMATI-1,,1 kg,kg,1,12000,10500,8500,gst_0,1006,true';

function parseCsvLines(text: string): { rows: BulkCatalogRow[]; error: string | null } {
  const lines = text
    .split(/\r?\n/)
    .map((l) => l.trim())
    .filter(Boolean);
  if (lines.length < 2) return { rows: [], error: 'Provide a header line and at least one product row.' };
  const headers = lines[0].split(',').map((h) => h.trim());
  const parsed: Record<string, unknown>[] = [];
  for (let i = 1; i < lines.length; i++) {
    const vals = lines[i].split(',').map((v) => v.trim());
    if (vals.length !== headers.length) {
      return { rows: [], error: `Line ${i + 1}: column count mismatch.` };
    }
    const obj: Record<string, unknown> = {};
    headers.forEach((h, idx) => {
      const val = vals[idx];
      if (['net_quantity', 'mrp_minor', 'selling_price_minor', 'purchase_cost_minor'].includes(h)) {
        obj[h] = Number(val);
      } else if (h === 'is_active') {
        obj[h] = val === '' ? true : val.toLowerCase() === 'true';
      } else {
        obj[h] = val;
      }
    });
    parsed.push(obj);
  }
  const checked = validateBulkCatalogRows(parsed);
  if (!checked.ok) return { rows: [], error: checked.error };
  return { rows: checked.rows, error: null };
}

export function AdminBulkImport() {
  const [csvText, setCsvText] = useState('');
  const [preview, setPreview] = useState<{ rows: BulkCatalogRow[]; error: string | null } | null>(null);
  const a = useAdminAction();

  function downloadTemplate() {
    const blob = new Blob([CSV_TEMPLATE], { type: 'text/csv;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = 'smartmart-catalog-import-template.csv';
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  function handleFile(e: ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;
    void file.text().then((t) => {
      setCsvText(t);
      setPreview(parseCsvLines(t));
    });
  }

  return (
    <section className="space-y-4">
      <Header
        title="Bulk catalog CSV import"
        description="Validate categories, brands, products, variants, HSN/tax categories and integer paise prices before committing atomically."
      />
      <div className={panel}>
        <div className="flex flex-wrap gap-2 items-center">
          <Button type="button" variant="outline" onClick={downloadTemplate}>
            Download CSV template
          </Button>
          <input type="file" accept=".csv,text/csv" aria-label="Upload catalog CSV" onChange={handleFile} />
        </div>
        <label className="grid gap-1 text-sm">
          CSV contents (up to 100 rows)
          <textarea
            className={field}
            rows={7}
            value={csvText}
            onChange={(e) => {
              setCsvText(e.target.value);
              setPreview(null);
            }}
            placeholder={CSV_TEMPLATE}
          />
        </label>
        <div className="flex gap-2">
          <Button type="button" variant="outline" onClick={() => setPreview(parseCsvLines(csvText))}>
            Validate &amp; preview
          </Button>
          {preview && !preview.error && preview.rows.length > 0 && (
            <Button
              type="button"
              disabled={a.busy}
              onClick={() => {
                if (window.confirm(`Import ${preview.rows.length} validated variants atomically?`)) {
                  void a.run('bulk_import', { rows: preview.rows }, (k) => api.adminBulkImport(preview.rows, k));
                }
              }}
            >
              Confirm atomic import ({preview.rows.length})
            </Button>
          )}
        </div>
        {preview?.error && <p role="alert" className="text-sm text-red-700">{preview.error}</p>}
        {preview && !preview.error && (
          <div className="overflow-x-auto border rounded-lg p-2">
            <table className="w-full text-xs text-left">
              <thead>
                <tr className="border-b">
                  <th className="py-1">SKU</th>
                  <th>Product</th>
                  <th>Variant</th>
                  <th>MRP</th>
                  <th>Selling</th>
                  <th>Tax</th>
                </tr>
              </thead>
              <tbody>
                {preview.rows.map((r) => (
                  <tr key={r.sku} className="border-b">
                    <td className="py-1">{r.sku}</td>
                    <td>{r.product_name}</td>
                    <td>{r.variant_name}</td>
                    <td>{money(r.mrp_minor)}</td>
                    <td>{money(r.selling_price_minor)}</td>
                    <td>{r.tax_category}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {a.feedback}
      </div>
    </section>
  );
}

export function AdminStockCounts() {
  const batches = useAdminQuery(['batches', 0], () => adminApi.records('batches', 0));
  const [batchId, setBatchId] = useState('');
  const [counted, setCounted] = useState(0);
  const [note, setNote] = useState('');
  const a = useAdminAction();

  return (
    <section className="space-y-4">
      <Header
        title="Physical stock counts"
        description="Reconcile physical shelf counts per batch. Adjustments respecting reserved stock are logged in stock_movements and audit_logs."
      />
      <Data query={batches}>
        {(rows) => (
          <div className={panel}>
            <form
              className="grid gap-3 max-w-lg"
              onSubmit={(e) => {
                e.preventDefault();
                if (window.confirm('Apply physical stock count adjustment?')) {
                  void a.run('stock_count', { batchId, counted, note }, (k) => api.adminStockCount(batchId, counted, note, k));
                }
              }}
            >
              <label className="grid gap-1 text-sm">
                Inventory batch
                <select className={field} required value={batchId} onChange={(e) => setBatchId(e.target.value)}>
                  <option value="">Choose batch</option>
                  {rows.map((r) => (
                    <option key={String(r.id)} value={String(r.id)}>
                      {String(r.batch_number)} · Remaining {String(r.quantity_remaining)} · Exp {String(r.expiry_date ?? 'none')}
                    </option>
                  ))}
                </select>
              </label>
              <label className="grid gap-1 text-sm">
                Counted physical units
                <input
                  className={field}
                  type="number"
                  min={0}
                  step={1}
                  required
                  value={counted}
                  onChange={(e) => setCounted(Number(e.target.value))}
                />
              </label>
              <label className="grid gap-1 text-sm">
                Audit reason / cycle count ref
                <input className={field} required maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} />
              </label>
              <Button disabled={a.busy || !batchId}>Record stock count</Button>
            </form>
            {a.feedback}
          </div>
        )}
      </Data>
    </section>
  );
}

export function AdminImageManager() {
  const images = useAdminQuery(['product-images', 0], () => adminApi.records('product-images', 0));
  const products = useAdminQuery(['products', 0], () => adminApi.records('products', 0));
  const [productId, setProductId] = useState('');
  const [altText, setAltText] = useState('');
  const [primary, setPrimary] = useState(true);
  const [file, setFile] = useState<File | null>(null);
  const a = useAdminAction();

  return (
    <section className="space-y-4">
      <Header
        title="Product image management"
        description="Upload JPEG/PNG/WebP assets (up to 5 MiB) via signed server-validated Storage upload URLs, reorder or safely remove."
      />
      <div className={panel}>
        <form
          className="grid gap-3 max-w-lg"
          onSubmit={(e) => {
            e.preventDefault();
            if (!file || !productId) return;
            void a.run('upload_image', { productId, name: file.name, size: file.size }, (k) =>
              api.uploadProductImageFile(productId, file, altText, primary, k),
            );
          }}
        >
          <label className="grid gap-1 text-sm">
            Product
            <select className={field} required value={productId} onChange={(e) => setProductId(e.target.value)}>
              <option value="">Choose product</option>
              {products.data?.map((p) => (
                <option key={String(p.id)} value={String(p.id)}>
                  {String(p.name)} ({String(p.slug)})
                </option>
              ))}
            </select>
          </label>
          <label className="grid gap-1 text-sm">
            Image file (JPEG, PNG, WebP · max 5 MiB)
            <input
              type="file"
              accept="image/jpeg,image/png,image/webp"
              required
              onChange={(e) => setFile(e.target.files?.[0] ?? null)}
            />
          </label>
          <label className="grid gap-1 text-sm">
            Alt text
            <input className={field} maxLength={200} value={altText} onChange={(e) => setAltText(e.target.value)} />
          </label>
          <label className="flex items-center gap-2 text-sm">
            <input type="checkbox" checked={primary} onChange={(e) => setPrimary(e.target.checked)} />
            Set as primary product image
          </label>
          <Button disabled={a.busy || !file || !productId}>Upload &amp; link image</Button>
        </form>
        {a.feedback}
      </div>

      <Data query={images}>
        {(rows) => (
          <div className={`${panel} overflow-x-auto`}>
            <h2 className="font-bold">Linked product images</h2>
            <table className="w-full text-xs text-left">
              <thead>
                <tr className="border-b">
                  <th className="py-1">Product ID</th>
                  <th>Storage path</th>
                  <th>Primary</th>
                  <th>Actions</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((r) => (
                  <tr key={String(r.id)} className="border-b">
                    <td className="py-1 break-all">{String(r.product_id)}</td>
                    <td className="break-all">{String(r.storage_path)}</td>
                    <td>{r.is_primary ? 'Yes' : 'No'}</td>
                    <td className="flex gap-2 py-1">
                      {!r.is_primary && (
                        <Button
                          variant="outline"
                          disabled={a.busy}
                          onClick={() => {
                            const sameProd = rows
                              .filter((x) => x.product_id === r.product_id)
                              .map((x) => String(x.id));
                            const reordered = [String(r.id), ...sameProd.filter((x) => x !== String(r.id))];
                            void a.run('reorder_img', { productId: r.product_id, reordered }, () =>
                              api.reorderProductImages(String(r.product_id), reordered),
                            );
                          }}
                        >
                          Make primary
                        </Button>
                      )}
                      <Button
                        variant="outline"
                        disabled={a.busy}
                        onClick={() => {
                          if (window.confirm('Delete this image from database and Storage?')) {
                            void a.run('delete_img', { id: r.id }, () =>
                              api.deleteProductImage(String(r.product_id), String(r.id)),
                            );
                          }
                        }}
                      >
                        Delete
                      </Button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Data>
    </section>
  );
}

export function AdminSettingsExtended({ mode }: { mode: 'taxes' | 'payments' | 'integrations' }) {
  const taxes = useAdminQuery(['tax-categories'], api.taxCategories);
  const settings = useAdminQuery(['extended-settings'], api.extendedSettings);
  const deliveries = useAdminQuery(['notification-deliveries'], api.notificationDeliveries);
  const a = useAdminAction();

  const [code, setCode] = useState('gst_5');
  const [label, setLabel] = useState('');
  const [hsn, setHsn] = useState('');
  const [bps, setBps] = useState(500);
  const [inclusive, setInclusive] = useState(true);

  const [settingKey, setSettingKey] = useState(mode === 'taxes' ? 'store.gstin' : 'loyalty.point_value_paise');
  const [settingVal, setSettingVal] = useState('');

  const [notifChannel, setNotifChannel] = useState<'email' | 'sms' | 'whatsapp'>('email');
  const [notifRecipient, setNotifRecipient] = useState('');
  const [notifSubject, setNotifSubject] = useState('SmartMart order notification');
  const [notifBody, setNotifBody] = useState('Your SmartMart order status has been updated.');

  return (
    <section className="space-y-5">
      <Header
        title={mode === 'taxes' ? 'Tax & GST configuration' : mode === 'payments' ? 'Payments & loyalty policy' : 'Communication & AI integrations'}
        description={
          mode === 'taxes'
            ? 'Configure GST slab rates and store GSTIN. Tax rules must be verified by a qualified accountant before commercial billing.'
            : mode === 'payments'
              ? 'Review active payment policy and configure loyalty redemption parameters.'
              : 'Inspect external communication delivery logs and test configured or dev-capture notification channels.'
        }
      />

      {mode === 'taxes' && (
        <>
          <Data query={taxes}>
            {(rows) => (
              <div className={`${panel} overflow-x-auto`}>
                <h2 className="font-bold">Tax categories</h2>
                <table className="w-full text-xs text-left">
                  <thead>
                    <tr className="border-b">
                      <th className="py-1">Code</th>
                      <th>Label</th>
                      <th>HSN</th>
                      <th>GST %</th>
                      <th>Inclusive</th>
                    </tr>
                  </thead>
                  <tbody>
                    {rows.map((r) => (
                      <tr key={r.code} className="border-b">
                        <td className="py-1">{r.code}</td>
                        <td>{r.label}</td>
                        <td>{r.hsn_code || '—'}</td>
                        <td>{(r.gst_bps / 100).toFixed(2)}%</td>
                        <td>{r.tax_inclusive ? 'Yes' : 'No'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </Data>

          <form
            className={`${panel} max-w-lg`}
            onSubmit={(e) => {
              e.preventDefault();
              void a.run('tax_category', { code, label, hsn, bps, inclusive }, () =>
                api.adminUpsertTaxCategory({ code, label, hsn_code: hsn, gst_bps: bps, tax_inclusive: inclusive }),
              );
            }}
          >
            <h2 className="font-bold">Create or update tax category</h2>
            <label className="grid gap-1 text-sm">
              Code (lowercase + underscores)
              <input className={field} required pattern="[a-z0-9_]{2,40}" value={code} onChange={(e) => setCode(e.target.value)} />
            </label>
            <label className="grid gap-1 text-sm">
              Label
              <input className={field} required value={label} onChange={(e) => setLabel(e.target.value)} />
            </label>
            <label className="grid gap-1 text-sm">
              Default HSN code
              <input className={field} maxLength={20} value={hsn} onChange={(e) => setHsn(e.target.value)} />
            </label>
            <label className="grid gap-1 text-sm">
              GST basis points (e.g. 500 = 5%, 1800 = 18%)
              <input className={field} type="number" min={0} max={2800} step={1} required value={bps} onChange={(e) => setBps(Number(e.target.value))} />
            </label>
            <label className="flex items-center gap-2 text-sm">
              <input type="checkbox" checked={inclusive} onChange={(e) => setInclusive(e.target.checked)} />
              Catalog prices are GST-inclusive
            </label>
            <Button disabled={a.busy}>Save tax category</Button>
          </form>
        </>
      )}

      {mode !== 'integrations' && (
        <div className={`${panel} max-w-lg`}>
          <h2 className="font-bold">Store &amp; loyalty configuration</h2>
          <Data query={settings}>
            {(rows) => (
              <div className="text-xs space-y-1">
                {rows.map((s) => (
                  <p key={s.key}>
                    <strong>{s.key}:</strong> {String(s.value)}
                  </p>
                ))}
              </div>
            )}
          </Data>
          <form
            className="grid gap-3 pt-2 border-t"
            onSubmit={(e) => {
              e.preventDefault();
              void a.run('extended_setting', { settingKey, settingVal }, (k) =>
                api.adminUpdateExtendedSetting(settingKey, settingVal, k),
              );
            }}
          >
            <label className="grid gap-1 text-sm">
              Setting key
              <select className={field} value={settingKey} onChange={(e) => setSettingKey(e.target.value)}>
                {(mode === 'taxes'
                  ? ['store.gstin', 'store.state_code']
                  : ['loyalty.point_value_paise', 'loyalty.min_redeem_points', 'loyalty.max_redeem_points']
                ).map((k) => (
                  <option key={k} value={k}>
                    {k}
                  </option>
                ))}
              </select>
            </label>
            <label className="grid gap-1 text-sm">
              Value
              <input className={field} required value={settingVal} onChange={(e) => setSettingVal(e.target.value)} />
            </label>
            <Button disabled={a.busy}>Save setting</Button>
          </form>
        </div>
      )}

      {mode === 'integrations' && (
        <>
          <form
            className={`${panel} max-w-lg`}
            onSubmit={(e) => {
              e.preventDefault();
              void a.run('send_notification', { notifChannel, notifRecipient, notifSubject }, () =>
                api.sendOrderNotification({
                  channel: notifChannel,
                  recipient: notifRecipient,
                  template: 'admin_test_notice',
                  subject: notifSubject,
                  body: notifBody,
                }),
              );
            }}
          >
            <h2 className="font-bold">Dispatch / test notification</h2>
            <p className="text-xs text-slate-600">
              Uses external Email/SMS/WhatsApp providers only when HTTPS endpoints and API secrets are configured in Edge env; otherwise records an explicit dev_capture log.
            </p>
            <label className="grid gap-1 text-sm">
              Channel
              <select className={field} value={notifChannel} onChange={(e) => setNotifChannel(e.target.value as 'email' | 'sms' | 'whatsapp')}>
                <option value="email">Email</option>
                <option value="sms">SMS</option>
                <option value="whatsapp">WhatsApp</option>
              </select>
            </label>
            <label className="grid gap-1 text-sm">
              Recipient
              <input className={field} required value={notifRecipient} onChange={(e) => setNotifRecipient(e.target.value)} placeholder="customer@example.invalid or +919999999999" />
            </label>
            <label className="grid gap-1 text-sm">
              Subject
              <input className={field} required value={notifSubject} onChange={(e) => setNotifSubject(e.target.value)} />
            </label>
            <label className="grid gap-1 text-sm">
              Message body
              <textarea className={field} required value={notifBody} onChange={(e) => setNotifBody(e.target.value)} />
            </label>
            <Button disabled={a.busy}>Send / capture notification</Button>
          </form>

          <Data query={deliveries}>
            {(rows) => (
              <div className={`${panel} overflow-x-auto`}>
                <h2 className="font-bold">Notification delivery audit</h2>
                <table className="w-full text-xs text-left">
                  <thead>
                    <tr className="border-b">
                      <th className="py-1">Channel</th>
                      <th>Recipient</th>
                      <th>Provider</th>
                      <th>Status</th>
                      <th>Created</th>
                    </tr>
                  </thead>
                  <tbody>
                    {rows.map((r) => (
                      <tr key={r.id} className="border-b">
                        <td className="py-1">{r.channel}</td>
                        <td>{r.recipient}</td>
                        <td>{r.provider}</td>
                        <td>{r.status}</td>
                        <td>{new Date(r.created_at).toLocaleString('en-IN')}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </Data>
        </>
      )}

      {a.feedback}
    </section>
  );
}

export function AdminOrderDetailPage() {
  const { orderId } = useParams();
  const [reason, setReason] = useState('');
  const [refundPayId, setRefundPayId] = useState('');
  const [refundAmt, setRefundAmt] = useState(0);
  const a = useAdminAction();

  return (
    <div className="space-y-6">
      <EmployeeOrderDetail />
      {orderId && (
        <section className={panel}>
          <h2 className="font-bold">Admin paid-order cancellation &amp; gateway refund</h2>
          <p className="text-xs text-slate-600">
            Cancel pre-pack paid online orders to release inventory and delivery slot holds, then process verified gateway refund.
          </p>
          <form
            className="grid gap-2 max-w-lg"
            onSubmit={(e) => {
              e.preventDefault();
              if (window.confirm('Cancel this paid order and release held stock?')) {
                void a.run('cancel_paid_order', { orderId, reason }, (k) => api.adminCancelPaidOrder(orderId, reason, k));
              }
            }}
          >
            <label className="grid gap-1 text-sm">
              Cancellation reason
              <input className={field} required maxLength={500} value={reason} onChange={(e) => setReason(e.target.value)} />
            </label>
            <Button variant="outline" disabled={a.busy}>Cancel pre-pack paid order</Button>
          </form>

          <form
            className="grid gap-2 max-w-lg pt-3 border-t"
            onSubmit={(e) => {
              e.preventDefault();
              if (window.confirm('Process verified gateway refund for cancelled order?')) {
                void a.run('cancelled_refund', { refundPayId, refundAmt, reason }, (k) =>
                  api.adminCancelledRefund(refundPayId, refundAmt, reason || 'Cancelled pre-pack order refund', k),
                );
              }
            }}
          >
            <label className="grid gap-1 text-sm">
              Payment UUID
              <input className={field} required value={refundPayId} onChange={(e) => setRefundPayId(e.target.value)} />
            </label>
            <label className="grid gap-1 text-sm">
              Refund amount (paise)
              <input className={field} type="number" min={1} step={1} required value={refundAmt} onChange={(e) => setRefundAmt(Number(e.target.value))} />
            </label>
            <Button disabled={a.busy}>Refund cancelled online payment</Button>
          </form>
          {a.feedback}
        </section>
      )}
    </div>
  );
}

export function AdminEntityDetail({ kind }: { kind: 'products' | 'purchase-orders' | 'customers' | 'employees' }) {
  const { id } = useParams();
  const q = useAdminQuery([kind, 'detail', id], () => adminApi.records(kind, 0));

  return (
    <section className="space-y-4">
      <Link className="underline text-sm text-primary" to={`/admin/${kind}`}>
        ← Back to {humanStatus(kind)}
      </Link>
      <Header title={`${humanStatus(kind)} detail`} description={`Record ID: ${id ?? ''}`} />
      <Data query={q}>
        {(rows) => {
          const match = rows.find((r) => String(r.id ?? r.user_id) === id);
          if (!match) return <p className={panel}>Record not found on first page; use list search or edit form.</p>;
          return (
            <dl className={`${panel} grid sm:grid-cols-2 gap-3 text-sm`}>
              {Object.entries(match).map(([k, v]) => (
                <div key={k}>
                  <dt className="text-xs text-slate-500">{k.replaceAll('_', ' ')}</dt>
                  <dd className="font-medium break-all">{v === null || v === undefined ? '—' : String(v)}</dd>
                </div>
              ))}
            </dl>
          );
        }}
      </Data>
    </section>
  );
}
