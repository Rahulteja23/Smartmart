import { admin, customer, HttpError, json, rpc, serve, uuid } from '../_shared/http.ts';

serve(async (req) => {
  const actor = await customer(req);
  const b = await json(req);
  if (!Number.isInteger(b.points) || b.points < 1 || b.points > 100000) {
    throw new HttpError(400, 'Enter a valid point quantity');
  }
  return rpc(admin(), 'customer_redeem_loyalty', {
    p_actor: actor.id,
    p_key: uuid(b.key),
    p_points: b.points,
  });
});
