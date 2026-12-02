import {supabase} from '@/lib/supabase';
import {z} from 'zod';
const minor=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
export const paymentMethod=z.enum(['cod','mock','razorpay']);
export type PaymentMethod=z.infer<typeof paymentMethod>;
const quoteSchema=z.object({fingerprint:z.string().regex(/^[a-f0-9]{32}$/),lines:z.array(z.object({variant_id:z.string().uuid(),name:z.string(),unit:z.string(),quantity:z.number().int().positive(),unit_price_minor:minor})),subtotal_minor:minor,discount_minor:minor,tax_minor:minor,delivery_fee_minor:minor,total_minor:minor,currency:z.literal('INR'),slot_start:z.string(),slot_end:z.string()});
export type Quote=z.infer<typeof quoteSchema>;
export const attemptSchema=z.object({address:z.string().uuid(),slot:z.string().uuid(),coupon:z.string().max(64),method:paymentMethod,fingerprint:z.string().regex(/^[a-f0-9]{32}$/),key:z.string().uuid()});
export type Attempt=z.infer<typeof attemptSchema>;
const infoSchema=z.object({status:z.string(),payment_status:z.string(),provider:paymentMethod,provider_order_id:z.string().nullable(),amount_minor:minor,gateway_state:z.string(),expires_at:z.string(),review_required:z.boolean()});
const gatewaySchema=z.discriminatedUnion('action',[z.object({action:z.literal('closed'),status:z.string()}),z.object({action:z.literal('uncertain')}),z.object({action:z.literal('linked'),provider:paymentMethod,provider_order_id:z.string(),amount_minor:minor,keyId:z.string().optional()})]);
async function invoke(name:string,body:object){if(!supabase)throw new Error('Store connection is not configured.');const {data,error}=await supabase.functions.invoke(name,{body});if(error){let message='Request not confirmed. Retry safely or check your order history.';try{const response=await error.context?.json();if(typeof response?.error==='string')message=response.error;}catch{/* no trusted response */}throw new Error(message);}return data;}
export async function slots(){if(!supabase)throw new Error('Store connection is not configured.');const {data,error}=await supabase.from('delivery_slots').select('id,start_at,end_at,capacity,reserved_count').eq('is_active',true).gt('start_at',new Date().toISOString()).order('start_at').limit(100);if(error)throw new Error('Delivery slots unavailable.');return (data??[]).filter(s=>s.capacity>s.reserved_count);}
export async function quote(input:Pick<Attempt,'address'|'slot'|'coupon'>){return z.object({quote:quoteSchema,methods:z.array(paymentMethod)}).parse(await invoke('checkout',{action:'quote',...input}));}
export async function place(input:Attempt){return z.object({orderId:z.string().uuid()}).parse(await invoke('checkout',{action:'create',...attemptSchema.parse(input)}));}
export async function paymentSession(orderId:string){return gatewaySchema.parse(await invoke('payment-create',{orderId}));}
export async function paymentStatus(orderId:string){return infoSchema.parse(await invoke('payment-status',{orderId}));}
export async function reconcile(orderId:string,outcome?:'success'|'failure'){return infoSchema.parse(await invoke('payment-reconcile',outcome?{action:'mock-outcome',orderId,outcome}:{action:'refresh',orderId}));}
