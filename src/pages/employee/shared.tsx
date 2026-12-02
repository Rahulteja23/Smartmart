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
export const field = 'border rounded-lg p-2 bg-white min-w-0 w-full';
export const panel = 'bg-white border rounded-xl p-4 space-y-3';
export function usePermissions() { return useAuth().access?.permissions ?? []; }
export function useStaffQuery<T>(key: readonly unknown[], fn: () => Promise<T>, enabled = true) { const auth = useAuth(); return useQuery({ queryKey: ['employee', auth.access?.userId, auth.access?.role, ...key], queryFn: fn, enabled: enabled && auth.state === 'ready' && (auth.access?.portal === 'employee' || auth.access?.portal === 'superadmin') }); }
export function useAction() {
    const cache = useQueryClient();
    const auth = useAuth();
    const [busy, setBusy] = useState(false);
    const [message, setMessage] = useState('');
    const [failed, setFailed] = useState(false);
    const lock = useRef(false);
    const pending = useRef<PendingAttempt | null>(null);
    const scope = `smartmart-staff-attempt:${auth.access?.userId}`;
    async function run(command: api.Command, payload: api.Payload) {
        if (lock.current)
            return;
        lock.current = true;
        setBusy(true);
        setMessage('');
        try {
            const digest = await fingerprint([auth.access?.userId, command, payload]);
            const previous = pending.current ?? loadAttempt(scope);
            if (previous && previous.fingerprint !== digest) {
                setMessage('An earlier request was not confirmed. Retry the exact action, or review the database records and clear the retry key.');
                setFailed(true);
                return;
            }
            const attempt = previous ?? { fingerprint: digest, key: crypto.randomUUID() };
            pending.current = attempt;
            saveAttempt(scope, attempt);
            await api.command(command, payload, attempt.key);
            pending.current = null;
            saveAttempt(scope, null);
            setFailed(false);
            setMessage('Operation recorded.');
            await cache.invalidateQueries({ queryKey: ['employee', auth.access?.userId] }); await cache.invalidateQueries({queryKey:['admin',auth.access?.userId]});
        }
        catch (e) {
            setFailed(true);
            setMessage(e instanceof Error ? e.message : 'Request not confirmed.');
        }
        finally {
            lock.current = false;
            setBusy(false);
        }
    }
    return { run, busy, feedback: <>{message && <p role={failed ? 'alert' : 'status'} className={failed ? 'text-red-700 text-sm' : 'text-primary text-sm'}>{message}</p>}{failed && <Button variant="outline" disabled={busy} onClick={() => { if (window.confirm('Only clear this retry key after checking whether the earlier operation committed. Continue?')) {
            pending.current = null;
            saveAttempt(scope, null);
            setFailed(false);
            setMessage('Retry key cleared. Inspect the latest records before submitting.');
            void cache.invalidateQueries({ queryKey: ['employee', auth.access?.userId] });
        } }}>Clear after reviewing records</Button>}</> };
}
export function Header({ title, description }: {
    title: string;
    description: string;
}) { return <header className="mb-5"><h1 className="text-2xl md:text-3xl font-bold text-primary">{title}</h1><p className="text-sm text-slate-600 mt-1">{description}</p></header>; }
export function Gate({ required, children }: {
    required: readonly string[];
    children: ReactNode;
}) { const p = usePermissions(); return permitted(p, required) ? <>{children}</> : <section className={panel}><h1 className="font-bold text-xl">Permission required</h1><p>Your current database role does not authorize this page.</p></section>; }
export function Data<T>({ query, children, empty }: {
    query: {
        data?: T;
        isPending: boolean;
        error: Error | null;
        refetch: () => unknown;
    };
    children: (data: T) => ReactNode;
    empty?: boolean;
}) { return <Feedback loading={query.isPending} error={query.error} retry={() => void query.refetch()} empty={empty} emptyText="No authorized records found.">{query.data !== undefined && children(query.data)}</Feedback>; }
export function Form({ children, onSubmit, busy, label }: {
    children: ReactNode;
    onSubmit: (data: FormData) => void;
    busy: boolean;
    label: string;
}) { return <form className="grid gap-3" onSubmit={(e: FormEvent<HTMLFormElement>) => { e.preventDefault(); onSubmit(new FormData(e.currentTarget)); }}>{children}<Button type="submit" disabled={busy}>{label}</Button></form>; }
export function Field({ name, label, type = 'text', required = true, defaultValue, min, max }: {
    name: string;
    label: string;
    type?: string;
    required?: boolean;
    defaultValue?: string | number;
    min?: number;
    max?: number;
}) { return <label className="text-sm grid gap-1">{label}<input name={name} className={field} type={type} required={required} defaultValue={defaultValue} min={min} max={max} step={type === 'number' ? 1 : undefined}/></label>; }
export const str = (f: FormData, k: string) => String(f.get(k) ?? '').trim();
