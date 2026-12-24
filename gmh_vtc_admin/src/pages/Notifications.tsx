import React, { useCallback, useEffect, useState } from 'react';
import { Send, BellRing } from 'lucide-react';
import { collection, getDocs, limit, onSnapshot, orderBy, query } from 'firebase/firestore';
import { db } from '../firebase';
import { useToast } from '../context/ToastContext';
import {
  adminSendPushNotification,
  formatAdminCallableError,
  type AdminUserType,
  type PushTarget,
} from '../utils/adminUsersApi';
import { toDateSafe, type TimestampLike } from '../utils/firestoreDate';

interface Campaign {
  id: string;
  title: string;
  message: string;
  target: string;
  zone?: string;
  status: string;
  category?: string;
  accountType?: 'client' | 'driver';
  sentCount?: number;
  failureCount?: number;
  totalTokens?: number;
  cleanedTokens?: number;
  sentBy?: string;
  timestamp?: TimestampLike | null;
}

interface RecipientOption {
  id: string;
  label: string;
  hasToken: boolean;
}

export const Notifications: React.FC = () => {
  const { showToast } = useToast();
  const [title, setTitle] = useState('');
  const [message, setMessage] = useState('');
  const [target, setTarget] = useState<PushTarget>('all');
  const [zone, setZone] = useState('');
  const [saveToInbox, setSaveToInbox] = useState(true);
  const [targetUserType, setTargetUserType] = useState<AdminUserType>('client');
  const [targetUserId, setTargetUserId] = useState('');
  const [recipientSearch, setRecipientSearch] = useState('');
  const [recipients, setRecipients] = useState<RecipientOption[]>([]);
  const [sending, setSending] = useState(false);
  const [feedback, setFeedback] = useState<{ type: 'ok' | 'err'; text: string } | null>(null);
  const [history, setHistory] = useState<Campaign[]>([]);
  const [loadingHistory, setLoadingHistory] = useState(true);

  const subscribeHistory = useCallback(() => {
    setLoadingHistory(true);
    const q = query(collection(db, 'notifications'), orderBy('timestamp', 'desc'), limit(50));
    return onSnapshot(q, (snap) => {
      setHistory(
        snap.docs.map((d) => ({
          id: d.id,
          title: d.data().title || '',
          message: d.data().message || '',
          target: d.data().target || 'all',
          zone: d.data().zone || '',
          status: d.data().status || 'sent',
          category: d.data().category,
          accountType: d.data().accountType,
          sentCount: d.data().sentCount,
          failureCount: d.data().failureCount,
          totalTokens: d.data().totalTokens,
          cleanedTokens: d.data().cleanedTokens,
          sentBy: d.data().sentBy,
          timestamp: d.data().timestamp || null,
        }))
      );
      setLoadingHistory(false);
    }, (err) => {
      console.error('Error loading notification history:', err);
      setHistory([]);
      setLoadingHistory(false);
    });
  }, []);

  const fetchRecipients = useCallback(async (userType: AdminUserType) => {
    try {
      const col = userType === 'driver' ? 'drivers' : 'users';
      const snap = await getDocs(collection(db, col));
      const list: RecipientOption[] = snap.docs.map((d) => {
        const data = d.data();
        const name = `${data.firstName || ''} ${data.lastName || ''}`.trim();
        const email = data.email || '';
        const hasToken = Boolean(data.fcmToken || (Array.isArray(data.fcmTokens) && data.fcmTokens.length));
        return {
          id: d.id,
          label: `${name || email || d.id.slice(0, 8)}${email && name ? ` (${email})` : ''}${hasToken ? '' : ' — sans token FCM'}`,
          hasToken,
        };
      });
      list.sort((a, b) => a.label.localeCompare(b.label, 'fr'));
      setRecipients(list);
    } catch {
      setRecipients([]);
    }
  }, []);

  useEffect(() => {
    let unsubscribe: (() => void) | undefined;
    let active = true;
    void Promise.resolve().then(() => {
      if (active) unsubscribe = subscribeHistory();
    });
    return () => { active = false; unsubscribe?.(); };
  }, [subscribeHistory]);

  useEffect(() => {
    if (target !== 'user') return;
    let active = true;
    void Promise.resolve().then(() => {
      if (active) void fetchRecipients(targetUserType);
    });
    return () => { active = false; };
  }, [target, targetUserType, fetchRecipients]);

  const handleSend = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!title.trim() || !message.trim()) return;
    if (target === 'user' && !targetUserId.trim()) {
      setFeedback({ type: 'err', text: 'Sélectionnez un destinataire.' });
      return;
    }

    setSending(true);
    setFeedback(null);
    try {
      const res = await adminSendPushNotification({
        title: title.trim(),
        message: message.trim(),
        target,
        saveToInbox,
        ...(target !== 'user' && zone.trim() ? { zone: zone.trim() } : {}),
        ...(target === 'user' ? { targetUserId: targetUserId.trim(), targetUserType } : {}),
      });
      const cleanupNote = res.cleanedTokens ? ` · ${res.cleanedTokens} token(s) obsolète(s) nettoyé(s)` : '';
      if (res.status === 'no_tokens') {
        const txt = 'Campagne enregistrée, mais aucun appareil avec token FCM actif n’a été trouvé pour cette cible.';
        setFeedback({ type: 'ok', text: txt });
        showToast(txt, 'info');
      } else {
        const txt = `Notification envoyée : ${res.sentCount}/${res.totalTokens} appareil(s) (${res.failureCount} échec(s))${cleanupNote}.`;
        const isOk = !(res.failureCount > 0 && res.sentCount === 0);
        setFeedback({ type: isOk ? 'ok' : 'err', text: txt });
        showToast(txt, isOk ? 'success' : 'error');
      }
      setTitle('');
      setMessage('');
      setTargetUserId('');
    } catch (err) {
      const msg = formatAdminCallableError(err);
      setFeedback({ type: 'err', text: msg });
      showToast(msg, 'error');
    } finally {
      setSending(false);
    }
  };

  const targetLabel = (t: string) => {
    switch (t) {
      case 'drivers': return 'Chauffeurs';
      case 'approved_drivers': return 'Chauffeurs validés';
      case 'pending_drivers': return 'Chauffeurs en attente';
      case 'clients': return 'Clients';
      case 'user': return 'Individuel';
      default: return 'Tous';
    }
  };

  const searchLower = recipientSearch.trim().toLowerCase();
  const visibleRecipients = recipients.filter(
    (r) => !searchLower || r.label.toLowerCase().includes(searchLower) || r.id.toLowerCase().includes(searchLower)
  );

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: '24px' }}>
      <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
        <BellRing size={24} color="var(--primary-color)" />
        <h3 style={{ fontSize: '1.25rem', fontWeight: '500' }}>Centre de Notifications Push (FCM)</h3>
      </div>

      <div className="dashboard-grid-2" style={{ display: 'grid', gridTemplateColumns: 'minmax(320px, 460px) 1fr', gap: '20px', alignItems: 'start' }}>
        <div className="glass-panel" style={{ padding: '24px' }}>
          <p style={{ color: 'var(--text-secondary)', marginBottom: '20px', fontSize: '0.9rem' }}>
            Envoi réel via Firebase Cloud Messaging (canal haute priorité Android + APNs) avec nettoyage automatique des tokens expirés.
          </p>

          {feedback && (
            <div
              style={{
                padding: '10px 12px',
                borderRadius: '8px',
                marginBottom: '16px',
                fontSize: '0.85rem',
                background: feedback.type === 'ok' ? 'rgba(16,185,129,0.15)' : 'rgba(239,68,68,0.15)',
                border: `1px solid ${feedback.type === 'ok' ? 'var(--success-color)' : 'var(--error-color)'}`,
                color: feedback.type === 'ok' ? '#6ee7b7' : '#fca5a5',
              }}
            >
              {feedback.text}
            </div>
          )}

          <form onSubmit={handleSend} style={{ display: 'flex', flexDirection: 'column', gap: '16px' }}>
            <div>
              <label style={{ display: 'block', marginBottom: '6px', color: 'var(--text-secondary)', fontSize: '0.85rem' }}>Cible</label>
              <select
                className="input-field"
                value={target}
                onChange={(e) => setTarget(e.target.value as PushTarget)}
              >
                <option value="all">Tous les utilisateurs</option>
                <option value="drivers">Tous les chauffeurs</option>
                <option value="approved_drivers">Chauffeurs validés uniquement</option>
                <option value="pending_drivers">Chauffeurs en attente uniquement</option>
                <option value="clients">Clients uniquement</option>
                <option value="user">Utilisateur précis (recherche)</option>
              </select>
            </div>

            {target !== 'user' && (
              <div>
                <label style={{ display: 'block', marginBottom: '6px', color: 'var(--text-secondary)', fontSize: '0.85rem' }}>
                  Filtrer par ville / zone (optionnel)
                </label>
                <input
                  type="text"
                  className="input-field"
                  placeholder="Ex: Rennes, Saint-Malo..."
                  value={zone}
                  onChange={(e) => setZone(e.target.value)}
                />
              </div>
            )}

            {target === 'user' && (
              <div style={{ display: 'flex', flexDirection: 'column', gap: '10px' }}>
                <div style={{ display: 'grid', gridTemplateColumns: '140px 1fr', gap: '10px' }}>
                  <select
                    className="input-field"
                    value={targetUserType}
                    onChange={(e) => {
                      setTargetUserType(e.target.value as AdminUserType);
                      setTargetUserId('');
                    }}
                  >
                    <option value="client">Client</option>
                    <option value="driver">Chauffeur</option>
                  </select>
                  <input
                    className="input-field"
                    placeholder="Rechercher nom, e-mail..."
                    value={recipientSearch}
                    onChange={(e) => setRecipientSearch(e.target.value)}
                  />
                </div>
                <select
                  className="input-field"
                  value={targetUserId}
                  onChange={(e) => setTargetUserId(e.target.value)}
                  required
                >
                  <option value="">Sélectionner un destinataire ({visibleRecipients.length})...</option>
                  {visibleRecipients.map((r) => (
                    <option key={r.id} value={r.id}>{r.label}</option>
                  ))}
                </select>
              </div>
            )}

            <div>
              <label style={{ display: 'block', marginBottom: '6px', color: 'var(--text-secondary)', fontSize: '0.85rem' }}>Titre</label>
              <input
                type="text"
                className="input-field"
                placeholder="Ex: Bonus week-end, Mise à jour..."
                value={title}
                onChange={(e) => setTitle(e.target.value)}
                required
              />
            </div>

            <div>
              <label style={{ display: 'block', marginBottom: '6px', color: 'var(--text-secondary)', fontSize: '0.85rem' }}>Message</label>
              <textarea
                className="input-field"
                rows={4}
                placeholder="Votre message ici..."
                value={message}
                onChange={(e) => setMessage(e.target.value)}
                required
              />
            </div>

            <label style={{ display: 'flex', alignItems: 'center', gap: '8px', fontSize: '0.85rem', cursor: 'pointer' }}>
              <input
                type="checkbox"
                checked={saveToInbox}
                onChange={(e) => setSaveToInbox(e.target.checked)}
              />
              <span>Enregistrer aussi dans la messagerie interne de l'app</span>
            </label>

            <button type="submit" className="btn btn-primary" style={{ alignSelf: 'flex-start' }} disabled={sending}>
              <Send size={16} />
              {sending ? 'Envoi en cours...' : 'Envoyer la notification'}
            </button>
          </form>
        </div>

        <div className="glass-panel" style={{ padding: '24px' }}>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '16px' }}>
            <h4 style={{ fontSize: '1.05rem', fontWeight: 500 }}>Activité récente et inscriptions</h4>
          </div>
          {loadingHistory ? (
            <p style={{ color: 'var(--text-secondary)' }}>Chargement...</p>
          ) : history.length === 0 ? (
            <p style={{ color: 'var(--text-secondary)' }}>Aucune campagne enregistrée.</p>
          ) : (
            <div style={{ display: 'flex', flexDirection: 'column', gap: '12px', maxHeight: '520px', overflowY: 'auto' }}>
              {history.map((item) => (
                <div key={item.id} style={{ background: 'rgba(0,0,0,0.2)', border: '1px solid var(--border-color)', borderRadius: '10px', padding: '14px' }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '8px', flexWrap: 'wrap', marginBottom: '6px' }}>
                    <strong>{item.title}</strong>
                    <div style={{ display: 'flex', gap: '6px', flexWrap: 'wrap' }}>
                      <span className="badge badge-info">
                        {item.category === 'registration'
                          ? `Inscription ${item.accountType === 'driver' ? 'chauffeur' : 'client'}`
                          : `${targetLabel(item.target)}${item.zone ? ` · ${item.zone}` : ''}`}
                      </span>
                      <span className={`badge ${item.status === 'sent' ? 'badge-success' : item.status === 'failed' ? 'badge-error' : 'badge-warning'}`}>
                        {item.status === 'no_tokens'
                          ? '0 appareil'
                          : typeof item.sentCount === 'number'
                            ? `${item.sentCount}/${item.totalTokens ?? item.sentCount} OK`
                            : item.status}
                      </span>
                    </div>
                  </div>
                  <p style={{ fontSize: '0.88rem', color: 'var(--text-primary)', marginBottom: '6px' }}>{item.message}</p>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>
                    {toDateSafe(item.timestamp)?.toLocaleString('fr-FR') || '—'}
                    {item.sentBy ? ` · par ${item.sentBy}` : ''}
                    {item.cleanedTokens ? ` · ${item.cleanedTokens} token(s) nettoyé(s)` : ''}
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>
    </div>
  );
};
