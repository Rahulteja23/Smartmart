import { lazy, Suspense } from 'react';
import { Link, Navigate, Route, Routes, useParams } from 'react-router-dom';
import { CustomerLayout } from '@/layouts/customer-layout';
import { StaffLayout } from '@/layouts/staff-layout';
import { Home } from '@/pages/customer/home';
import { Shop } from '@/pages/customer/shop';
import { Product } from '@/pages/customer/product';
import { Access } from '@/pages/auth/access';
import { AccountAction } from '@/pages/auth/account-actions';
import { RequirePortal, ProtectedUnavailable } from '@/pages/auth/protected-unavailable';
import { adminNav } from '@/features/admin/navigation';
import { employeeNav } from '@/features/employee/navigation';

const Cart = lazy(() => import('@/pages/customer/cart').then((m) => ({ default: m.Cart })));
const Wishlist = lazy(() => import('@/pages/customer/cart').then((m) => ({ default: m.Wishlist })));
const Checkout = lazy(() => import('@/pages/customer/checkout').then((m) => ({ default: m.Checkout })));
const OrderConfirmation = lazy(() => import('@/pages/customer/checkout').then((m) => ({ default: m.OrderConfirmation })));
const AccountLayout = lazy(() => import('@/pages/customer/account').then((m) => ({ default: m.AccountLayout })));
const AccountHome = lazy(() => import('@/pages/customer/account').then((m) => ({ default: m.AccountHome })));
const ProfilePage = lazy(() => import('@/pages/customer/account').then((m) => ({ default: m.ProfilePage })));
const AddressesPage = lazy(() => import('@/pages/customer/account').then((m) => ({ default: m.AddressesPage })));
const OrdersPage = lazy(() => import('@/pages/customer/account').then((m) => ({ default: m.OrdersPage })));
const OrderDetail = lazy(() => import('@/pages/customer/account').then((m) => ({ default: m.OrderDetail })));
const AccountRecords = lazy(() => import('@/pages/customer/account').then((m) => ({ default: m.AccountRecords })));
const ShoppingAssistant = lazy(() => import('@/pages/customer/advanced').then((m) => ({ default: m.ShoppingAssistant })));
const SavedLists = lazy(() => import('@/pages/customer/advanced').then((m) => ({ default: m.SavedLists })));
const ReferralPage = lazy(() => import('@/pages/customer/advanced').then((m) => ({ default: m.ReferralPage })));
const EmployeePage = lazy(() => import('@/pages/employee/portal').then((m) => ({ default: m.EmployeePage })));
const StaffNotifications = lazy(() => import('@/pages/employee/notifications').then((m) => ({ default: m.StaffNotifications })));
const AdminPage = lazy(() => import('@/pages/admin/portal').then((m) => ({ default: m.AdminPage })));
const AdvancedAnalytics = lazy(() => import('@/pages/admin/advanced').then((m) => ({ default: m.AdvancedAnalytics })));

function NotFound() {
  return (
    <div className="p-10">
      <h1 className="text-2xl font-bold">Page not found</h1>
      <Link to="/" className="underline">Return home</Link>
    </div>
  );
}

function ProductRoute() {
  const { slug } = useParams();
  return <Product key={slug} />;
}

function OrderRoute() {
  const { orderId } = useParams();
  return <OrderDetail key={orderId} />;
}

function RouteFallback() {
  return <div role="status" className="p-8 text-sm text-slate-600">Loading workspace…</div>;
}

