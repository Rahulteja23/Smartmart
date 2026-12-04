import { useState } from 'react';
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { useAdminQuery } from './shared';
import { supabase } from '@/lib/supabase';
import { aftercare } from '@/services/aftercare';
import { adminProcessReturn } from '@/services/completion';
import { Button } from '@/components/ui/button';
import { useAuth } from '@/features/auth-context';
import { money } from '@/lib/storefront-utils';

type ReturnRow = {
  id: string;
  order_id: string;
  order_item_id: string;
  quantity: number;
  reason: string;
  status: string;
  updated_at: string;
  return_inspections?: {
    condition: string;
    restock_quantity: number;
    waste_quantity: number;
    refund_amount_minor: number;
    notes: string;
  } | null;
};

type ReviewRow = {
  id: string;
  rating: number;
  body: string | null;
  is_published: boolean;
  updated_at: string;
};

function ReturnInspectControls({ r, onDone }: { r: ReturnRow; onDone: () => void }) {
  const [condition, setCondition] = useState<'unopened_resellable' | 'opened_damaged' | 'expired' | 'missing'>('unopened_resellable');
  const [restock, setRestock] = useState(0);
  const [refundMinor, setRefundMinor] = useState(0);
  const [notes, setNotes] = useState('');

  const mut = useMutation({
    mutationFn: (step: 'receive' | 'inspect') =>
      adminProcessReturn({
        key: crypto.randomUUID(),
        returnId: r.id,
        step,
        condition,
        restock,
        refund_minor: refundMinor,
        notes,
      }),
    onSuccess: onDone,
  });

  if (r.status === 'approved') {
    return (
      <div className="space-y-2 pt-2 border-t">
        <Button variant="outline" disabled={mut.isPending} onClick={() => mut.mutate('receive')}>
          Confirm physical receipt
        </Button>
        {mut.error && <p role="alert" className="text-xs text-red-700">{mut.error.message}</p>}
      </div>
    );
  }

  if (r.status === 'received') {
    return (
      <form
        className="space-y-2 pt-2 border-t text-sm"
        onSubmit={(e) => {
          e.preventDefault();
          if (window.confirm('Record return inspection and execute authorized restock / COD refund?')) {
            mut.mutate('inspect');
          }
        }}
      >
        <div className="grid sm:grid-cols-3 gap-2">
          <label className="grid gap-1">
            Condition
            <select
              className="border rounded p-2 bg-white"
              value={condition}
              onChange={(e) => {
                const next = e.target.value as typeof condition;
                setCondition(next);
                if (next !== 'unopened_resellable') setRestock(0);
              }}
            >
              <option value="unopened_resellable">Unopened &amp; resellable</option>
              <option value="opened_damaged">Opened / damaged</option>
              <option value="expired">Expired</option>
              <option value="missing">Missing</option>
            </select>
          </label>
          <label className="grid gap-1">
            Restock units (max {r.quantity})
            <input
              className="border rounded p-2 bg-white"
              type="number"
              min={0}
              max={condition === 'unopened_resellable' ? r.quantity : 0}
              disabled={condition !== 'unopened_resellable'}
              value={restock}
              onChange={(e) => setRestock(Number(e.target.value))}
            />
          </label>
          <label className="grid gap-1">
            Refund amount (paise)
            <input
              className="border rounded p-2 bg-white"
              type="number"
              min={0}
              step={1}
              value={refundMinor}
              onChange={(e) => setRefundMinor(Number(e.target.value))}
            />
          </label>
        </div>
        <label className="grid gap-1">
          Inspection notes
          <input
            className="border rounded p-2 bg-white"
            required
            maxLength={1000}
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            placeholder="Sealed pack verified / damaged seal / cash refund ref"
          />
        </label>
        <Button disabled={mut.isPending}>Complete inspection</Button>
        {mut.error && <p role="alert" className="text-xs text-red-700">{mut.error.message}</p>}
      </form>
    );
  }

  return null;
}

