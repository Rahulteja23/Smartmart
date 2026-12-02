import {admin,customer,json,rpc,serve,uuid} from '../_shared/http.ts';
serve(async req=>{const {id}=await customer(req);const b=await json(req);return rpc(admin(),'checkout_reconcile_info',{p_user:id,p_order:uuid(b.orderId)});});
