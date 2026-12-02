import { useState, useRef, type ReactNode, type FormEvent } from 'react';
import { Link, useParams } from 'react-router-dom';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useAuth } from '@/features/auth-context';
import { employeeNav, permitted } from '@/features/employee/navigation';
import { fingerprint, loadAttempt, saveAttempt, type PendingAttempt } from '@/features/employee/retry';
import { Button } from '@/components/ui/button';
import { Feedback } from '@/components/products/catalog-ui';
import { money, humanStatus } from '@/lib/storefront-utils';
import * as api from '@/services/employee';
import { field, panel, usePermissions, useStaffQuery, useAction, Header, Gate, Data, Form, Field, str } from './shared';
function fefoPlan(rows: api.Pick[]) { const available = new Map<string, number>(); const allocations: Record<string, number> = {}; const labels: string[] = []; let complete = true; for (const item of rows) {
    let remaining = item.quantity;
    for (const batch of item.batches) {
        const left = available.get(batch.id) ?? batch.quantity;
        const take = Math.min(remaining, left);
        if (take > 0) {
            allocations[`${item.item_id}:${batch.id}`] = take;
            labels.push(`${item.sku}: ${batch.batch_number} × ${take}`);
            available.set(batch.id, left - take);
            remaining -= take;
        }
        if (!remaining)
            break;
    }
    if (remaining)
        complete = false;
} return { allocations, labels, complete }; }
export function EmployeeOrders({ mode = 'orders' }: {
    mode?: 'orders' | 'picking' | 'packing';
}) { const [page, setPage] = useState(0); const status = mode === 'picking' ? ['confirmed', 'picking'] : mode === 'packing' ? ['picking', 'packed'] : undefined; const q = useStaffQuery(['orders', mode, page], () => api.orders(page, status)); return <><Header title={mode === 'orders' ? 'Order queue' : mode === 'picking' ? 'Picking queue' : 'Packing queue'} description="Open an order to review its state and available actions."/><Data query={q} empty={!q.data?.length}>{rows => <div className="grid gap-2">{rows.map(o => <Link to={`/employee/orders/${o.id}`} key={o.id} className="bg-white border rounded-xl p-4 flex flex-wrap justify-between gap-3"><strong>{o.order_number}</strong><span>{humanStatus(o.status)} · {humanStatus(o.payment_status)}</span><span>{money(o.total_minor)}</span></Link>)}</div>}</Data><div className="flex gap-2 mt-4"><Button variant="outline" disabled={!page} onClick={() => setPage(x => x - 1)}>Previous</Button><Button variant="outline" disabled={q.data?.length !== 30} onClick={() => setPage(x => x + 1)}>Next</Button></div></>; }
export function EmployeeOrderDetail() { const id = useParams().orderId!; const p = usePermissions(); const q = useStaffQuery(['order', id], () => api.order(id)); const canPick = permitted(p, ['orders.pick', 'orders.pack']); const picks = useStaffQuery(['picks', id], () => api.picks(id), canPick); const items = useStaffQuery(['items', id], async () => { const { data, error } = await api.staffClient().from('order_items').select('id,product_name_snapshot,sku_snapshot,quantity').eq('order_id', id); return api.checked<{
    id: string;
    product_name_snapshot: string;
    sku_snapshot: string;
    quantity: number;
}[]>(data ?? [], error); }); const alloc = useStaffQuery(['allocation', id], async () => { const ids = items.data?.map(i => i.id) ?? []; if (!ids.length)
    return []; const { data, error } = await api.staffClient().from('order_batch_allocations').select('order_item_id,batch_id,quantity').in('order_item_id', ids); return api.checked<{
    order_item_id: string;
    batch_id: string;
    quantity: number;
}[]>(data ?? [], error); }, canPick && !!items.data); const a = useAction(); return <><Header title="Order details" description="Fulfillment actions are validated by the database."/><Data query={q}>{o => <><section className={panel}><strong>{o.order_number}</strong><p>{humanStatus(o.status)} · {humanStatus(o.payment_status)} · {money(o.total_minor)}</p>{(p.includes('delivery.assigned') || p.includes('delivery.read_all')) && <p className="text-sm break-words">{['recipient_name', 'phone', 'address_line_1', 'address_line_2', 'landmark', 'city', 'state', 'postcode'].map(k => String(o.shipping_address_snapshot[k] ?? '')).filter(Boolean).join(', ')}</p>}{o.status === 'confirmed' && p.includes('orders.pick') && <Button disabled={a.busy} onClick={() => void a.run('start_pick', { id })}>Start picking</Button>}</section>{canPick && ['confirmed', 'picking'].includes(o.status) ? <Data query={picks}>{rows => <div className="grid gap-3 mt-4">{rows.map(i => <section className={panel} key={i.item_id}><h2 className="font-semibold">{i.product_name} · {i.sku}</h2><p>Verified {i.picked} / {i.quantity}</p><p className="text-xs">FEFO candidates: {i.batches.map(b => `${b.batch_number} (${b.expiry_date ?? 'no expiry'}; ${b.quantity})`).join(' · ') || 'No eligible batches'}</p>{o.status === 'picking' && p.includes('orders.pick') && <Form busy={a.busy} label="Save verified count" onSubmit={f => void a.run('pick_item', { id, item_id: i.item_id, quantity: Number(str(f, 'quantity')), code: str(f, 'code') })}><Field name="code" label="Scan barcode or enter SKU (optional)" required={false}/><Field name="quantity" label="Physically counted units" type="number" min={0} max={i.quantity} defaultValue={i.picked}/></Form>}</section>)}{o.status === 'picking' && p.includes('orders.pack') && <Form busy={a.busy || !rows.length || !fefoPlan(rows).complete || rows.some(i => i.picked !== i.quantity)} label="Confirm packing and deduct reserved stock" onSubmit={() => void a.run('pack', { id, confirmed: true, allocations: fefoPlan(rows).allocations })}><label className="flex gap-2 text-sm"><input type="checkbox" required/> I verified counts, package integrity and the exact FEFO lots listed below. Final allocation must match atomically.</label><div className="text-sm">{fefoPlan(rows).labels.map(l => <p key={l}>{l}</p>)}</div></Form>}</div>}</Data> : <Data query={items}>{rows => <div className="mt-4 grid gap-2">{rows.map(i => <div key={i.id} className={panel}>{i.product_name_snapshot} · {i.sku_snapshot} × {i.quantity}</div>)}</div>}</Data>}{canPick && ['packed', 'dispatched', 'delivered'].includes(o.status) && <Data query={alloc}>{rows => <section className={panel}><strong>Recorded batch allocations</strong>{rows.map(r => <p className="text-xs break-all" key={`${r.order_item_id}-${r.batch_id}`}>Batch {r.batch_id}: {r.quantity} units</p>)}</section>}</Data>}{a.feedback}</>}</Data></>; }