export function AdminAftercare({ kind }: { kind: 'return' | 'review' }) {
  const [page, setPage] = useState(0);
  const auth = useAuth();
  const cache = useQueryClient();

  const q = useAdminQuery(['aftercare', kind, page], async () => {
    if (!supabase) throw new Error('Unavailable');
    const selectCols =
      kind === 'return'
        ? 'id,order_id,order_item_id,quantity,reason,status,updated_at,return_inspections(condition,restock_quantity,waste_quantity,refund_amount_minor,notes)'
        : 'id,rating,body,is_published,updated_at';
    const { data, error } = await supabase
      .from(kind === 'return' ? 'return_requests' : 'reviews')
      .select(selectCols)
      .order('created_at', { ascending: false })
      .order('id')
      .range(page * 20, page * 20 + 19);
    if (error) throw new Error('Unable to load records');
    return (data ?? []) as unknown as (ReturnRow | ReviewRow)[];
  });

  const invalidate = () => cache.invalidateQueries({ queryKey: ['admin', auth.access?.userId, 'aftercare'] });

  const mutation = useMutation({
    mutationFn: ({ id, action, version }: { id: string; action: string; version: string }) =>
      aftercare('admin-aftercare', { kind, id, action, version }),
    onSuccess: invalidate,
  });

  return (
    <section className="space-y-4">
      <h1 className="text-2xl font-bold">{kind === 'return' ? 'Return requests & inspections' : 'Review moderation'}</h1>
      <p className="text-sm">
        {kind === 'return'
          ? 'Approve for physical receipt, confirm receipt, then complete quality inspection before any stock restoration or COD refund.'
          : 'Publish or hide verified-purchase reviews.'}
      </p>
      {q.isPending && <p role="status">Loading…</p>}
      {q.error && <p role="alert">{q.error.message}</p>}
      {q.data?.length === 0 && <p>No records.</p>}
      {q.data?.map((item) => {
        if (kind === 'return') {
          const r = item as ReturnRow;
          return (
            <article className="bg-white rounded-xl border p-4 space-y-2" key={r.id}>
              <p className="text-xs break-all">{r.id}</p>
              <p>
                {r.reason} · Quantity {r.quantity}
              </p>
              <strong className="capitalize">{r.status}</strong>
              {r.status === 'requested' && (
                <div className="flex gap-2">
                  {(['approved', 'rejected'] as const).map((a) => (
                    <Button
                      variant="outline"
                      disabled={mutation.isPending}
                      key={a}
                      onClick={() => {
                        if (window.confirm(`Confirm ${a}?`)) {
                          mutation.mutate({ id: r.id, action: a, version: r.updated_at });
                        }
                      }}
                    >
                      {a}
                    </Button>
                  ))}
                </div>
              )}
              <ReturnInspectControls r={r} onDone={() => void invalidate()} />
              {r.return_inspections && (
                <p className="text-xs text-slate-600 pt-2 border-t">
                  Inspected: {r.return_inspections.condition} · Restocked {r.return_inspections.restock_quantity} · Waste{' '}
                  {r.return_inspections.waste_quantity} · Refund {money(r.return_inspections.refund_amount_minor)} ·{' '}
                  {r.return_inspections.notes}
                </p>
              )}
            </article>
          );
        }
        const rev = item as ReviewRow;
        return (
          <article className="bg-white rounded-xl border p-4 space-y-2" key={rev.id}>
            <p className="text-xs break-all">{rev.id}</p>
            <p>
              {rev.rating}/5 · {rev.is_published ? 'Published' : 'Hidden'}
            </p>
            <p>{rev.body ?? ''}</p>
            <div className="flex gap-2">
              {(['publish', 'hide'] as const).map((a) => (
                <Button
                  variant="outline"
                  disabled={mutation.isPending}
                  key={a}
                  onClick={() => {
                    if (window.confirm(`Confirm ${a}?`)) {
                      mutation.mutate({ id: rev.id, action: a, version: rev.updated_at });
                    }
                  }}
                >
                  {a}
                </Button>
              ))}
            </div>
          </article>
        );
      })}
      {mutation.error && <p role="alert">{mutation.error.message}</p>}
      <div className="flex gap-2">
        <Button variant="outline" disabled={!page} onClick={() => setPage((x) => x - 1)}>
          Previous
        </Button>
        <Button variant="outline" disabled={q.data?.length !== 20} onClick={() => setPage((x) => x + 1)}>
          Next
        </Button>
      </div>
    </section>
  );
}
