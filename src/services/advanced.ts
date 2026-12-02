import {client} from '@/services/storefront';
import {adminInvoke} from '@/services/admin';
export type Item={variant_id:string;quantity:number};
export type Candidate={variant_id:string;name:string;variant_name:string;slug:string;selling_price_minor:number;available_quantity:number;unit:string;brand_name?:string|null};
export type Suggestion={mode:string;subtotal_minor:number;budget_minor:number|null;groups:{need:{query:string;quantity:number};chosen:Candidate|null;alternatives:Candidate[];reason:string|null}[]};
export type List={id:string;name:string;items:Item[];created_at:string};
export type Referral={code:string;enrolled:boolean;rewarded:number};
export type Forecast={window_days:number;through:string;lead_days:number;safety_days:number;rows:{variant_id:string;name:string;variant_name:string;units_28d:number;sale_days:number;available:number;sufficient:boolean;forecast_units:number|null;reorder_units:number|null}[]};
export type Expiry={batch_id:string;name:string;variant_name:string;batch_number:string;expiry_date:string;quantity_remaining:number;days_left:number};
async function rpc<T>(name:string,args:Record<string,unknown>={}):Promise<T>{const {data,error}=await client().rpc(name,args);if(error)throw new Error(error.code==='22023'?error.message:'Request not confirmed. Check access or retry safely.');return data as T;}
export const suggest=(text:string,budget_minor:number|null,use_ai:boolean)=>adminInvoke<Suggestion>('shopping-assistant',{text,budget_minor,use_ai});
export const apply=(key:string,items:Item[],budget:number|null)=>rpc<{added:number;subtotal_minor:number}>('advanced_apply_cart',{p_key:key,p_items:items,p_budget:budget});
export const save=(name:string,items:Item[])=>rpc<string>('advanced_save_list',{p_name:name,p_items:items});
export const reorder=(id:string)=>rpc<Item[]>('advanced_reorder',{p_order:id});
export const referral=(code:string|null=null)=>rpc<Referral>('advanced_referral',{p_code:code});
export async function lists(uid:string){const {data,error}=await client().from('shopping_lists').select('id,name,items,created_at').eq('customer_id',uid).order('created_at',{ascending:false}).limit(100);if(error)throw new Error('Lists unavailable');return (data??[]) as List[];}
export async function removeList(id:string,uid:string){const {error}=await client().from('shopping_lists').delete().eq('id',id).eq('customer_id',uid).select('id').single();if(error)throw new Error('List not removed');}
export const forecast=(lead:number,safety:number,page:number)=>adminInvoke<Forecast>('generate-demand-forecast',{kind:'forecast',lead,safety,page});
export const expiry=(page:number)=>adminInvoke<Expiry[]>('generate-demand-forecast',{kind:'expiry',page});
