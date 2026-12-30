import React, { useState } from 'react';
import { Link } from 'react-router-dom';
import { Euro, Car, Activity, Users, TrendingUp, Percent, XCircle, Clock } from 'lucide-react';
import {
  AreaChart, Area, XAxis, YAxis, CartesianGrid, Tooltip, ResponsiveContainer,
  PieChart, Pie, Cell, BarChart, Bar, Legend,
} from 'recharts';
import { KpiCard } from '../components/KpiCard';
import { PeriodSelector } from '../components/PeriodSelector';
import type { Period } from '../components/PeriodSelector';
import { useRealtimeRides } from '../hooks/useRealtimeRides';
import { useRealtimeDrivers, useRealtimeClients } from '../hooks/useRealtimeDrivers';
import { WeeklyDashboard } from '../components/WeeklyDashboard';
import { PlatformPayouts } from '../components/PlatformPayouts';
import { formatShortParisDay } from '../utils/firestoreDate';

const VEHICLE_COLORS: Record<string, string> = {
  'Éco': '#10b981',
  'Confort': '#3b82f6',
  'Premium': '#8b5cf6',
  'Van': '#f59e0b',
  'Élec': '#10b981',
  'Groupe': '#ef4444',
  'Inconnu': '#6b7280',
};

const formatEuro = (n: number) => `${n.toFixed(2)} €`;

