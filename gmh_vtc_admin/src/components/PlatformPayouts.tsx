import { useEffect, useState } from 'react';
import { getFunctions, httpsCallable } from 'firebase/functions';
import { formatAdminCallableError } from '../utils/adminUsersApi';

type Money = { amount: number; currency: string };
type Payout = Money & { id: string; status: string; arrivalDate: number };
type PlatformData = { live: boolean; available: Money[]; pending: Money[]; payouts: Payout[] };

function money(value: Money) {
  return new Intl.NumberFormat('fr-FR', { style: 'currency', currency: value.currency.toUpperCase() })
    .format(value.amount / 100);
}

const labels: Record<string, string> = {
  paid: 'Payé selon Stripe', pending: 'En attente', in_transit: 'En transit',
  failed: 'Échec', canceled: 'Annulé',
};

async function fetchPlatform() {
  const call = httpsCallable<object, PlatformData>(getFunctions(undefined, 'europe-west1'), 'getPlatformPayouts');
  return (await call({})).data;
}

export function PlatformPayouts() {
  const [data, setData] = useState<PlatformData | null>(null);
  const [errorMsg, setErrorMsg] = useState('');
  const [loading, setLoading] = useState(true);
  const refresh = async () => {
    try {
      setData(await fetchPlatform());
      setErrorMsg('');
    } catch (err) {
      setErrorMsg(formatAdminCallableError(err));
    } finally {
      setLoading(false);
    }
  };
  useEffect(() => {
    let active = true;
    void fetchPlatform()
      .then(result => { if (active) { setData(result); setErrorMsg(''); } })
      .catch(err => { if (active) setErrorMsg(formatAdminCallableError(err)); })
      .finally(() => { if (active) setLoading(false); });
    return () => { active = false; };
  }, []);

  return <section className="glass-panel" style={{ padding: 20, marginBottom: 24 }}>
    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12 }}>
      <h3>Solde et versements Stripe</h3>
      <button className="btn" disabled={loading} onClick={() => { setLoading(true); void refresh(); }}>Actualiser</button>
    </div>
    {loading ? <p>Chargement…</p> : errorMsg ? (
      <p role="alert" style={{ color: '#fca5a5', marginTop: 8 }}>
        Données Stripe indisponibles : {errorMsg}
      </p>
    ) : data && <>
      <p>{data.live ? 'Mode réel' : 'Mode test'}</p>
      <p>Disponible sur Stripe · {data.available.map(money).join(' · ') || '0 €'}</p>
      <p>En attente sur Stripe · {data.pending.map(money).join(' · ') || '0 €'}</p>
      <h4>Derniers versements bancaires</h4>
      {data.payouts.length === 0 ? <p>Aucun versement trouvé.</p> :
        <ul>{data.payouts.map(payout => <li key={payout.id}>
          {money(payout)} · {labels[payout.status] || payout.status} · arrivée prévue{' '}
          {new Date(payout.arrivalDate * 1000).toLocaleDateString('fr-FR', { timeZone: 'Europe/Paris' })}
        </li>)}</ul>}
      <p style={{ color: 'var(--text-secondary)', fontSize: '.85rem' }}>
        Ces soldes comprennent l’ensemble des opérations Stripe. Un versement peut regrouper plusieurs courses.
      </p>
    </>}
  </section>;
}
