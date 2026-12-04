import { AdminAftercare } from './aftercare';
import { AdminDashboard } from './dashboard';
import { AdminRecords } from './records';
import {
  AdminBiPanel,
  AdminBulkImport,
  AdminEntityDetail,
  AdminImageManager,
  AdminOrderDetailPage,
  AdminSettingsExtended,
  AdminStockCounts,
} from './completion';
import { EmployeeInventory, EmployeeReceiving } from '@/pages/employee/inventory';
import { EmployeeDeliveries } from '@/pages/employee/delivery';
import { EmployeeSupport } from '@/pages/employee/support';

export function AdminPage({ page }: { page: string }) {
  if (page === 'returns' || page === 'reviews') {
    return <AdminAftercare kind={page === 'returns' ? 'return' : 'review'} />;
  }
  if (page === 'dashboard') return <AdminDashboard />;
  if (page === 'analytics') {
    return (
      <>
        <AdminDashboard />
        <AdminBiPanel />
      </>
    );
  }
  if (page === 'import-export') return <AdminBulkImport />;
  if (page === 'stock-counts') return <AdminStockCounts />;
  if (page === 'product-images') return <AdminImageManager />;
  if (page === 'settings/taxes') return <AdminSettingsExtended mode="taxes" />;
  if (page === 'settings/payments') return <AdminSettingsExtended mode="payments" />;
  if (page === 'settings/integrations') return <AdminSettingsExtended mode="integrations" />;
  if (page === 'order-detail') return <AdminOrderDetailPage />;
  if (page === 'product-detail') return <AdminEntityDetail kind="products" />;
  if (page === 'purchase-order-detail') return <AdminEntityDetail kind="purchase-orders" />;
  if (page === 'customer-detail') return <AdminEntityDetail kind="customers" />;
  if (page === 'employee-detail') return <AdminEntityDetail kind="employees" />;
  if (page === 'inventory/adjustments') return <EmployeeInventory mode="adjustments" />;
  if (page === 'receiving') return <EmployeeReceiving />;
  if (page === 'deliveries') return <EmployeeDeliveries />;
  if (page === 'support') return <EmployeeSupport />;
  return <AdminRecords page={page} />;
}
