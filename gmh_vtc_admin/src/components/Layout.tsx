import React, { useState } from 'react';
import { Outlet, Link, useLocation } from 'react-router-dom';
import { useAuth } from '../context/authContextObject';
import {
  LayoutDashboard,
  Users,
  Car,
  Settings,
  LogOut,
  Map,
  BellRing,
  Inbox,
  DollarSign,
  RefreshCw,
  Tag,
  History,
  Navigation,
  Menu,
  X,
  BarChart3,
} from 'lucide-react';
import { useNotificationBadges } from '../hooks/useNotificationBadges';
import { clearInterfaceCache } from '../clearInterfaceCache';

const RedDot: React.FC<{ count: number }> = ({ count }) => {
  if (count === 0) return null;
  return (
    <span style={{
      position: 'absolute',
      top: '10px',
      right: '14px',
      minWidth: '18px',
      height: '18px',
      borderRadius: '9px',
      background: 'var(--error-color, #ef4444)',
      color: '#fff',
      fontSize: '0.65rem',
      fontWeight: '800',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      padding: '0 4px',
      boxShadow: '0 0 0 2px rgba(239,68,68,0.35)',
      animation: 'pulse-badge 2s infinite',
      lineHeight: 1,
    }}>
      {count > 99 ? '99+' : count}
    </span>
  );
};

