export const employeeNav = [
 {path:'dashboard',label:'Overview',permissions:[]}, {path:'tasks',label:'Work queue',permissions:[]},
 {path:'orders',label:'Orders',permissions:['orders.read','orders.read_all','delivery.assigned']},
 {path:'picking',label:'Picking',permissions:['orders.pick']},{path:'packing',label:'Packing',permissions:['orders.pack']},
 {path:'deliveries',label:'Deliveries',permissions:['delivery.read_all','delivery.assigned','delivery.update_limited']},
 {path:'inventory',label:'Inventory',permissions:['inventory.read']},{path:'inventory/adjustments',label:'Adjustments',permissions:['inventory.adjust']},
 {path:'inventory/expiry',label:'Expiry & batches',permissions:['inventory.read']},
 {path:'receiving',label:'Receiving',permissions:['inventory.receive']},{path:'purchase-orders',label:'Purchase orders',permissions:['suppliers.read']},
 {path:'customers',label:'Customers',permissions:['customers.read']},{path:'support',label:'Support',permissions:['support.read_all','support.assigned']},
 {path:'shifts',label:'Shifts',permissions:[]},{path:'profile',label:'My profile',permissions:[]}
] as const;
export function permitted(permissions:readonly string[],required:readonly string[]){return required.length===0||required.some(p=>permissions.includes(p));}
