import {customer,coupon,json,rpc,serve,uuid} from '../_shared/http.ts';
serve(async req=>{const {client}=await customer(req);const body=await json(req);return {quote:await rpc(client,'checkout_quote',{p_address:uuid(body.address),p_slot:uuid(body.slot),p_coupon:coupon(body.coupon)})};});