export const Layout: React.FC = () => {
  const { logout, currentUser } = useAuth();
  const location = useLocation();
  const badges = useNotificationBadges();
  const [clearingCache, setClearingCache] = useState(false);
  const [cacheError, setCacheError] = useState('');
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);

  const refreshCache = async () => {
    setClearingCache(true);
    setCacheError('');
    try {
      await clearInterfaceCache();
    } catch {
      setCacheError('Actualisation impossible. Vérifiez votre connexion.');
      setClearingCache(false);
    }
  };

  const navItems = [
    { path: '/', label: 'Tableau de bord', icon: <LayoutDashboard size={20} />, badge: 0 },
    { path: '/map', label: 'Carte en direct', icon: <Map size={20} />, badge: 0 },
    { path: '/trends', label: 'Tendances demande', icon: <BarChart3 size={20} />, badge: 0 },
    { path: '/drivers', label: 'Chauffeurs', icon: <Car size={20} />, badge: badges.pendingDrivers + badges.pendingVehicles },
    { path: '/clients', label: 'Clients', icon: <Users size={20} />, badge: 0 },
    { path: '/rides', label: 'Courses', icon: <Navigation size={20} />, badge: badges.ridesAttention },
    { path: '/earnings', label: 'Suivi financier', icon: <DollarSign size={20} />, badge: 0 },
    { path: '/promos', label: 'Codes promo', icon: <Tag size={20} />, badge: 0 },
    { path: '/notifications', label: 'Notifications', icon: <BellRing size={20} />, badge: 0 },
    { path: '/support', label: 'Support & signalements', icon: <Inbox size={20} />, badge: badges.supportOpen },
    { path: '/audit', label: "Journal d'audit", icon: <History size={20} />, badge: 0 },
    { path: '/settings', label: 'Paramètres', icon: <Settings size={20} />, badge: 0 },
  ];

  return (
    <>
      <style>{`
        @keyframes pulse-badge {
          0%, 100% { transform: scale(1); box-shadow: 0 0 0 2px rgba(239,68,68,0.35); }
          50% { transform: scale(1.15); box-shadow: 0 0 0 5px rgba(239,68,68,0); }
        }
      `}</style>
      <div className="admin-shell">
        <div
          className={`admin-sidebar-backdrop ${mobileMenuOpen ? 'open' : ''}`}
          onClick={() => setMobileMenuOpen(false)}
        />

        {/* Sidebar */}
        <aside className={`glass-panel admin-sidebar ${mobileMenuOpen ? 'open' : ''}`}>
          <div style={{ padding: '22px 24px', borderBottom: 'var(--glass-border)', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
            <div>
              <h1 style={{ fontSize: '1.5rem', fontWeight: 'bold', color: 'var(--primary-color)' }}>GMH VTC</h1>
              <p style={{ fontSize: '0.8rem', color: 'var(--text-secondary)' }}>Portail Admin</p>
            </div>
            <button
              className="btn btn-outline admin-menu-btn"
              style={{ padding: '6px' }}
              onClick={() => setMobileMenuOpen(false)}
              aria-label="Fermer le menu"
            >
              <X size={18} />
            </button>
          </div>

          <nav style={{ flex: 1, padding: '12px 0', overflowY: 'auto' }}>
            <ul style={{ listStyle: 'none' }}>
              {navItems.map((item) => {
                const isActive = location.pathname === item.path;
                return (
                  <li key={item.path} style={{ position: 'relative' }}>
                    <Link
                      to={item.path}
                      onClick={() => setMobileMenuOpen(false)}
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        padding: '11px 24px',
                        color: isActive ? 'var(--text-primary)' : 'var(--text-secondary)',
                        textDecoration: 'none',
                        backgroundColor: isActive ? 'rgba(255, 255, 255, 0.1)' : 'transparent',
                        borderLeft: isActive ? '4px solid var(--primary-color)' : '4px solid transparent',
                        gap: '12px',
                        transition: 'all 0.2s',
                        paddingRight: '44px',
                        fontSize: '0.92rem',
                      }}
                    >
                      {item.icon}
                      <span style={{
                        fontWeight: item.badge > 0 ? '700' : undefined,
                        color: item.badge > 0 && !isActive ? 'var(--text-primary)' : undefined,
                      }}>
                        {item.label}
                      </span>
                    </Link>
                    <RedDot count={item.badge} />
                  </li>
                );
              })}
            </ul>
          </nav>

          <div style={{ padding: '20px 24px', borderTop: 'var(--glass-border)' }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: '12px', marginBottom: '14px' }}>
              <div style={{ width: '38px', height: '38px', flexShrink: 0, borderRadius: '50%', background: 'var(--primary-color)', display: 'flex', alignItems: 'center', justifyContent: 'center', fontWeight: 'bold' }}>
                {currentUser?.email?.charAt(0).toUpperCase()}
              </div>
              <div style={{ overflow: 'hidden' }}>
                <p style={{ fontSize: '0.85rem', fontWeight: '500', textOverflow: 'ellipsis', overflow: 'hidden', whiteSpace: 'nowrap' }}>{currentUser?.email}</p>
                <p style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Administrateur</p>
              </div>
            </div>
            <button className="btn btn-outline" style={{ width: '100%' }} onClick={logout}>
              <LogOut size={16} /> Déconnexion
            </button>
            <button className="btn btn-outline" style={{ width: '100%', marginTop: 8 }} disabled={clearingCache} onClick={() => void refreshCache()}>
              <RefreshCw size={16} /> {clearingCache ? 'Actualisation…' : 'Vider le cache'}
            </button>
            {cacheError && <p role="alert" style={{ fontSize: '.75rem', color: 'var(--error-color)', marginTop: 6 }}>{cacheError}</p>}
          </div>
        </aside>

        {/* Main Content */}
        <main className="admin-main">
          <header className="glass-panel" style={{ padding: '14px 20px', marginBottom: '16px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '12px', flexWrap: 'wrap' }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
              <button
                className="btn btn-outline admin-menu-btn"
                style={{ padding: '6px 8px' }}
                onClick={() => setMobileMenuOpen(true)}
                aria-label="Ouvrir le menu"
              >
                <Menu size={20} />
              </button>
              <h2 style={{ fontSize: '1.2rem', fontWeight: '500' }}>
                {navItems.find((i) => i.path === location.pathname)?.label || 'Administration'}
              </h2>
            </div>
            {(badges.pendingDrivers > 0 || badges.pendingVehicles > 0 || badges.supportOpen > 0 || badges.ridesAttention > 0 || badges.cashCommissionsDue > 0) && (
              <div style={{ display: 'flex', gap: '10px', alignItems: 'center', flexWrap: 'wrap' }}>
                {badges.ridesAttention > 0 && (
                  <Link to="/rides" style={{ textDecoration: 'none' }}>
                    <span style={{
                      display: 'flex', alignItems: 'center', gap: '6px',
                      background: 'rgba(245,158,11,0.15)',
                      border: '1px solid rgba(245,158,11,0.4)',
                      borderRadius: '20px',
                      padding: '4px 12px',
                      fontSize: '0.8rem',
                      color: '#fbbf24',
                      fontWeight: '700',
                    }}>
                      {badges.ridesAttention} course{badges.ridesAttention > 1 ? 's' : ''} à traiter
                    </span>
                  </Link>
                )}
                {badges.cashCommissionsDue > 0 && (
                  <Link to="/rides" style={{ textDecoration: 'none' }}>
                    <span style={{
                      display: 'flex', alignItems: 'center', gap: '6px',
                      background: 'rgba(148,163,184,0.15)',
                      border: '1px solid rgba(148,163,184,0.35)',
                      borderRadius: '20px',
                      padding: '4px 12px',
                      fontSize: '0.78rem',
                      color: '#cbd5e1',
                      fontWeight: '600',
                    }}>
                      {badges.cashCommissionsDue} espèces à compenser
                    </span>
                  </Link>
                )}
                {badges.pendingVehicles > 0 && (
                  <Link to="/drivers" style={{ textDecoration: 'none' }}>
                    <span style={{
                      display: 'flex', alignItems: 'center', gap: '6px',
                      background: 'rgba(59,130,246,0.15)',
                      border: '1px solid rgba(59,130,246,0.4)',
                      borderRadius: '20px',
                      padding: '4px 12px',
                      fontSize: '0.8rem',
                      color: '#60a5fa',
                      fontWeight: '700',
                    }}>
                      {badges.pendingVehicles} véhicule{badges.pendingVehicles > 1 ? 's' : ''} à valider
                    </span>
                  </Link>
                )}
                {badges.pendingDrivers > 0 && (
                  <Link to="/drivers" style={{ textDecoration: 'none' }}>
                    <span style={{
                      display: 'flex', alignItems: 'center', gap: '6px',
                      background: 'rgba(239,68,68,0.15)',
                      border: '1px solid rgba(239,68,68,0.4)',
                      borderRadius: '20px',
                      padding: '4px 12px',
                      fontSize: '0.8rem',
                      color: '#ef4444',
                      fontWeight: '700',
                    }}>
                      {badges.pendingDrivers} chauffeur{badges.pendingDrivers > 1 ? 's' : ''} en attente
                    </span>
                  </Link>
                )}
                {badges.supportOpen > 0 && (
                  <Link to="/support" style={{ textDecoration: 'none' }}>
                    <span style={{
                      display: 'flex', alignItems: 'center', gap: '6px',
                      background: 'rgba(239,68,68,0.15)',
                      border: '1px solid rgba(239,68,68,0.4)',
                      borderRadius: '20px',
                      padding: '4px 12px',
                      fontSize: '0.8rem',
                      color: '#ef4444',
                      fontWeight: '700',
                    }}>
                      {badges.supportOpen} ticket{badges.supportOpen > 1 ? 's' : ''} ouvert{badges.supportOpen > 1 ? 's' : ''}
                    </span>
                  </Link>
                )}
              </div>
            )}
          </header>
          <div className="glass-panel animate-fade-in" style={{ flex: 1, padding: '20px', overflowY: 'auto' }}>
            <Outlet />
          </div>
        </main>
      </div>
    </>
  );
};
