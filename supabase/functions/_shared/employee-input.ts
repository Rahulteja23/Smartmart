export const employeeCommands=['start_pick','pick_item','pack','opening_batch','adjust_stock','receive','receiving_note','assign_delivery','dispatch','deliver','delivery_failed','support_assign','support_update','shift_start','shift_end'] as const;
export type EmployeeCommand=typeof employeeCommands[number];
const uuidPattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const isId=(v:unknown):v is string=>typeof v==='string'&&uuidPattern.test(v);
const text=(v:unknown,max:number)=>typeof v==='string'&&v.trim().length>0&&v.length<=max;
const int=(v:unknown,min:number,max:number)=>typeof v==='number'&&Number.isSafeInteger(v)&&v>=min&&v<=max;
const date=(v:unknown)=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&!Number.isNaN(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
const optDate=(v:unknown)=>v===undefined||v===null||v===''||date(v);
export function validEmployeeInput(command:unknown,payload:unknown,allowed:readonly string[]=employeeCommands):boolean{
 if(typeof command!=='string'||!allowed.includes(command)||!employeeCommands.includes(command as EmployeeCommand)||!payload||typeof payload!=='object'||Array.isArray(payload))return false;
 const p=payload as Record<string,unknown>;if(command!=='shift_start'&&!isId(p.id))return false;
 const keys=(...extra:string[])=>Object.keys(p).every(k=>['id',...extra].includes(k));
 switch(command){
 case 'shift_start':return Object.keys(p).length===0;
 case 'start_pick':case 'dispatch':return keys();
 case 'pick_item':return keys('item_id','quantity','code')&&isId(p.item_id)&&int(p.quantity,0,999)&&(p.code===undefined||p.code===''||text(p.code,200));
 case 'pack':{if(!keys('confirmed','allocations')||p.confirmed!==true||!p.allocations||typeof p.allocations!=='object'||Array.isArray(p.allocations))return false;const rows=Object.entries(p.allocations);return rows.length>0&&rows.length<=140&&rows.every(([k,v])=>{const [a,b,...rest]=k.split(':');return !rest.length&&isId(a)&&isId(b)&&int(v,1,999);});}
 case 'opening_batch':return keys('quantity','batch_number','expiry_date','purchase_date','note')&&int(p.quantity,1,100000)&&text(p.batch_number,100)&&date(p.purchase_date)&&optDate(p.expiry_date)&&text(p.note,500);
 case 'adjust_stock':return keys('quantity','batch_number','batch_id','expiry_date','note')&&int(p.quantity,-100000,100000)&&p.quantity!==0&&text(p.note,500)&&(Number(p.quantity)>0?text(p.batch_number,100)&&optDate(p.expiry_date):isId(p.batch_id));
 case 'receive':return keys('quantity','batch_number','expiry_date','note')&&int(p.quantity,1,100000)&&text(p.batch_number,100)&&optDate(p.expiry_date)&&text(p.note,500);
 case 'receiving_note':case 'shift_end':return keys('note')&&text(p.note,1000);
 case 'assign_delivery':case 'support_assign':return keys('employee_id')&&isId(p.employee_id);
 case 'delivery_failed':return keys('note')&&text(p.note,500);
 case 'deliver':return keys('note','cash_minor')&&text(p.note,500)&&(p.cash_minor===undefined||int(p.cash_minor,0,100000000));
 case 'support_update':return keys('status','note')&&['open','in_progress','resolved','closed'].includes(String(p.status))&&text(p.note,2000);
 default:return false;
 }
}
