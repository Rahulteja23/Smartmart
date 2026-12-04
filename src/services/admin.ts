import {supabase} from '@/lib/supabase';
export type Row=Record<string,unknown>;
export type Analytics={days:number;orders:number;delivered:number;low_stock:number;review:number;cod_collected_minor:number;test_captures_minor:number;test_refunds_minor:number;daily:{day:string;orders:number;delivered:number}[]};
export async function adminInvoke<T>(name:string,body:object):Promise<T>{if(!supabase)throw new Error('Supabase not configured');const {data,error}=await supabase.functions.invoke(name,{body});if(error){let message='Operation not confirmed. Review records before retrying.';try{const r=await error.context?.json();if(typeof r?.error==='string')message=r.error;}catch{/* no JSON error payload */}throw new Error(message);}return data as T;}
export const records=(kind:string,page=0)=>adminInvoke<Row[]>('admin-operation',{action:'records',kind,page});
export const analytics=(days:number)=>adminInvoke<Analytics>('admin-operation',{action:'analytics',days});
export const command=(name:string,payload:Row,key:string)=>adminInvoke<Row>('admin-operation',{action:'command',command:name,payload,key});
export const refund=(paymentId:string,amount:number,reason:string,key:string)=>adminInvoke<Row>('process-refund',{paymentId,amount,reason,key});
export const reconcile=(orderId:string)=>adminInvoke<Row>('admin-reconcile',{orderId});
