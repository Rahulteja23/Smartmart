export type Evidence={provider:'mock'|'razorpay';orderRef:string;paymentRef:string;eventId:string;kind:'captured'|'failed'|'authorized';amount:number;currency:'INR'};
export type GatewayOrder={id:string;amount:number;currency:'INR'};
export interface PaymentProvider {
 create(orderId:string,amount:number):Promise<GatewayOrder>;
 reconcile(orderRef:string,amount:number):Promise<Evidence[]>;
}
export function minor(value:unknown):number {if(typeof value!=='number'||!Number.isSafeInteger(value)||value<0||value>100000000)throw new Error('Invalid payment amount');return value;}
export async function validHmac(body:Uint8Array,signature:string,secret:string){if(!/^[a-f0-9]{64}$/i.test(signature)||!secret)return false;const key=await crypto.subtle.importKey('raw',new TextEncoder().encode(secret),{name:'HMAC',hash:'SHA-256'},false,['verify']);const bytes=Uint8Array.from(signature.match(/../g)!,x=>parseInt(x,16));return crypto.subtle.verify('HMAC',key,bytes,new Uint8Array(body));}
export function captureEvidence(entity:Record<string,unknown>,eventId:string,expectedOrder?:string):Evidence|null {
 if(entity.currency!=='INR'||typeof entity.order_id!=='string'||!/^order_[A-Za-z0-9]+$/.test(entity.order_id)||typeof entity.id!=='string'||!/^pay_[A-Za-z0-9]+$/.test(entity.id)|| (expectedOrder&&entity.order_id!==expectedOrder))throw new Error('Payment reference mismatch');
 const kind=entity.status==='captured'&&entity.captured===true?'captured':entity.status==='failed'?'failed':entity.status==='authorized'?'authorized':null;
 if(!kind)return null;
 return {provider:'razorpay',orderRef:entity.order_id,paymentRef:entity.id,eventId,kind,amount:minor(entity.amount),currency:'INR'};
}
export class MockProvider implements PaymentProvider {
 async create(orderId:string,amount:number):Promise<GatewayOrder>{return {id:`mock_order_${orderId}`,amount:minor(amount),currency:'INR'};}
 async reconcile():Promise<Evidence[]>{return [];}
 outcome(ref:string,amount:number,success:boolean):Evidence{if(!/^mock_order_[a-f0-9-]{36}$/i.test(ref))throw new Error('Invalid simulated order');return {provider:'mock',orderRef:ref,paymentRef:`mock_payment_${ref}`,eventId:`mock_${success?'capture':'decline'}_${ref}`,kind:success?'captured':'failed',amount:minor(amount),currency:'INR'};}
}
export class RazorpayTestProvider implements PaymentProvider {
 readonly keyId:string; private readonly secret:string; private readonly transport:typeof fetch;
 constructor(keyId:string,secret:string,transport:typeof fetch=fetch){if(!keyId.startsWith('rzp_test_')||!secret)throw new Error('Only Razorpay test credentials are permitted');this.keyId=keyId;this.secret=secret;this.transport=transport;}
 private async api(path:string,body?:unknown){const response=await this.transport(`https://api.razorpay.com/v1/${path}`,{method:body?'POST':'GET',headers:{Authorization:`Basic ${btoa(`${this.keyId}:${this.secret}`)}`,'Content-Type':'application/json'},body:body?JSON.stringify(body):undefined,signal:AbortSignal.timeout(12000)});if(!response.ok)throw new Error('Gateway request unsuccessful');return await response.json();}
 async create(orderId:string,amount:number):Promise<GatewayOrder>{minor(amount);const r=await this.api('orders',{amount,currency:'INR',receipt:orderId,partial_payment:false});if(typeof r.id!=='string'||!/^order_[A-Za-z0-9]+$/.test(r.id)||r.amount!==amount||r.currency!=='INR'||r.receipt!==orderId)throw new Error('Unexpected gateway response');return {id:r.id,amount,currency:'INR'};}
 async verifyPayment(e:Evidence):Promise<Evidence>{if(e.provider!=='razorpay'||!/^pay_[A-Za-z0-9]+$/.test(e.paymentRef))throw new Error('Invalid payment reference');const current=captureEvidence(await this.api(`payments/${e.paymentRef}`),e.eventId,e.orderRef);if(!current||current.paymentRef!==e.paymentRef||current.amount!==e.amount||(e.kind==='captured'&&current.kind!=='captured'))throw new Error('Gateway evidence mismatch');return current;}
 async reconcile(orderRef:string,amount:number):Promise<Evidence[]>{if(!/^order_[A-Za-z0-9]+$/.test(orderRef))throw new Error('Invalid gateway order');const out:Evidence[]=[];for(let skip=0;skip<1000;skip+=100){const data=await this.api(`orders/${orderRef}/payments?count=100&skip=${skip}`);if(!Array.isArray(data.items))throw new Error('Unexpected gateway response');for(const p of data.items){const e=captureEvidence(p,`reconcile:${p.id}:${p.status}`,orderRef);if(e&&e.amount!==amount)throw new Error('Payment amount mismatch');if(e)out.push(e);}if(data.items.length<100)return out;}throw new Error('Gateway history requires manual review');}
}
