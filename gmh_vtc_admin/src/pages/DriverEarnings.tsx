import React, { useEffect, useState } from 'react';
import { collection, getDocs } from 'firebase/firestore';
import { TrendingUp, Search, ArrowUpDown, ChevronDown, ChevronUp, Download } from 'lucide-react';
import { db } from '../firebase';
import { BarChart, Bar, XAxis, YAxis, CartesianGrid, Tooltip, ResponsiveContainer, Legend } from 'recharts';
import { PeriodSelector } from '../components/PeriodSelector';
import type { Period } from '../components/PeriodSelector';
import { useRealtimeRides } from '../hooks/useRealtimeRides';
import { downloadCsv } from '../utils/exportCsv';
import { toDateSafe } from '../utils/firestoreDate';
import { formatAddress } from '../utils/formatAddress';

type SortField = 'revenue' | 'rides' | 'name' | 'commission' | 'payout';
type SortDir = 'asc' | 'desc';

const formatEuro = (n: number) => `${n.toFixed(2)} €`;

const SortIcon: React.FC<{ field: SortField; sortField: SortField; sortDir: SortDir }> = ({
  field,
  sortField,
  sortDir,
}) => {
  if (sortField !== field) return <ArrowUpDown size={12} style={{ opacity: 0.3 }} />;
  return sortDir === 'desc' ? <ChevronDown size={14} /> : <ChevronUp size={14} />;
};

