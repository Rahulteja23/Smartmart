export type Portal = 'customer' | 'employee' | 'superadmin';
export const roleNames = ['customer','employee','store_manager','inventory_staff','order_staff','delivery_staff','cashier_support','superadmin'] as const;
export type RoleName = typeof roleNames[number];
export type AccessSummary = { userId: string; role: RoleName; portal: Portal; permissions: string[] };
export function portalForRole(role: RoleName): Portal {
  return role === 'customer' || role === 'superadmin' ? role : 'employee';
}
export function portalHome(portal: Portal): string {
  return portal === 'customer' ? '/account' : portal === 'employee' ? '/employee/dashboard' : '/admin/dashboard';
}
export function portalLogin(portal: Portal): string {
  return portal === 'customer' ? '/login' : portal === 'employee' ? '/employee/login' : '/admin/login';
}
export function canEnter(access: AccessSummary | null, portal: Portal): boolean {
  return access !== null && access.portal === portal && portalForRole(access.role) === portal;
}
