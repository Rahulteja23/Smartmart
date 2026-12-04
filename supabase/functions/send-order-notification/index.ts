import { admin, customer, HttpError, json, rpc, serve, uuid } from '../_shared/http.ts';
import { selectNotificationProvider, type NotificationChannel } from '../_shared/notification-provider.ts';

const env = (key: string) => Deno.env.get(key) ?? '';

serve(async (req) => {
  const actor = await customer(req);
  const isStaff = await rpc<boolean>(actor.client, 'has_permission', { permission_key: 'orders.read_all' });
  const isAdmin = await rpc<boolean>(actor.client, 'has_permission', { permission_key: 'audit.read' });
  if (!isStaff && !isAdmin) throw new HttpError(403, 'Staff permission required');

  const b = await json(req);
  const channel = b.channel as NotificationChannel;
  if (channel !== 'email' && channel !== 'sms' && channel !== 'whatsapp') {
    throw new HttpError(400, 'Channel must be email, sms, or whatsapp');
  }
  if (typeof b.recipient !== 'string' || !b.recipient.trim() || b.recipient.length > 200) {
    throw new HttpError(400, 'Valid recipient required');
  }
  if (typeof b.template !== 'string' || !b.template.trim() || b.template.length > 80) {
    throw new HttpError(400, 'Template name required');
  }
  if (typeof b.subject !== 'string' || b.subject.length > 200 || typeof b.body !== 'string' || !b.body.trim() || b.body.length > 2000) {
    throw new HttpError(400, 'Valid subject and body required');
  }
  const orderId = b.orderId ? uuid(b.orderId) : null;
  const userId = b.userId ? uuid(b.userId) : null;

  const provider = selectNotificationProvider(channel, env);
  const result = await provider.send({
    channel,
    recipient: b.recipient.trim(),
    template: b.template.trim(),
    subject: b.subject.trim(),
    body: b.body.trim(),
  });

  const db = admin();
  const { error } = await db.from('notification_deliveries').insert({
    user_id: userId,
    order_id: orderId,
    channel,
    recipient: b.recipient.trim(),
    template: b.template.trim(),
    payload: { subject: b.subject.trim() },
    provider: result.provider,
    status: result.status,
    provider_message_id: result.providerMessageId,
    error_message: result.errorMessage,
  });
  if (error) throw new HttpError(503, 'Unable to record notification delivery');

  return {
    provider: result.provider,
    status: result.status,
    providerMessageId: result.providerMessageId,
    errorMessage: result.errorMessage,
  };
});