export function App() {
  return (
    <Suspense fallback={<RouteFallback />}>
      <Routes>
        <Route element={<CustomerLayout />}>
          <Route index element={<Home />} />
          <Route path="shop" element={<Shop />} />
          <Route path="search" element={<Shop mode="search" />} />
          <Route path="categories/:slug" element={<Shop mode="category" />} />
          <Route path="deals" element={<Shop mode="deals" />} />
          <Route path="product/:slug" element={<ProductRoute />} />
          <Route path="login" element={<Access portal="customer" />} />
          <Route path="register" element={<AccountAction mode="register" />} />
          <Route path="forgot-password" element={<AccountAction mode="forgot" />} />
          <Route path="reset-password" element={<AccountAction mode="reset" />} />
          <Route element={<RequirePortal portal="customer"/>}>
            <Route path="assistant" element={<ShoppingAssistant />} />
            <Route path="cart" element={<Cart />} />
            <Route path="checkout" element={<Checkout />} />
            <Route path="track-order/:orderId" element={<OrderRoute />} />
            <Route path="order-confirmation/:orderId" element={<OrderConfirmation />} />
            <Route path="account" element={<AccountLayout />}>
              <Route index element={<AccountHome />} />
              <Route path="profile" element={<ProfilePage />} />
              <Route path="addresses" element={<AddressesPage />} />
              <Route path="orders" element={<OrdersPage />} />
              <Route path="orders/:orderId" element={<OrderRoute />} />
              <Route path="wishlist" element={<Wishlist />} />
              <Route path="lists" element={<SavedLists />} />
              <Route path="referrals" element={<ReferralPage />} />
              <Route path="reviews" element={<AccountRecords key="reviews" kind="reviews" />} />
              <Route path="loyalty" element={<AccountRecords key="loyalty" kind="loyalty" />} />
              <Route path="support" element={<AccountRecords key="support" kind="support" />} />
              <Route path="notifications" element={<AccountRecords key="notifications" kind="notifications" />} />
              <Route path="*" element={<NotFound />} />
            </Route>
          </Route>
          <Route path="*" element={<NotFound />} />
        </Route>

        <Route path="employee" element={<StaffLayout portal="employee" />}>
          <Route index element={<Navigate to="login" replace />} />
          <Route path="login" element={<Access portal="employee" />} />
          <Route element={<RequirePortal portal="employee"/>}>
            <Route path="notifications" element={<StaffNotifications />} />
            <Route path="orders/:orderId" element={<EmployeePage page="order-detail" />} />
            <Route path="inventory/:variantId" element={<EmployeePage page="inventory-detail" />} />
            {employeeNav.map((n) => (
              <Route key={n.path} path={n.path} element={<EmployeePage key={n.path} page={n.path} />} />
            ))}
            <Route path="*" element={<ProtectedUnavailable/>}/>
          </Route>
        </Route>

        <Route path="admin" element={<StaffLayout portal="superadmin" />}>
          <Route index element={<Navigate to="login" replace />} />
          <Route path="login" element={<Access portal="superadmin" />} />
          <Route element={<RequirePortal portal="superadmin"/>}>
            <Route path="forecast" element={<AdvancedAnalytics kind="forecast" />} />
            <Route path="expiry-analytics" element={<AdvancedAnalytics key="expiry" kind="expiry" />} />
            <Route path="notifications" element={<StaffNotifications />} />
            <Route path="orders/:orderId" element={<AdminPage page="order-detail" />} />
            <Route path="products/new" element={<AdminPage page="products" />} />
            <Route path="products/:id" element={<AdminPage page="product-detail" />} />
            <Route path="purchase-orders/:id" element={<AdminPage page="purchase-order-detail" />} />
            <Route path="customers/:id" element={<AdminPage page="customer-detail" />} />
            <Route path="employees/:id" element={<AdminPage page="employee-detail" />} />
            <Route path="purchase-items" element={<AdminPage page="purchase-items" />} />
            <Route path="inventory/expiry" element={<AdminPage page="inventory/batches" />} />
            {adminNav.map(([path]) => (
              <Route key={path} path={path} element={<AdminPage key={path} page={path} />} />
            ))}
            <Route path="*" element={<ProtectedUnavailable/>}/>
          </Route>
        </Route>
      </Routes>
    </Suspense>
  );
}
