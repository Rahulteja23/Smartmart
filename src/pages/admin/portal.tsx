import {AdminAftercare} from './aftercare';
import {AdminDashboard} from './dashboard';
import {AdminRecords} from './records';
import {EmployeeOrderDetail} from '@/pages/employee/orders';
import {EmployeeInventory,EmployeeReceiving} from '@/pages/employee/inventory';
import {EmployeeDeliveries} from '@/pages/employee/delivery';
import {EmployeeSupport} from '@/pages/employee/support';
export function AdminPage({page}:{page:string}){if(page==='returns'||page==='reviews')return <AdminAftercare kind={page==='returns'?'return':'review'}/>;if(page==='dashboard'||page==='analytics')return <AdminDashboard/>;if(page==='order-detail')return <EmployeeOrderDetail/>;if(page==='inventory/adjustments')return <EmployeeInventory mode="adjustments"/>;if(page==='receiving')return <EmployeeReceiving/>;if(page==='deliveries')return <EmployeeDeliveries/>;if(page==='support')return <EmployeeSupport/>;return <AdminRecords page={page}/>;}
