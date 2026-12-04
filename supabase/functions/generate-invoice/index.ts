import { admin, customer, json, rpc, serve, uuid } from '../_shared/http.ts';

serve(async (req) => {
  const actor = await customer(req);
  const b = await json(req);
  return rpc(admin(), 'generate_gst_invoice', {
    p_actor: actor.id,
    p_order: uuid(b.orderId),
  });
});
