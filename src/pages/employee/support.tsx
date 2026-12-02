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
export function EmployeeSupport() { const p = usePermissions(); const q = useStaffQuery(['tickets'], api.tickets); const staff = useStaffQuery(['staff'], api.staff, p.includes('support.read_all')); const a = useAction(); return <><Header title="Customer support" description="Respond to assigned tickets; managers can assign and close resolved requests. Messages are customer-visible."/><Data query={q} empty={!q.data?.length}>{rows => <div className="grid gap-3">{rows.map(t => <section className={panel} key={t.id}><strong>{t.subject} · {humanStatus(t.status)}</strong><p className="text-sm whitespace-pre-wrap">{t.description}</p><StaffTicketHistory ticketId={t.id}/>{p.includes('support.read_all') && !['closed', 'resolved'].includes(t.status) && <Form busy={a.busy} label="Assign support ticket" onSubmit={f => void a.run('support_assign', { id: t.id, employee_id: str(f, 'employee') })}><label className="grid gap-1 text-sm">Support employee<select name="employee" className={field} required defaultValue={t.assigned_employee_id ?? ''}><option value="">Choose staff</option>{staff.data?.map(s => <option key={s.user_id} value={s.user_id}>{s.employee_code} · {s.job_title}</option>)}</select></label></Form>}{t.status !== 'closed' && (t.status !== 'resolved' || p.includes('support.read_all')) && <Form busy={a.busy} label="Post customer-visible update" onSubmit={f => void a.run('support_update', { id: t.id, status: str(f, 'status'), note: str(f, 'note') })}><label className="grid gap-1 text-sm">New status<select className={field} name="status">{(t.status === 'open' ? ['open', 'in_progress'] : t.status === 'in_progress' ? ['in_progress', 'resolved'] : ['closed']).map(s => <option key={s}>{s}</option>)}</select></label><Field name="note" label="Message to customer"/></Form>}</section>)}</div>}</Data>{a.feedback}</>; }
function StaffTicketHistory({ ticketId }: {
    ticketId: string;
}) { const q = useStaffQuery(['ticket-history', ticketId], async () => { const { data, error } = await api.staffClient().from('support_updates').select('id,message,created_at').eq('ticket_id', ticketId).order('created_at').limit(100); return api.checked<{
    id: string;
    message: string;
    created_at: string;
}[]>(data ?? [], error); }); return <Data query={q}>{rows => <div className="text-sm">{rows.map(m => <p className="border-t py-2" key={m.id}>{m.message}<small className="block">{new Date(m.created_at).toLocaleString('en-IN')}</small></p>)}</div>}</Data>; }