export const Dashboard: React.FC = () => {
  const [period, setPeriod] = useState<Period>('month');
  const { stats, loading } = useRealtimeRides(period);
  const { stats: driverStats } = useRealtimeDrivers();
  const { totalClients } = useRealtimeClients();

  const chartData = Object.entries(stats.revenueByDay)
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([date, revenue]) => {
      const commission = stats.commissionByDay[date] ?? revenue * stats.commissionRate;
      const payout = stats.payoutByDay[date] ?? revenue - commission;
      return {
        name: formatShortParisDay(date),
        revenus: parseFloat(revenue.toFixed(2)),
        commission: parseFloat(commission.toFixed(2)),
        chauffeurs: parseFloat(payout.toFixed(2)),
      };
    });

  const vehicleData = Object.entries(stats.revenueByVehicle).map(([name, value]) => ({
    name,
    value: parseFloat(value.toFixed(2)),
  }));

  const hourlyData = stats.revenueByHour.map((amount, hour) => ({
    name: `${hour}h`,
    revenus: parseFloat(amount.toFixed(2)),
  }));

  const topDrivers = Object.entries(stats.revenueByDriver)
    .sort(([, a], [, b]) => b.revenue - a.revenue)
    .slice(0, 5)
    .map(([id, data]) => ({
      id,
      name: data.name,
      revenue: data.revenue,
      rides: data.rides,
      commission: data.commission,
      payout: data.payout,
    }));

  if (loading) {
    return (
      <div style={{ display: 'flex', justifyContent: 'center', alignItems: 'center', height: '60vh' }}>
        <div style={{ textAlign: 'center' }}>
          <div style={{
            width: '48px', height: '48px', borderRadius: '50%',
            border: '3px solid rgba(59, 130, 246, 0.2)', borderTopColor: 'var(--primary-color)',
            animation: 'spin 1s linear infinite', margin: '0 auto 16px',
          }} />
          <p style={{ color: 'var(--text-secondary)' }}>Chargement des données en temps réel...</p>
        </div>
      </div>
    );
  }

  return (
    <div>
      <WeeklyDashboard drivers={driverStats.drivers} />
      <PlatformPayouts />

      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '24px', flexWrap: 'wrap', gap: '12px' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
          <h2 style={{ fontSize: '1.25rem', fontWeight: '700' }}>Autres indicateurs financiers</h2>
          <div style={{
            display: 'flex', alignItems: 'center', gap: '6px',
            padding: '4px 10px', borderRadius: '20px',
            backgroundColor: 'rgba(16, 185, 129, 0.12)', border: '1px solid rgba(16, 185, 129, 0.25)',
          }}>
            <div style={{
              width: '8px', height: '8px', borderRadius: '50%',
              backgroundColor: '#10b981', boxShadow: '0 0 8px #10b981',
              animation: 'pulse 2s infinite',
            }} />
            <span style={{ fontSize: '0.6875rem', color: '#10b981', fontWeight: '600' }}>EN DIRECT</span>
          </div>
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: '16px', flexWrap: 'wrap' }}>
          <PeriodSelector value={period} onChange={setPeriod} />
          <span style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>
            Mis à jour : {stats.lastUpdated.toLocaleTimeString('fr-FR')}
          </span>
        </div>
      </div>

      {driverStats.pendingDrivers > 0 && (
        <div style={{
          backgroundColor: 'rgba(245, 158, 11, 0.1)',
          border: '1px solid rgba(245, 158, 11, 0.3)',
          borderRadius: '8px',
          padding: '16px',
          marginBottom: '24px',
          display: 'flex',
          alignItems: 'center',
          gap: '12px',
          flexWrap: 'wrap',
        }}>
          <Users size={24} color="#f59e0b" />
          <div style={{ flex: 1 }}>
            <h4 style={{ color: '#f59e0b', margin: '0 0 4px 0', fontSize: '1rem' }}>Action requise : chauffeurs en attente</h4>
            <p style={{ color: 'var(--text-secondary)', margin: 0, fontSize: '0.875rem' }}>
              Vous avez {driverStats.pendingDrivers} chauffeur{driverStats.pendingDrivers > 1 ? 's' : ''} en attente de vérification de profil.
            </p>
          </div>
          <Link to="/drivers" className="btn btn-primary" style={{ backgroundColor: '#f59e0b', color: '#fff', textDecoration: 'none' }}>
            Vérifier maintenant
          </Link>
        </div>
      )}

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '16px', marginBottom: '16px' }}>
        <KpiCard
          title="Chiffre d'affaires"
          value={formatEuro(stats.totalRevenue)}
          icon={<Euro size={22} />}
          color="#8b5cf6"
          subtitle={`${stats.rideCount} course${stats.rideCount > 1 ? 's' : ''} terminée${stats.rideCount > 1 ? 's' : ''}`}
          live
        />
        <KpiCard
          title="Commission plateforme"
          value={formatEuro(stats.totalCommission)}
          icon={<Percent size={22} />}
          color="#3b82f6"
          subtitle={`Taux moyen : ${(stats.commissionRate * 100).toFixed(0)} %`}
          live
        />
        <KpiCard
          title="Revenus chauffeurs"
          value={formatEuro(stats.totalDriverPayout)}
          icon={<TrendingUp size={22} />}
          color="#10b981"
          subtitle="Après commission"
          live
        />
        <KpiCard
          title="Valeur moy. / course"
          value={formatEuro(stats.averageRideValue)}
          icon={<Activity size={22} />}
          color="#f59e0b"
          subtitle={`Taux d'annulation : ${stats.cancelRate.toFixed(1)} %`}
        />
      </div>

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '16px', marginBottom: '24px' }}>
        <KpiCard
          title="Courses actives"
          value={stats.activeRides}
          icon={<Car size={22} />}
          color="#f59e0b"
          subtitle="En ce moment"
          live
        />
        <KpiCard
          title="Chauffeurs en ligne"
          value={driverStats.activeDrivers}
          icon={<Activity size={22} />}
          color="#10b981"
          subtitle={`${driverStats.totalDrivers} inscrit${driverStats.totalDrivers > 1 ? 's' : ''} au total`}
          live
        />
        <KpiCard
          title="Clients inscrits"
          value={totalClients}
          icon={<Users size={22} />}
          color="#6366f1"
        />
        <KpiCard
          title="Courses annulées"
          value={stats.cancelledCount}
          icon={<XCircle size={22} />}
          color="#ef4444"
          subtitle={`${stats.cancelRate.toFixed(1)} % du total`}
        />
      </div>

      <div className="dashboard-grid-2" style={{ display: 'grid', gridTemplateColumns: '2fr 1fr', gap: '16px', marginBottom: '16px' }}>
        <div className="glass-panel" style={{ padding: '24px' }}>
          <h3 style={{ fontSize: '1rem', fontWeight: '600', marginBottom: '20px', display: 'flex', alignItems: 'center', gap: '8px' }}>
            <TrendingUp size={18} style={{ color: 'var(--primary-color)' }} />
            Revenus dans le temps
          </h3>
          <div style={{ height: '300px', width: '100%' }}>
            {chartData.length === 0 ? (
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', height: '100%', color: 'var(--text-secondary)' }}>
                Aucune donnée pour cette période
              </div>
            ) : (
              <ResponsiveContainer width="100%" height="100%">
                <AreaChart data={chartData} margin={{ top: 10, right: 30, left: 0, bottom: 0 }}>
                  <defs>
                    <linearGradient id="colorTotal" x1="0" y1="0" x2="0" y2="1">
                      <stop offset="5%" stopColor="#8b5cf6" stopOpacity={0.4} />
                      <stop offset="95%" stopColor="#8b5cf6" stopOpacity={0} />
                    </linearGradient>
                    <linearGradient id="colorCommission" x1="0" y1="0" x2="0" y2="1">
                      <stop offset="5%" stopColor="#3b82f6" stopOpacity={0.3} />
                      <stop offset="95%" stopColor="#3b82f6" stopOpacity={0} />
                    </linearGradient>
                  </defs>
                  <CartesianGrid strokeDasharray="3 3" stroke="rgba(255,255,255,0.06)" />
                  <XAxis dataKey="name" stroke="var(--text-secondary)" tick={{ fontSize: 11 }} />
                  <YAxis stroke="var(--text-secondary)" tick={{ fontSize: 11 }} tickFormatter={(v) => `${v} €`} />
                  <Tooltip
                    contentStyle={{
                      backgroundColor: 'rgba(15, 23, 42, 0.95)',
                      border: '1px solid rgba(255,255,255,0.1)',
                      borderRadius: '12px',
                      color: '#fff',
                      boxShadow: '0 8px 32px rgba(0,0,0,0.4)',
                    }}
                    formatter={(value, name) => [
                      `${Number(value ?? 0).toFixed(2)} €`,
                      name === 'revenus' ? 'CA total' : name === 'commission' ? 'Commission' : 'Part chauffeurs',
                    ]}
                  />
                  <Legend
                    formatter={(value) =>
                      value === 'revenus' ? 'CA total' : value === 'commission' ? 'Commission' : 'Part chauffeurs'
                    }
                  />
                  <Area type="monotone" dataKey="revenus" stroke="#8b5cf6" fillOpacity={1} fill="url(#colorTotal)" strokeWidth={2} />
                  <Area type="monotone" dataKey="commission" stroke="#3b82f6" fillOpacity={1} fill="url(#colorCommission)" strokeWidth={2} />
                </AreaChart>
              </ResponsiveContainer>
            )}
          </div>
        </div>

        <div className="glass-panel" style={{ padding: '24px' }}>
          <h3 style={{ fontSize: '1rem', fontWeight: '600', marginBottom: '20px', display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Car size={18} style={{ color: 'var(--primary-color)' }} />
            Répartition par véhicule
          </h3>
          <div style={{ height: '300px', width: '100%' }}>
            {vehicleData.length === 0 ? (
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', height: '100%', color: 'var(--text-secondary)' }}>
                Aucune donnée
              </div>
            ) : (
              <ResponsiveContainer width="100%" height="100%">
                <PieChart>
                  <Pie
                    data={vehicleData}
                    cx="50%"
                    cy="45%"
                    innerRadius={55}
                    outerRadius={90}
                    paddingAngle={4}
                    dataKey="value"
                    label={({ name, percent }) => `${name ?? ''} ${((percent ?? 0) * 100).toFixed(0)} %`}
                    labelLine={{ stroke: 'var(--text-secondary)' }}
                  >
                    {vehicleData.map((entry) => (
                      <Cell key={entry.name} fill={VEHICLE_COLORS[entry.name] || '#6b7280'} />
                    ))}
                  </Pie>
                  <Tooltip
                    contentStyle={{
                      backgroundColor: 'rgba(15, 23, 42, 0.95)',
                      border: '1px solid rgba(255,255,255,0.1)',
                      borderRadius: '12px',
                      color: '#fff',
                    }}
                    formatter={(value) => [`${Number(value ?? 0).toFixed(2)} €`, 'Revenus']}
                  />
                </PieChart>
              </ResponsiveContainer>
            )}
          </div>
        </div>
      </div>

      <div className="dashboard-grid-2" style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '16px' }}>
        <div className="glass-panel" style={{ padding: '24px' }}>
          <h3 style={{ fontSize: '1rem', fontWeight: '600', marginBottom: '20px', display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Clock size={18} style={{ color: '#f59e0b' }} />
            Heures de pointe
          </h3>
          <div style={{ height: '250px', width: '100%' }}>
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={hourlyData} margin={{ top: 5, right: 10, left: 0, bottom: 0 }}>
                <CartesianGrid strokeDasharray="3 3" stroke="rgba(255,255,255,0.06)" />
                <XAxis dataKey="name" stroke="var(--text-secondary)" tick={{ fontSize: 10 }} interval={2} />
                <YAxis stroke="var(--text-secondary)" tick={{ fontSize: 10 }} tickFormatter={(v) => `${v} €`} />
                <Tooltip
                  contentStyle={{
                    backgroundColor: 'rgba(15, 23, 42, 0.95)',
                    border: '1px solid rgba(255,255,255,0.1)',
                    borderRadius: '12px',
                    color: '#fff',
                  }}
                  formatter={(value) => [`${Number(value ?? 0).toFixed(2)} €`, 'Revenus']}
                />
                <Bar dataKey="revenus" fill="#f59e0b" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="glass-panel" style={{ padding: '24px' }}>
          <h3 style={{ fontSize: '1rem', fontWeight: '600', marginBottom: '20px', display: 'flex', alignItems: 'center', gap: '8px' }}>
            <Users size={18} style={{ color: '#10b981' }} />
            Top 5 chauffeurs par CA
          </h3>
          {topDrivers.length === 0 ? (
            <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', height: '200px', color: 'var(--text-secondary)' }}>
              Aucune donnée
            </div>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: '12px' }}>
              {topDrivers.map((driver, idx) => {
                const maxRevenue = topDrivers[0]?.revenue || 1;
                const barWidth = (driver.revenue / maxRevenue) * 100;
                return (
                  <div key={driver.id} style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
                    <div style={{
                      width: '28px', height: '28px', borderRadius: '50%',
                      backgroundColor: idx === 0 ? '#f59e0b' : idx === 1 ? '#94a3b8' : idx === 2 ? '#cd7f32' : 'var(--surface-color)',
                      display: 'flex', alignItems: 'center', justifyContent: 'center',
                      fontSize: '0.75rem', fontWeight: '700',
                      border: idx < 3 ? 'none' : '1px solid rgba(255,255,255,0.1)',
                    }}>
                      {idx + 1}
                    </div>
                    <div style={{ flex: 1, minWidth: 0 }}>
                      <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: '4px' }}>
                        <span style={{ fontSize: '0.8125rem', fontWeight: '500', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                          {driver.name}
                        </span>
                        <span style={{ fontSize: '0.8125rem', fontWeight: '700', color: '#10b981' }}>
                          {formatEuro(driver.revenue)}
                        </span>
                      </div>
                      <div style={{ height: '6px', borderRadius: '3px', backgroundColor: 'rgba(255,255,255,0.06)', overflow: 'hidden' }}>
                        <div style={{
                          height: '100%', borderRadius: '3px',
                          width: `${barWidth}%`,
                          background: 'linear-gradient(90deg, #10b981, #3b82f6)',
                          transition: 'width 0.5s ease',
                        }} />
                      </div>
                      <div style={{ display: 'flex', justifyContent: 'space-between', marginTop: '4px' }}>
                        <span style={{ fontSize: '0.6875rem', color: 'var(--text-secondary)' }}>
                          {driver.rides} course{driver.rides > 1 ? 's' : ''}
                        </span>
                        <span style={{ fontSize: '0.6875rem', color: 'var(--text-secondary)' }}>
                          Commission : {formatEuro(driver.commission)}
                        </span>
                      </div>
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      </div>

      <style>{`
        @keyframes pulse {
          0%, 100% { opacity: 1; }
          50% { opacity: 0.4; }
        }
      `}</style>
    </div>
  );
};
