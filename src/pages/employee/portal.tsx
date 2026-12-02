import { employeeNav } from '@/features/employee/navigation';
import { Gate } from './shared';
import { EmployeeDashboard, EmployeeShifts, EmployeePeople } from './overview';
import { EmployeeOrders, EmployeeOrderDetail } from './orders';
import { EmployeeInventory, EmployeeReceiving } from './inventory';
import { EmployeeDeliveries } from './delivery';
import { EmployeeSupport } from './support';
export function EmployeePage({ page }: {
    page: string;
}) { const nav = employeeNav.find(n => n.path === page); const required = nav?.permissions ?? (page === 'order-detail' ? ['orders.read', 'orders.read_all', 'delivery.assigned'] : ['inventory.read']); return <Gate required={required}>{page === 'dashboard' ? <EmployeeDashboard /> : page === 'tasks' ? <EmployeeDashboard tasks/> : page === 'orders' || page === 'picking' || page === 'packing' ? <EmployeeOrders mode={page}/> : page === 'order-detail' ? <EmployeeOrderDetail /> : page === 'inventory' || page === 'inventory-detail' ? <EmployeeInventory /> : page === 'inventory/adjustments' ? <EmployeeInventory mode="adjustments"/> : page === 'inventory/expiry' ? <EmployeeInventory mode="expiry"/> : page === 'receiving' || page === 'purchase-orders' ? <EmployeeReceiving /> : page === 'deliveries' ? <EmployeeDeliveries /> : page === 'support' ? <EmployeeSupport /> : page === 'shifts' ? <EmployeeShifts /> : page === 'profile' ? <EmployeePeople profile/> : <EmployeePeople />}</Gate>; }
