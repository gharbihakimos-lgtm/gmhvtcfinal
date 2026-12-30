import React, { useEffect, useState } from 'react';
import { collection, onSnapshot, query, limit, where, Timestamp } from 'firebase/firestore';
import { db } from '../firebase';
import { BarChart3, Clock, TrendingUp } from 'lucide-react';
import { toDateSafe, getParisHour, parseMoney } from '../utils/firestoreDate';

export const DemandTrends: React.FC = () => {
  const [hourlyCounts, setHourlyCounts] = useState<number[]>(() => Array(24).fill(0));
  const [totalRides, setTotalRides] = useState(0);
  const [avgPrice, setAvgPrice] = useState(0);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    const sevenDaysAgo = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000);
    const q = query(
      collection(db, 'rides'),
      where('createdAt', '>=', Timestamp.fromDate(sevenDaysAgo)),
      limit(500),
    );
    return onSnapshot(
      q,
      (snapshot) => {
        const counts = Array(24).fill(0);
        let total = 0;
        let sumPrice = 0;
        let pricedCount = 0;
        snapshot.docs.forEach((docSnap) => {
          const data = docSnap.data();
          const dt = toDateSafe(data.createdAt);
          if (dt) {
            counts[getParisHour(dt)] += 1;
            total += 1;
          }
          const price = parseMoney(data.finalPrice ?? data.price ?? 0);
          if (Number.isFinite(price) && price > 0) {
            sumPrice += price;
            pricedCount += 1;
          }
        });
        setHourlyCounts(counts);
        setTotalRides(total);
        setAvgPrice(pricedCount > 0 ? sumPrice / pricedCount : 0);
        setLoading(false);
      },
      () => setLoading(false),
    );
  }, []);

  const currentHour = getParisHour(new Date());
  const maxCount = Math.max(1, ...hourlyCounts);
  let peakHour = 0;
  for (let i = 1; i < 24; i += 1) {
    if (hourlyCounts[i] > hourlyCounts[peakHour]) peakHour = i;
  }

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: '20px' }}>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '12px' }}>
        <div>
          <h3 style={{ fontSize: '1.35rem', fontWeight: 700, margin: 0 }}>Tendances de la demande</h3>
          <p style={{ color: 'var(--text-secondary)', fontSize: '0.88rem', margin: '4px 0 0' }}>
            Répartition horaire réelle basée sur les {totalRides} courses des 7 derniers jours.
          </p>
        </div>
      </div>

      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(180px, 1fr))', gap: '16px' }}>
        <div className="glass-panel" style={{ padding: '18px', borderRadius: '14px' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', color: 'var(--text-secondary)', fontSize: '0.85rem' }}>
            <BarChart3 size={16} /> Courses analysées
          </div>
          <div style={{ fontSize: '1.6rem', fontWeight: 800, marginTop: '6px' }}>{totalRides}</div>
        </div>
        <div className="glass-panel" style={{ padding: '18px', borderRadius: '14px' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', color: 'var(--text-secondary)', fontSize: '0.85rem' }}>
            <Clock size={16} /> Heure de pointe
          </div>
          <div style={{ fontSize: '1.6rem', fontWeight: 800, marginTop: '6px', color: 'var(--primary-color)' }}>
            {peakHour}h00 ({hourlyCounts[peakHour]})
          </div>
        </div>
        <div className="glass-panel" style={{ padding: '18px', borderRadius: '14px' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: '8px', color: 'var(--text-secondary)', fontSize: '0.85rem' }}>
            <TrendingUp size={16} /> Panier moyen
          </div>
          <div style={{ fontSize: '1.6rem', fontWeight: 800, marginTop: '6px' }}>
            {avgPrice.toFixed(2)} €
          </div>
        </div>
      </div>

      <div className="glass-panel" style={{ padding: '24px', borderRadius: '16px' }}>
        <h4 style={{ margin: '0 0 16px', fontSize: '1rem' }}>Demande par heure (0h – 23h)</h4>
        {loading ? (
          <p style={{ color: 'var(--text-secondary)' }}>Chargement des données...</p>
        ) : (
          <div style={{ display: 'flex', alignItems: 'flex-end', gap: '6px', height: '220px', paddingTop: '16px' }}>
            {hourlyCounts.map((count, hour) => {
              const heightPct = count === 0 ? 4 : Math.max(8, (count / maxCount) * 100);
              const isCurrent = hour === currentHour;
              const isPeak = count > 0 && hour === peakHour;
              return (
                <div
                  key={hour}
                  title={`${hour}h : ${count} course(s)`}
                  style={{
                    flex: 1,
                    display: 'flex',
                    flexDirection: 'column',
                    alignItems: 'center',
                    height: '100%',
                    justifyContent: 'flex-end',
                    gap: '6px',
                  }}
                >
                  <span style={{ fontSize: '0.68rem', color: 'var(--text-secondary)' }}>
                    {count > 0 ? count : ''}
                  </span>
                  <div
                    style={{
                      width: '100%',
                      height: `${heightPct}%`,
                      borderRadius: '6px 6px 2px 2px',
                      background: isCurrent
                        ? '#f59e0b'
                        : isPeak
                          ? 'var(--primary-color)'
                          : 'rgba(148, 163, 184, 0.45)',
                      transition: 'height 0.3s ease',
                    }}
                  />
                  <span style={{
                    fontSize: '0.68rem',
                    fontWeight: isCurrent ? 800 : 500,
                    color: isCurrent ? '#f59e0b' : 'var(--text-secondary)',
                  }}>
                    {hour % 2 === 0 ? `${hour}h` : ''}
                  </span>
                </div>
              );
            })}
          </div>
        )}
        <div style={{ display: 'flex', gap: '18px', marginTop: '16px', fontSize: '0.82rem', color: 'var(--text-secondary)' }}>
          <span><strong style={{ color: '#f59e0b' }}>●</strong> Heure actuelle ({currentHour}h)</span>
          <span><strong style={{ color: 'var(--primary-color)' }}>●</strong> Heure de pointe</span>
        </div>
      </div>
    </div>
  );
};
