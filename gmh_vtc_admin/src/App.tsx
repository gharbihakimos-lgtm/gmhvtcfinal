import { Suspense, lazy } from 'react';
import { BrowserRouter, Routes, Route, Navigate } from 'react-router-dom';
import { AuthProvider } from './context/AuthContext';
import { ToastProvider } from './context/ToastContext';
import { ProtectedRoute } from './components/ProtectedRoute';
import { Layout } from './components/Layout';
import { Login } from './pages/Login';

const Dashboard = lazy(() => import('./pages/Dashboard').then((m) => ({ default: m.Dashboard })));
const Drivers = lazy(() => import('./pages/Drivers').then((m) => ({ default: m.Drivers })));
const Clients = lazy(() => import('./pages/Clients').then((m) => ({ default: m.Clients })));
const Rides = lazy(() => import('./pages/Rides').then((m) => ({ default: m.Rides })));
const Settings = lazy(() => import('./pages/Settings').then((m) => ({ default: m.Settings })));
const Notifications = lazy(() => import('./pages/Notifications').then((m) => ({ default: m.Notifications })));
const Support = lazy(() => import('./pages/Support').then((m) => ({ default: m.Support })));
const LiveMap = lazy(() => import('./pages/LiveMap').then((m) => ({ default: m.LiveMap })));
const DemandTrends = lazy(() => import('./pages/DemandTrends').then((m) => ({ default: m.DemandTrends })));
const DriverEarnings = lazy(() => import('./pages/DriverEarnings').then((m) => ({ default: m.DriverEarnings })));
const PromoCodes = lazy(() => import('./pages/PromoCodes').then((m) => ({ default: m.PromoCodes })));
const AuditLogs = lazy(() => import('./pages/AuditLogs').then((m) => ({ default: m.AuditLogs })));
const StripeConnectCallback = lazy(() => import('./pages/StripeConnectCallback').then((m) => ({ default: m.StripeConnectCallback })));

const RouteFallback = () => (
  <div style={{ display: 'flex', justifyContent: 'center', alignItems: 'center', minHeight: '40vh', color: 'var(--text-secondary)' }}>
    Chargement de la page...
  </div>
);

function App() {
  return (
    <BrowserRouter>
      <AuthProvider>
        <ToastProvider>
          <Suspense fallback={<RouteFallback />}>
            <Routes>
              <Route path="/login" element={<Login />} />
              <Route path="/return" element={<StripeConnectCallback mode="return" />} />
              <Route path="/reauth" element={<StripeConnectCallback mode="reauth" />} />
              <Route path="/" element={<ProtectedRoute><Layout /></ProtectedRoute>}>
                <Route index element={<Dashboard />} />
                <Route path="map" element={<LiveMap />} />
                <Route path="trends" element={<DemandTrends />} />
                <Route path="drivers" element={<Drivers />} />
                <Route path="clients" element={<Clients />} />
                <Route path="rides" element={<Rides />} />
                <Route path="earnings" element={<DriverEarnings />} />
                <Route path="promos" element={<PromoCodes />} />
                <Route path="notifications" element={<Notifications />} />
                <Route path="support" element={<Support />} />
                <Route path="audit" element={<AuditLogs />} />
                <Route path="settings" element={<Settings />} />
              </Route>
              <Route path="*" element={<Navigate to="/" replace />} />
            </Routes>
          </Suspense>
        </ToastProvider>
      </AuthProvider>
    </BrowserRouter>
  );
}

export default App;
