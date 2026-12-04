import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import {
  validateBulkCatalogRows,
  validateImageUploadInput,
  validateReturnInspectionInput,
} from '../supabase/functions/_shared/completion-input.ts';
import {
  DevCaptureNotificationProvider,
  WebhookEmailProvider,
  WebhookMessagingProvider,
  selectNotificationProvider,
} from '../supabase/functions/_shared/notification-provider.ts';

const read = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const sql = read('supabase/migrations/202612010010_completion.sql');

test('completion migration uses empty search_path and service-only grants', () => {
  const defs = [...sql.matchAll(/create function[^\n]+/g)].map((m) => m[0]);
  assert.ok(defs.length >= 10);
  for (const d of defs) {
    assert.match(sql.slice(sql.indexOf(d), sql.indexOf(d) + 300), /security definer set search_path=''/);
  }
  assert.match(sql, /revoke all on function[\s\S]+admin_process_return[\s\S]+from public, anon, authenticated/);
  assert.match(sql, /grant execute on function[\s\S]+admin_process_return[\s\S]+to service_role/);
  assert.match(sql, /enable row level security/);
  assert.doesNotMatch(sql, /grant (insert|update|delete) on/i);
});

test('return inspection requires unopened condition and unexpired batch for restock', () => {
  assert.match(sql, /p_condition <> 'unopened_resellable'/);
  assert.match(sql, /alloc\.expiry_date >= private\.staff_today\(\)/);
  assert.match(sql, /reverse_order_loyalty/);
});

test('completion pgTAP plan matches authored assertions', () => {
  const t = read('supabase/tests/completion.test.sql');
  assert.equal(
    [...t.matchAll(/^select (is|throws_ok|lives_ok)\(/gm)].length,
    Number(t.match(/select plan\((\d+)\)/)[1]),
  );
  assert.match(t, /rollback;/);
});

test('bulk catalog import validator enforces schema, pricing and SKU uniqueness', () => {
  const validRow = {
    category_name: 'Staples',
    category_slug: 'staples',
    product_name: 'Test Rice',
    product_slug: 'test-rice',
    product_type: 'packaged',
    sku: 'TEST-SKU-1',
    variant_name: '1 kg',
    unit: 'kg',
    net_quantity: 1,
    mrp_minor: 10000,
    selling_price_minor: 9000,
    purchase_cost_minor: 7000,
    tax_category: 'gst_0',
    is_active: true,
  };
  assert.equal(validateBulkCatalogRows([validRow]).ok, true);
  assert.equal(validateBulkCatalogRows([validRow, validRow]).ok, false);
  assert.equal(validateBulkCatalogRows([{ ...validRow, selling_price_minor: 11000 }]).ok, false);
  assert.equal(validateBulkCatalogRows([{ ...validRow, product_slug: 'Bad Slug!' }]).ok, false);
  assert.equal(validateBulkCatalogRows([]).ok, false);
});

test('image upload and return inspection input validators reject unsafe payloads', () => {
  assert.equal(validateImageUploadInput('image/jpeg', 1024).ok, true);
  assert.equal(validateImageUploadInput('image/svg+xml', 1024).ok, false);
  assert.equal(validateImageUploadInput('image/png', 5242881).ok, false);
  assert.equal(validateImageUploadInput('image/webp', 0).ok, false);

  assert.equal(validateReturnInspectionInput('receive', null, 0, 0, ''), null);
  assert.equal(validateReturnInspectionInput('inspect', 'opened_damaged', 1, 500, 'Damaged'), 'Only unopened resellable items can be restocked.');
  assert.equal(validateReturnInspectionInput('inspect', 'unopened_resellable', 1, 500, 'Sealed pack verified'), null);
});

test('notification provider abstraction captures dev messages and handles external responses safely', async () => {
  const dev = selectNotificationProvider('email', () => '');
  assert.ok(dev instanceof DevCaptureNotificationProvider);
  const devRes = await dev.send({
    channel: 'email',
    recipient: 'customer@example.invalid',
    template: 'order_confirmed',
    subject: 'Confirmed',
    body: 'Order confirmed',
  });
  assert.equal(devRes.status, 'captured_dev');

  const okEmail = new WebhookEmailProvider('https://notify.example.invalid/send', 'secret-key', async () =>
    Response.json({ id: 'msg_123' }),
  );
  const sent = await okEmail.send({
    channel: 'email',
    recipient: 'customer@example.invalid',
    template: 'order_confirmed',
    subject: 'Confirmed',
    body: 'Order confirmed',
  });
  assert.equal(sent.status, 'sent');
  assert.equal(sent.providerMessageId, 'msg_123');

  const failWa = new WebhookMessagingProvider('https://wa.example.invalid/send', 'secret-key', async () =>
    new Response('error', { status: 502 }),
  );
  const failed = await failWa.send({
    channel: 'whatsapp',
    recipient: '+919999999999',
    template: 'order_confirmed',
    subject: 'Confirmed',
    body: 'Order confirmed',
  });
  assert.equal(failed.status, 'failed');
});
