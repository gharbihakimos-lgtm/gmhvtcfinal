import { useEffect, useMemo, useState } from 'react';
import { collection, doc, onSnapshot, query, Timestamp, where } from 'firebase/firestore';
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { ChevronLeft, ChevronRight, Car } from 'lucide-react';
import { db } from '../firebase';
import type { DriverInfo } from '../hooks/useRealtimeDrivers';
import { emptyTotals, formatReportingDay, reportingWeek, summarizeWeek } from '../weeklyRides';
import type { WeeklyRide } from '../weeklyRides';
import './WeeklyDashboard.css';

const euros = new Intl.NumberFormat('fr-FR', { style: 'currency', currency: 'EUR' });
const formatMoney = (value: number) => euros.format(value);

export function WeeklyDashboard({ drivers }: { drivers: DriverInfo[] }) {
  const [offset, setOffset] = useState(0);
  const [now, setNow] = useState(() => new Date());
  const [selected, setSelected] = useState<string | null>(null);
  const [rides, setRides] = useState<WeeklyRide[]>([]);
  const [loadedWeek, setLoadedWeek] = useState('');
  const [error, setError] = useState('');
  const [defaultRate, setDefaultRate] = useState(0.2);
  const week = useMemo(() => reportingWeek(now, offset), [now, offset]);
  const weekKey = week.start.toISOString();

  useEffect(() => {
    const timer = window.setInterval(() => setNow(new Date()), 60_000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => onSnapshot(doc(db, 'config', 'pricing'), snapshot => {
    const rate = Number(snapshot.data()?.commission ?? 20) / 100;
    if (Number.isFinite(rate) && rate >= 0 && rate <= 1) setDefaultRate(rate);
  }, () => {}), []);

  useEffect(() => {
    const range = reportingWeek(new Date(weekKey), 0);
    const ridesQuery = query(collection(db, 'rides'),
      where('completedAt', '>=', Timestamp.fromDate(range.start)),
      where('completedAt', '<', Timestamp.fromDate(range.end)));
    return onSnapshot(ridesQuery, snapshot => {
      setRides(snapshot.docs.filter(item => item.data().status === 'completed')
        .map(item => item.data() as WeeklyRide));
      setError('');
      setLoadedWeek(weekKey);
    }, () => {
      setError('Impossible de charger les courses de cette semaine.');
      setLoadedWeek(weekKey);
    });
  }, [weekKey]);

  const summary = useMemo(() => summarizeWeek(rides, week, defaultRate), [rides, week, defaultRate]);
  const driverRows = useMemo(() => {
    const rows = new Map<string, { id: string; name: string; totals: ReturnType<typeof emptyTotals> }>();
    for (const driver of drivers) {
      const name = [driver.firstName, driver.lastName].filter(Boolean).join(' ') || driver.email || 'Chauffeur';
      rows.set(driver.id, { id: driver.id, name, totals: summary.drivers[driver.id] ?? emptyTotals() });
    }
    for (const [id, totals] of Object.entries(summary.drivers)) {
      if (!rows.has(id)) rows.set(id, { id, name: totals.name, totals });
    }
    return [...rows.values()].sort((a, b) => b.totals.revenue - a.totals.revenue || a.name.localeCompare(b.name, 'fr'));
  }, [drivers, summary]);

  const visibleRides = selected ? rides.filter(ride => ride.driverId === selected) : rides;
  const visible = selected ? summarizeWeek(visibleRides, week, defaultRate) : summary;
  const settlementTotals = visibleRides.reduce((result, ride) => {
    const date = ride.completedAt?.toDate?.();
    if (!date || date < week.start || date >= week.end) return result;
    const settlement = ride.paymentSettlement;
    if (ride.vehicleType === 'Bonus Quête') return result;
    if (settlement?.status === 'transferred') result.transferred += (settlement.commission ?? 0) / 100;
    else if (settlement?.status === 'cash_commission_due') result.cashDue += (settlement.commission ?? 0) / 100;
    else if (settlement?.status === 'cash_recorded') result.cashRecorded += (settlement.commission ?? 0) / 100;
    else result.pending++;
    return result;
  }, { transferred: 0, cashDue: 0, cashRecorded: 0, pending: 0 });
  const chart = visible.daily.map((day, i) => ({ ...day, day: formatReportingDay(week.days[i]) }));
  const selectedName = driverRows.find(driver => driver.id === selected)?.name;
  const dateLabel = (date: Date) => new Intl.DateTimeFormat('fr-FR', {
    timeZone: 'Europe/Paris', day: 'numeric', month: 'short', year: 'numeric',
  }).format(date);
  const ready = loadedWeek === weekKey;

  return <section className="weekly-dashboard">
    <div className="weekly-heading">
      <div>
        <h2>Activité hebdomadaire</h2>
        <p>Du lundi 04 h au lundi 04 h · Heure de Paris</p>
      </div>
      <div className="weekly-navigation">
        <button aria-label="Semaine précédente" onClick={() => setOffset(value => value - 1)}><ChevronLeft size={18} /></button>
        <strong>{dateLabel(week.start)} – {dateLabel(week.end)}</strong>
        <button aria-label="Semaine suivante" disabled={offset === 0} onClick={() => setOffset(value => Math.min(0, value + 1))}><ChevronRight size={18} /></button>
      </div>
    </div>
    {!ready ? <p>Chargement de la semaine…</p> : error ? <p role="alert">{error}</p> : <>
      <div className="glass-panel weekly-chart">
        <div className="weekly-chart-heading">
          <div>
            <label htmlFor="weekly-driver">Afficher</label>
            <select id="weekly-driver" value={selected ?? ''} onChange={event => setSelected(event.target.value || null)}>
              <option value="">Tous les chauffeurs</option>
              {driverRows.map(driver => <option key={driver.id} value={driver.id}>{driver.name}</option>)}
            </select>
          </div>
          <div className="weekly-total">
            <span>Chiffre d’affaires {selectedName ? 'du chauffeur' : 'total'}</span>
            <strong>{formatMoney(visible.total.revenue)}</strong>
          </div>
        </div>
        <div className="weekly-chart-body" aria-label="Chiffre d’affaires par jour de la semaine">
          <ResponsiveContainer width="100%" height="100%">
            <BarChart data={chart} margin={{ top: 12, right: 12, left: 4, bottom: 8 }}>
              <CartesianGrid vertical={false} stroke="rgba(148,163,184,0.18)" strokeDasharray="3 4" />
              <XAxis dataKey="day" tick={{ fontSize: 12, fill: 'var(--text-secondary)' }} />
              <YAxis tick={{ fontSize: 11, fill: 'var(--text-secondary)' }} tickFormatter={value => `${value} €`} width={66} />
              <Tooltip formatter={value => formatMoney(Number(value))} labelStyle={{ color: '#334155' }} />
              <Bar dataKey="revenue" name="Chiffre d’affaires" fill="#398cf5" radius={[5, 5, 0, 0]} maxBarSize={64} />
            </BarChart>
          </ResponsiveContainer>
        </div>
        <div className="weekly-metrics">
          <div><span>Courses terminées</span><strong>{visible.total.rides}</strong></div>
          <div><span>Commission calculée</span><strong>{formatMoney(visible.total.commission)}</strong></div>
          <div><span>Part chauffeur</span><strong>{formatMoney(visible.total.payout)}</strong></div>
          {visible.total.questBonuses > 0 && (
            <div><span>Bonus quêtes</span><strong>{formatMoney(visible.total.questBonuses)}</strong></div>
          )}
        </div>
        <div className="weekly-metrics">
          <div><span>Commission sur courses transférées</span><strong>{formatMoney(settlementTotals.transferred)}</strong></div>
          <div><span>Commission espèces à récupérer</span><strong>{formatMoney(settlementTotals.cashDue)}</strong></div>
          <div><span>Espèces reçues et saisies</span><strong>{formatMoney(settlementTotals.cashRecorded)}</strong></div>
          <div><span>Courses à vérifier ou régler</span><strong>{settlementTotals.pending}</strong></div>
        </div>
        <p className="weekly-note">Un transfert au chauffeur ne confirme pas un versement sur le compte bancaire de GMH VTC.</p>
        <p className="weekly-note">Calcul selon la date de fin de course. Les montants sans commission enregistrée utilisent le taux actuel.</p>
      </div>
      <div className="weekly-drivers-heading">
        <h3>Chauffeurs</h3><span>{driverRows.length} au total</span>
      </div>
      {driverRows.length === 0 ? <p>Aucun chauffeur enregistré.</p> :
        <div className="weekly-driver-grid">
          {driverRows.map(driver => <button key={driver.id} type="button"
            className={`weekly-driver-card ${selected === driver.id ? 'is-selected' : ''}`}
            aria-pressed={selected === driver.id}
            onClick={() => setSelected(value => value === driver.id ? null : driver.id)}>
            <span className="weekly-driver-name"><Car size={18} /> {driver.name}</span>
            <strong>{formatMoney(driver.totals.revenue)}</strong>
            <span>{driver.totals.rides} course{driver.totals.rides !== 1 ? 's' : ''}</span>
            <span>Part chauffeur · {formatMoney(driver.totals.payout)}</span>
            <span>Commission · {formatMoney(driver.totals.commission)}</span>
          </button>)}
        </div>}
    </>}
  </section>;
}
