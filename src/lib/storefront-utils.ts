export function minorFromRupees(input:string):number|undefined {
 const text=input.trim();if(!/^\d{1,9}(\.\d{1,2})?$/.test(text))return undefined;
 const [whole,fraction='']=text.split('.');return Number(whole)*100+Number(fraction.padEnd(2,'0'));
}
export function safeMinor(value:unknown):number {const n=typeof value==='string'&&/^\d+$/.test(value)?Number(value):value;if(typeof n!=='number'||!Number.isSafeInteger(n)||n<0)throw new Error('Invalid currency amount received.');return n;}
export function money(value:number):string {return new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR',minimumFractionDigits:2}).format(safeMinor(value)/100);}
export function lineTotal(price:number,quantity:number):number {return safeMinor(safeMinor(price)*quantity);}
export function subtotal(lines:{product:{selling_price_minor:number}|null;quantity:number}[]):number {return lines.reduce((total,l)=>safeMinor(total+(l.product?lineTotal(l.product.selling_price_minor,l.quantity):0)),0);}
export function humanStatus(s:string){return s.replaceAll('_',' ');}
export function safePage(value:string|null){const n=Number(value);return Number.isSafeInteger(n)&&n>0&&n<=4000?n:1;}
