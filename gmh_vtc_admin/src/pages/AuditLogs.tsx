import React, { useCallback, useEffect, useState } from 'react';
import { collection, getDocs, limit, orderBy, query } from 'firebase/firestore';
import { db } from '../firebase';
import { History, Download, Search, RefreshCw } from 'lucide-react';
import { downloadCsv } from '../utils/exportCsv';
import { toDateSafe, type TimestampLike } from '../utils/firestoreDate';

interface AuditEntry {
  id: string;
  action: string;
  targetType: string;
  targetId: string;
  adminEmail: string;
  details: Record<string, unknown>;
  createdAt?: TimestampLike | null;
}

export const AuditLogs: React.FC = () => {
  const [logs, setLogs] = useState<AuditEntry[]>([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');

  const fetchLogs = useCallback(async () => {
    setLoading(true);
    try {
      const q = query(collection(db, 'audit_logs'), orderBy('createdAt', 'desc'), limit(200));
      const snap = await getDocs(q);
      setLogs(
        snap.docs.map((d) => ({
          id: d.id,
          action: d.data().action || '',
          targetType: d.data().targetType || '',
          targetId: d.data().targetId || '',
          adminEmail: d.data().adminEmail || '',
          details: d.data().details || {},
          createdAt: d.data().createdAt || null,
        }))
      );
    } catch (err) {
      console.error('Error loading audit logs:', err);
      setLogs([]);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    let active = true;
    void Promise.resolve().then(() => {
      if (active) void fetchLogs();
    });
    return () => { active = false; };
  }, [fetchLogs]);

  const term = search.toLowerCase();
  const filtered = logs.filter(
    (entry) =>
      entry.action.toLowerCase().includes(term) ||
      entry.targetType.toLowerCase().includes(term) ||
      entry.targetId.toLowerCase().includes(term) ||
      entry.adminEmail.toLowerCase().includes(term) ||
      JSON.stringify(entry.details).toLowerCase().includes(term)
  );

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '20px', gap: '12px', flexWrap: 'wrap' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
          <History size={22} color="var(--primary-color)" />
          <h3 style={{ fontSize: '1.25rem', fontWeight: '500' }}>Journal d'audit ({logs.length})</h3>
        </div>
        <div style={{ display: 'flex', gap: '10px', flexWrap: 'wrap' }}>
          <div style={{ display: 'flex', alignItems: 'center', background: 'rgba(15, 23, 42, 0.6)', border: '1px solid var(--border-color)', borderRadius: '8px', padding: '0 12px', width: '260px' }}>
            <Search size={16} color="var(--text-secondary)" />
            <input
              type="text"
              placeholder="Filtrer les actions..."
              style={{ background: 'transparent', border: 'none', color: 'var(--text-primary)', padding: '9px', width: '100%', outline: 'none' }}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
          <button className="btn btn-outline" onClick={() => void fetchLogs()}>
            <RefreshCw size={15} /> Actualiser
          </button>
          <button
            className="btn btn-outline"
            onClick={() =>
              downloadCsv(
                'journal-audit-gmh-vtc.csv',
                ['Date', 'Admin', 'Action', 'Type', 'Cible', 'Détails'],
                filtered.map((l) => [
                  l.createdAt ? toDateSafe(l.createdAt)?.toLocaleString('fr-FR') || '' : '',
                  l.adminEmail,
                  l.action,
                  l.targetType,
                  l.targetId,
                  JSON.stringify(l.details),
                ])
              )
            }
          >
            <Download size={16} /> Export CSV
          </button>
        </div>
      </div>

      <div className="glass-panel table-container">
        {loading ? (
          <div style={{ padding: '40px', textAlign: 'center', color: 'var(--text-secondary)' }}>Chargement du journal...</div>
        ) : (
          <table>
            <thead>
              <tr>
                <th>Date</th>
                <th>Administrateur</th>
                <th>Action</th>
                <th>Cible</th>
                <th>Détails</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map((entry) => (
                <tr key={entry.id}>
                  <td style={{ whiteSpace: 'nowrap' }}>
                    {toDateSafe(entry.createdAt)?.toLocaleString('fr-FR') || '—'}
                  </td>
                  <td>{entry.adminEmail || '—'}</td>
                  <td><span className="badge badge-info">{entry.action}</span></td>
                  <td style={{ fontFamily: 'monospace', fontSize: '0.8rem' }}>
                    {entry.targetType}: {entry.targetId.slice(0, 12)}
                  </td>
                  <td style={{ maxWidth: '320px', fontSize: '0.8rem', color: 'var(--text-secondary)', wordBreak: 'break-word' }}>
                    {Object.keys(entry.details).length ? JSON.stringify(entry.details) : '—'}
                  </td>
                </tr>
              ))}
              {filtered.length === 0 && (
                <tr>
                  <td colSpan={5} style={{ textAlign: 'center', padding: '24px', color: 'var(--text-secondary)' }}>
                    Aucune action enregistrée.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        )}
      </div>
    </div>
  );
};