export const DriverEarnings: React.FC = () => {
  const [period, setPeriod] = useState<Period>('month');
  const [search, setSearch] = useState('');
  const [sortField, setSortField] = useState<SortField>('revenue');
  const [sortDir, setSortDir] = useState<SortDir>('desc');
  const [expandedDriver, setExpandedDriver] = useState<string | null>(null);
  const [driverNamesMap, setDriverNamesMap] = useState<Record<string, string>>({});
  const { stats, loading } = useRealtimeRides(period);

  useEffect(() => {
    void getDocs(collection(db, 'drivers'))
      .then((snap) => {
        const map: Record<string, string> = {};
        snap.docs.forEach((docSnap) => {
          const d = docSnap.data();
          const name = `${d.firstName || ''} ${d.lastName || ''}`.trim() || d.email || docSnap.id.slice(0, 8);
          map[docSnap.id] = name;
        });
        setDriverNamesMap(map);
      })
      .catch(() => {});
  }, []);

  const drivers = Object.entries(stats.revenueByDriver)
    .map(([id, data]) => ({
      id,
      name: (data.name && data.name !== 'Inconnu' ? data.name : driverNamesMap[id]) || 'Inconnu',
      revenue: data.revenue,
      rides: data.rides,
      commission: data.commission,
      payout: data.payout,
      questBonuses: data.questBonuses,
      cashCommissionDue: data.cashCommissionDue,
      avgPerRide: data.rides > 0 ? data.revenue / data.rides : 0,
    }))
    .filter((d) => {
      if (!search) return true;
      return d.name.toLowerCase().includes(search.toLowerCase()) || d.id.toLowerCase().includes(search.toLowerCase());
    })
    .sort((a, b) => {
      let cmp = 0;
      switch (sortField) {
        case 'revenue': cmp = a.revenue - b.revenue; break;
        case 'rides': cmp = a.rides - b.rides; break;
        case 'name': cmp = a.name.localeCompare(b.name, 'fr'); break;
        case 'commission': cmp = a.commission - b.commission; break;
        case 'payout': cmp = a.payout - b.payout; break;
      }
      return sortDir === 'desc' ? -cmp : cmp;
    });

  const totalRevenue = drivers.reduce((s, d) => s + d.revenue, 0);
  const totalCommission = drivers.reduce((s, d) => s + d.commission, 0);
  const totalPayout = drivers.reduce((s, d) => s + d.payout, 0);
  const totalRides = drivers.reduce((s, d) => s + d.rides, 0);

  const chartDrivers = [...drivers].sort((a, b) => b.revenue - a.revenue).slice(0, 10);
  const chartData = chartDrivers.map((d) => ({
    name: d.name.length > 12 ? d.name.substring(0, 12) + '…' : d.name,
    CA: parseFloat(d.revenue.toFixed(2)),
    commission: parseFloat(d.commission.toFixed(2)),
    payout: parseFloat(d.payout.toFixed(2)),
  }));

  const getDriverRides = (driverId: string) => {
    return stats.rides
      .filter((r) => r.driverId === driverId && r.status === 'completed')
      .sort((a, b) => {
        const aTime = toDateSafe(a.completedAt ?? a.createdAt)?.getTime() || 0;
        const bTime = toDateSafe(b.completedAt ?? b.createdAt)?.getTime() || 0;
        return bTime - aTime;
      })
      .slice(0, 20);
  };

  const handleSort = (field: SortField) => {
    if (sortField === field) {
      setSortDir(sortDir === 'desc' ? 'asc' : 'desc');
    } else {
      setSortField(field);
      setSortDir('desc');
    }
  };

  if (loading) {
    return (
      <div style={{ display: 'flex', justifyContent: 'center', alignItems: 'center', height: '60vh' }}>
        <div style={{ textAlign: 'center' }}>
          <div style={{
            width: '48px', height: '48px', borderRadius: '50%',
            border: '3px solid rgba(59, 130, 246, 0.2)', borderTopColor: 'var(--primary-color)',
            animation: 'spin 1s linear infinite', margin: '0 auto 16px',
          }} />
          <p style={{ color: 'var(--text-secondary)' }}>Chargement...</p>
        </div>
      </div>
    );
  }

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '24px', flexWrap: 'wrap', gap: '12px' }}>
        <h2 style={{ fontSize: '1.25rem', fontWeight: '700' }}>Suivi financier par chauffeur</h2>
        <div style={{ display: 'flex', gap: '10px', alignItems: 'center', flexWrap: 'wrap' }}>
          <PeriodSelector value={period} onChange={setPeriod} />
          <button
            className="btn btn-outline"
            onClick={() =>
              downloadCsv(
                `revenus-chauffeurs-${period}.csv`,
                ['Chauffeur', 'ID', 'Courses', 'CA brut (EUR)', 'Commission (EUR)', 'Espèces dues (EUR)', 'Net chauffeur (EUR)', 'Bonus quêtes (EUR)', 'Moyenne / course (EUR)'],
                drivers.map((d) => [
                  d.name,
                  d.id,
                  d.rides,
                  d.revenue.toFixed(2),
                  d.commission.toFixed(2),
                  d.cashCommissionDue.toFixed(2),
                  d.payout.toFixed(2),
                  d.questBonuses.toFixed(2),
                  d.avgPerRide.toFixed(2),
                ])
              )
            }
          >
            <Download size={16} /> Export CSV
          </button>
        </div>
      </div>

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(180px, 1fr))', gap: '16px', marginBottom: '24px' }}>
        <div className="glass-panel" style={{ padding: '20px', textAlign: 'center' }}>
          <p style={{ fontSize: '0.75rem', color: 'var(--text-secondary)', marginBottom: '4px', textTransform: 'uppercase', letterSpacing: '0.05em' }}>CA total</p>
          <p style={{ fontSize: '1.5rem', fontWeight: '700', color: '#8b5cf6' }}>{formatEuro(totalRevenue)}</p>
        </div>
        <div className="glass-panel" style={{ padding: '20px', textAlign: 'center' }}>
          <p style={{ fontSize: '0.75rem', color: 'var(--text-secondary)', marginBottom: '4px', textTransform: 'uppercase', letterSpacing: '0.05em' }}>Commission</p>
          <p style={{ fontSize: '1.5rem', fontWeight: '700', color: '#3b82f6' }}>{formatEuro(totalCommission)}</p>
        </div>
        <div className="glass-panel" style={{ padding: '20px', textAlign: 'center' }}>
          <p style={{ fontSize: '0.75rem', color: 'var(--text-secondary)', marginBottom: '4px', textTransform: 'uppercase', letterSpacing: '0.05em' }}>Revenus chauffeurs</p>
          <p style={{ fontSize: '1.5rem', fontWeight: '700', color: '#10b981' }}>{formatEuro(totalPayout)}</p>
        </div>
        <div className="glass-panel" style={{ padding: '20px', textAlign: 'center' }}>
          <p style={{ fontSize: '0.75rem', color: 'var(--text-secondary)', marginBottom: '4px', textTransform: 'uppercase', letterSpacing: '0.05em' }}>Total courses</p>
          <p style={{ fontSize: '1.5rem', fontWeight: '700', color: '#f59e0b' }}>{totalRides}</p>
        </div>
      </div>

      {chartData.length > 0 && (
        <div className="glass-panel" style={{ padding: '24px', marginBottom: '24px' }}>
          <h3 style={{ fontSize: '1rem', fontWeight: '600', marginBottom: '20px', display: 'flex', alignItems: 'center', gap: '8px' }}>
            <TrendingUp size={18} style={{ color: 'var(--primary-color)' }} />
            Top 10 chauffeurs — répartition CA / commission
          </h3>
          <div style={{ height: '300px', width: '100%' }}>
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={chartData} margin={{ top: 5, right: 30, left: 0, bottom: 5 }}>
                <CartesianGrid strokeDasharray="3 3" stroke="rgba(255,255,255,0.06)" />
                <XAxis dataKey="name" stroke="var(--text-secondary)" tick={{ fontSize: 11 }} />
                <YAxis stroke="var(--text-secondary)" tick={{ fontSize: 11 }} tickFormatter={(v) => `${v} €`} />
                <Tooltip
                  contentStyle={{
                    backgroundColor: 'rgba(15, 23, 42, 0.95)',
                    border: '1px solid rgba(255,255,255,0.1)',
                    borderRadius: '12px',
                    color: '#fff',
                  }}
                  formatter={(value, name) => [
                    `${Number(value ?? 0).toFixed(2)} €`,
                    name === 'payout' ? 'Net chauffeur' : name === 'commission' ? 'Commission' : 'CA brut',
                  ]}
                />
                <Legend
                  formatter={(value) =>
                    value === 'payout' ? 'Net chauffeur' : value === 'commission' ? 'Commission' : 'CA brut'
                  }
                />
                <Bar dataKey="payout" stackId="a" fill="#10b981" radius={[0, 0, 0, 0]} />
                <Bar dataKey="commission" stackId="a" fill="#3b82f6" radius={[4, 4, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        </div>
      )}

      <div style={{ marginBottom: '16px' }}>
        <div style={{ position: 'relative', maxWidth: '400px' }}>
          <Search size={18} style={{ position: 'absolute', left: '14px', top: '50%', transform: 'translateY(-50%)', color: 'var(--text-secondary)' }} />
          <input
            className="input-field"
            placeholder="Rechercher un chauffeur..."
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            style={{ paddingLeft: '42px' }}
          />
        </div>
      </div>

      <div className="glass-panel" style={{ overflow: 'hidden' }}>
        <div className="table-container">
          <table>
            <thead>
              <tr>
                <th style={{ width: '40px' }}>#</th>
                <th onClick={() => handleSort('name')} style={{ cursor: 'pointer', userSelect: 'none' }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: '4px' }}>Chauffeur <SortIcon field="name" sortField={sortField} sortDir={sortDir} /></div>
                </th>
                <th onClick={() => handleSort('rides')} style={{ cursor: 'pointer', userSelect: 'none', textAlign: 'right' }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: '4px', justifyContent: 'flex-end' }}>Courses <SortIcon field="rides" sortField={sortField} sortDir={sortDir} /></div>
                </th>
                <th onClick={() => handleSort('revenue')} style={{ cursor: 'pointer', userSelect: 'none', textAlign: 'right' }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: '4px', justifyContent: 'flex-end' }}>CA brut <SortIcon field="revenue" sortField={sortField} sortDir={sortDir} /></div>
                </th>
                <th onClick={() => handleSort('commission')} style={{ cursor: 'pointer', userSelect: 'none', textAlign: 'right' }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: '4px', justifyContent: 'flex-end' }}>Commission <SortIcon field="commission" sortField={sortField} sortDir={sortDir} /></div>
                </th>
                <th onClick={() => handleSort('payout')} style={{ cursor: 'pointer', userSelect: 'none', textAlign: 'right' }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: '4px', justifyContent: 'flex-end' }}>Net chauffeur <SortIcon field="payout" sortField={sortField} sortDir={sortDir} /></div>
                </th>
                <th style={{ textAlign: 'right' }}>Moy. / course</th>
                <th style={{ width: '40px' }}></th>
              </tr>
            </thead>
            <tbody>
              {drivers.length === 0 ? (
                <tr>
                  <td colSpan={8} style={{ textAlign: 'center', padding: '40px', color: 'var(--text-secondary)' }}>
                    Aucun chauffeur trouvé pour cette période.
                  </td>
                </tr>
              ) : (
                drivers.map((driver, idx) => (
                  <React.Fragment key={driver.id}>
                    <tr
                      onClick={() => setExpandedDriver(expandedDriver === driver.id ? null : driver.id)}
                      style={{ cursor: 'pointer', transition: 'background-color 0.2s' }}
                    >
                      <td style={{ fontWeight: '700', color: 'var(--text-secondary)' }}>{idx + 1}</td>
                      <td>
                        <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
                          <div style={{
                            width: '32px', height: '32px', borderRadius: '50%',
                            background: 'linear-gradient(135deg, var(--primary-color), #8b5cf6)',
                            display: 'flex', alignItems: 'center', justifyContent: 'center',
                            fontWeight: '700', fontSize: '0.75rem',
                          }}>
                            {driver.name.charAt(0).toUpperCase()}
                          </div>
                          <span style={{ fontWeight: '500' }}>{driver.name}</span>
                        </div>
                      </td>
                      <td style={{ textAlign: 'right', fontWeight: '600' }}>{driver.rides}</td>
                      <td style={{ textAlign: 'right', fontWeight: '700', color: '#8b5cf6' }}>{formatEuro(driver.revenue)}</td>
                      <td style={{ textAlign: 'right', color: '#3b82f6' }}>
                        {formatEuro(driver.commission)}
                        {driver.cashCommissionDue > 0 && (
                          <div style={{ fontSize: '0.68rem', color: '#fbbf24' }}>
                            dont {formatEuro(driver.cashCommissionDue)} espèces dues
                          </div>
                        )}
                      </td>
                      <td style={{ textAlign: 'right', fontWeight: '700', color: '#10b981' }}>
                        {formatEuro(driver.payout)}
                        {driver.questBonuses > 0 && (
                          <div style={{ fontSize: '0.68rem', color: '#34d399' }}>
                            +{formatEuro(driver.questBonuses)} quête (manuel)
                          </div>
                        )}
                      </td>
                      <td style={{ textAlign: 'right', color: 'var(--text-secondary)' }}>{formatEuro(driver.avgPerRide)}</td>
                      <td>
                        {expandedDriver === driver.id ? <ChevronUp size={16} /> : <ChevronDown size={16} />}
                      </td>
                    </tr>
                    {expandedDriver === driver.id && (
                      <tr>
                        <td colSpan={8} style={{ padding: 0 }}>
                          <div style={{
                            backgroundColor: 'rgba(255,255,255,0.02)',
                            padding: '16px 24px',
                            borderTop: '1px solid rgba(255,255,255,0.05)',
                            borderBottom: '1px solid rgba(255,255,255,0.05)',
                          }}>
                            <h4 style={{ fontSize: '0.8125rem', fontWeight: '600', marginBottom: '12px', color: 'var(--text-secondary)' }}>
                              Dernières courses de {driver.name}
                            </h4>
                            <table style={{ width: '100%' }}>
                              <thead>
                                <tr>
                                  <th style={{ fontSize: '0.6875rem', padding: '6px 8px' }}>Date</th>
                                  <th style={{ fontSize: '0.6875rem', padding: '6px 8px' }}>Départ</th>
                                  <th style={{ fontSize: '0.6875rem', padding: '6px 8px' }}>Destination</th>
                                  <th style={{ fontSize: '0.6875rem', padding: '6px 8px' }}>Véhicule</th>
                                  <th style={{ fontSize: '0.6875rem', padding: '6px 8px', textAlign: 'right' }}>Montant</th>
                                </tr>
                              </thead>
                              <tbody>
                                {getDriverRides(driver.id).map((ride) => {
                                  const date = toDateSafe(ride.completedAt ?? ride.createdAt);
                                  return (
                                    <tr key={ride.id}>
                                      <td style={{ fontSize: '0.75rem', padding: '6px 8px' }}>
                                        {date ? date.toLocaleDateString('fr-FR', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' }) : '—'}
                                      </td>
                                      <td style={{ fontSize: '0.75rem', padding: '6px 8px', maxWidth: '180px', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                                        {formatAddress(ride.pickupAddress)}
                                      </td>
                                      <td style={{ fontSize: '0.75rem', padding: '6px 8px', maxWidth: '180px', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                                        {formatAddress(ride.destinationAddress)}
                                      </td>
                                      <td style={{ fontSize: '0.75rem', padding: '6px 8px' }}>
                                        <span className="badge badge-success" style={{ fontSize: '0.6875rem' }}>{ride.vehicleType || '—'}</span>
                                      </td>
                                      <td style={{ fontSize: '0.75rem', padding: '6px 8px', textAlign: 'right', fontWeight: '600', color: '#10b981' }}>
                                        {formatEuro(ride.finalPrice ?? ride.price ?? 0)}
                                      </td>
                                    </tr>
                                  );
                                })}
                                {getDriverRides(driver.id).length === 0 && (
                                  <tr>
                                    <td colSpan={5} style={{ textAlign: 'center', padding: '16px', color: 'var(--text-secondary)', fontSize: '0.75rem' }}>
                                      Aucune course trouvée.
                                    </td>
                                  </tr>
                                )}
                              </tbody>
                            </table>
                          </div>
                        </td>
                      </tr>
                    )}
                  </React.Fragment>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
};
