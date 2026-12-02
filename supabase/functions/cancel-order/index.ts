import {admin,customer,json,rpc,serve,uuid} from '../_shared/http.ts';
serve(async req=>{const actor=await customer(req);const b=await json(req);return {status:await rpc(admin(),'customer_cancel_order',{p_actor:actor.id,p_order:uuid(b.orderId)})};});
