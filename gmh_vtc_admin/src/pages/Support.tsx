import React, { useCallback, useEffect, useState } from 'react';
import { collection, getDocs, doc, updateDoc, getDoc } from 'firebase/firestore';
import { db } from '../firebase';
import { Inbox, CheckCircle, Clock, Send, Phone, Mail, RotateCcw, Bell } from 'lucide-react';
import { adminSendPushNotification, logAdminAudit } from '../utils/adminUsersApi';
import { toDateSafe, type TimestampLike } from '../utils/firestoreDate';

interface Reply {
  sender: string;
  message: string;
  timestamp: TimestampLike | Date | string | number | null;
}

interface UserInfo {
  firstName?: string;
  lastName?: string;
  email?: string;
  phone?: string;
}

interface Ticket {
  id: string;
  source: 'support' | 'support_tickets';
  userId: string;
  userType: 'driver' | 'client';
  subject: string;
  message: string;
  status: 'open' | 'resolved';
  rideId?: string;
  pickup?: string;
  dropoff?: string;
  createdMs: number;
  dateLabel: string;
  replies: Reply[];
  userInfo?: UserInfo;
}

export const Support: React.FC = () => {
  const [tickets, setTickets] = useState<Ticket[]>([]);
  const [loading, setLoading] = useState(true);
  const [filter, setFilter] = useState<'open' | 'resolved' | 'all'>('open');
  const [sourceFilter, setSourceFilter] = useState<'all' | 'support' | 'support_tickets'>('all');
  const [replyText, setReplyText] = useState<Record<string, string>>({});
  const [notifyOnReply, setNotifyOnReply] = useState(true);
  const [sendingKey, setSendingKey] = useState<string | null>(null);

  const fetchUserInfo = useCallback(async (userId: string, userType: 'driver' | 'client'): Promise<UserInfo | undefined> => {
    if (!userId || userId === 'Inconnu') return undefined;
    try {
      const collectionName = userType === 'driver' ? 'drivers' : 'users';
      const userDoc = await getDoc(doc(db, collectionName, userId));
      if (userDoc.exists()) {
        const uData = userDoc.data();
        return {
          firstName: uData.firstName,
          lastName: uData.lastName,
          email: uData.email,
          phone: uData.phone,
        };
      }
    } catch {
      // ignore missing user
    }
    return undefined;
  }, []);

  const fetchTickets = useCallback(async () => {
    setLoading(true);
    try {
      const [supportSnap, rideTicketsSnap] = await Promise.all([
        getDocs(collection(db, 'support')).catch(() => null),
        getDocs(collection(db, 'support_tickets')).catch(() => null),
      ]);

      const raw: Ticket[] = [];

      if (supportSnap) {
        for (const docSnap of supportSnap.docs) {
          const data = docSnap.data();
          const userType: 'driver' | 'client' = data.userType === 'driver' ? 'driver' : 'client';
          const dt = toDateSafe(data.timestamp) || toDateSafe(data.createdAt);
          raw.push({
            id: docSnap.id,
            source: 'support',
            userId: data.userId || 'Inconnu',
            userType,
            subject: data.subject || 'Sans objet',
            message: data.message || '',
            status: data.status === 'resolved' ? 'resolved' : 'open',
            createdMs: dt ? dt.getTime() : 0,
            dateLabel: dt ? dt.toLocaleString('fr-FR') : 'Date inconnue',
            replies: Array.isArray(data.replies) ? data.replies : [],
          });
        }
      }

      if (rideTicketsSnap) {
        for (const docSnap of rideTicketsSnap.docs) {
          const data = docSnap.data();
          const userType: 'driver' | 'client' = data.userRole === 'driver' ? 'driver' : 'client';
          const dt = toDateSafe(data.createdAt) || toDateSafe(data.timestamp);
          raw.push({
            id: docSnap.id,
            source: 'support_tickets',
            userId: data.userId || 'Inconnu',
            userType,
            subject: data.category ? `Signalement course : ${data.category}` : 'Signalement course',
            message: data.description || data.message || '',
            status: data.status === 'resolved' ? 'resolved' : 'open',
            rideId: data.rideId || '',
            pickup: data.pickup || '',
            dropoff: data.dropoff || '',
            createdMs: dt ? dt.getTime() : 0,
            dateLabel: dt ? dt.toLocaleString('fr-FR') : 'Date inconnue',
            replies: Array.isArray(data.replies) ? data.replies : [],
            userInfo: data.userName ? { firstName: data.userName } : undefined,
          });
        }
      }

      const enriched = await Promise.all(
        raw.map(async (ticket) => {
          const info = await fetchUserInfo(ticket.userId, ticket.userType);
          return info ? { ...ticket, userInfo: info } : ticket;
        })
      );

      enriched.sort((a, b) => b.createdMs - a.createdMs);
      setTickets(enriched);
    } catch (err) {
      console.error('Error fetching tickets:', err);
      setTickets([]);
    } finally {
      setLoading(false);
    }
  }, [fetchUserInfo]);

  useEffect(() => {
    let active = true;
    void Promise.resolve().then(() => {
      if (active) void fetchTickets();
    });
    return () => { active = false; };
  }, [fetchTickets]);

  const ticketKey = (t: Ticket) => `${t.source}:${t.id}`;

  const setTicketStatus = async (ticket: Ticket, status: 'open' | 'resolved') => {
    try {
      await updateDoc(doc(db, ticket.source, ticket.id), { status });
      await logAdminAudit(
        status === 'resolved' ? 'ticket_resolved' : 'ticket_reopened',
        ticket.source,
        ticket.id
      );
      setTickets((prev) =>
        prev.map((t) => (ticketKey(t) === ticketKey(ticket) ? { ...t, status } : t))
      );
    } catch (err) {
      console.error('Erreur mise à jour ticket:', err);
      alert('Impossible de mettre à jour le statut du ticket.');
    }
  };

  const sendReply = async (ticket: Ticket) => {
    const key = ticketKey(ticket);
    const text = replyText[key];
    if (!text || !text.trim()) return;

    const newReply: Reply = {
      sender: 'admin',
      message: text.trim(),
      timestamp: new Date(),
    };

    setSendingKey(key);
    try {
      const updatedReplies = [...ticket.replies, newReply];
      await updateDoc(doc(db, ticket.source, ticket.id), { replies: updatedReplies });
      await logAdminAudit('ticket_replied', ticket.source, ticket.id);

      if (notifyOnReply && ticket.userId && ticket.userId !== 'Inconnu') {
        await adminSendPushNotification({
          title: 'Réponse du support GMH VTC',
          message: text.trim().slice(0, 140),
          target: 'user',
          targetUserId: ticket.userId,
          targetUserType: ticket.userType,
        }).catch((err) => console.warn('Push reply skipped:', err));
      }

      setTickets((prev) =>
        prev.map((t) => (ticketKey(t) === key ? { ...t, replies: updatedReplies } : t))
      );
      setReplyText((prev) => ({ ...prev, [key]: '' }));
    } catch (err) {
      console.error("Erreur lors de l'envoi de la réponse:", err);
      alert("Impossible d'envoyer la réponse.");
    } finally {
      setSendingKey(null);
    }
  };

  const counts = {
    open: tickets.filter((t) => t.status === 'open').length,
    resolved: tickets.filter((t) => t.status === 'resolved').length,
    all: tickets.length,
  };

  const visibleTickets = tickets.filter((t) => {
    if (filter !== 'all' && t.status !== filter) return false;
    if (sourceFilter !== 'all' && t.source !== sourceFilter) return false;
    return true;
  });

  return (
    <div>
      <div style={{ marginBottom: '20px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '12px' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
          <Inbox size={24} color="var(--primary-color)" />
          <h3 style={{ fontSize: '1.25rem', fontWeight: '500' }}>Support et signalements de courses</h3>
        </div>
        <label style={{ display: 'inline-flex', alignItems: 'center', gap: '8px', fontSize: '0.85rem', color: 'var(--text-secondary)', cursor: 'pointer' }}>
          <input type="checkbox" checked={notifyOnReply} onChange={(e) => setNotifyOnReply(e.target.checked)} />
          <Bell size={14} /> Envoyer un push lors de ma réponse
        </label>
      </div>

      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '18px', gap: '12px', flexWrap: 'wrap' }}>
        <div className="tab-bar">
          <button className={`tab-btn ${filter === 'open' ? 'active' : ''}`} onClick={() => setFilter('open')}>
            Ouverts ({counts.open})
          </button>
          <button className={`tab-btn ${filter === 'resolved' ? 'active' : ''}`} onClick={() => setFilter('resolved')}>
            Résolus ({counts.resolved})
          </button>
          <button className={`tab-btn ${filter === 'all' ? 'active' : ''}`} onClick={() => setFilter('all')}>
            Tous ({counts.all})
          </button>
        </div>

        <select className="input-field" style={{ width: 'auto' }} value={sourceFilter} onChange={(e) => setSourceFilter(e.target.value as 'all' | 'support' | 'support_tickets')}>
          <option value="all">Toutes sources</option>
          <option value="support">Messages support</option>
          <option value="support_tickets">Signalements de courses</option>
        </select>
      </div>

      <div className="glass-panel" style={{ padding: '20px' }}>
        {loading ? (
          <div style={{ textAlign: 'center', color: 'var(--text-secondary)', padding: '32px' }}>Chargement...</div>
        ) : visibleTickets.length === 0 ? (
          <div style={{ textAlign: 'center', color: 'var(--text-secondary)', padding: '32px' }}>
            Aucun ticket pour ce filtre.
          </div>
        ) : (
          <div style={{ display: 'flex', flexDirection: 'column', gap: '16px' }}>
            {visibleTickets.map((ticket) => {
              const key = ticketKey(ticket);
              return (
                <div
                  key={key}
                  style={{
                    background: 'rgba(15, 23, 42, 0.45)',
                    border: '1px solid var(--border-color)',
                    borderRadius: '12px',
                    padding: '18px',
                    display: 'flex',
                    flexDirection: 'column',
                    gap: '12px',
                  }}
                >
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: '12px', flexWrap: 'wrap' }}>
                    <div>
                      <h4 style={{ fontSize: '1.05rem', fontWeight: '500', marginBottom: '6px', display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                        {ticket.subject}
                        <span className="badge badge-info" style={{ fontSize: '0.7rem' }}>
                          {ticket.source === 'support_tickets' ? 'Course' : 'Support'}
                        </span>
                      </h4>
                      <div style={{ fontSize: '0.84rem', color: 'var(--text-secondary)', display: 'flex', gap: '14px', flexWrap: 'wrap' }}>
                        <span>
                          De: {ticket.userInfo ? `${ticket.userInfo.firstName || ''} ${ticket.userInfo.lastName || ''}`.trim() : ticket.userId}{' '}
                          ({ticket.userType === 'driver' ? 'Chauffeur' : 'Client'})
                        </span>
                        {ticket.userInfo?.email && (
                          <a href={`mailto:${ticket.userInfo.email}`} style={{ color: 'var(--primary-color)', display: 'inline-flex', alignItems: 'center', gap: '4px', textDecoration: 'none' }}>
                            <Mail size={14} /> {ticket.userInfo.email}
                          </a>
                        )}
                        {ticket.userInfo?.phone && (
                          <a href={`tel:${ticket.userInfo.phone}`} style={{ color: 'var(--primary-color)', display: 'inline-flex', alignItems: 'center', gap: '4px', textDecoration: 'none' }}>
                            <Phone size={14} /> {ticket.userInfo.phone}
                          </a>
                        )}
                        <span>{ticket.dateLabel}</span>
                      </div>
                      {(ticket.rideId || ticket.pickup) && (
                        <div style={{ fontSize: '0.78rem', color: 'var(--text-secondary)', marginTop: '4px' }}>
                          {ticket.rideId && <span style={{ fontFamily: 'monospace' }}>Course: {ticket.rideId} · </span>}
                          {ticket.pickup && <span>{ticket.pickup} → {ticket.dropoff || '—'}</span>}
                        </div>
                      )}
                    </div>

                    <div style={{ display: 'flex', gap: '8px', alignItems: 'center' }}>
                      {ticket.status === 'open' ? (
                        <span className="badge badge-warning"><Clock size={13} /> Ouvert</span>
                      ) : (
                        <>
                          <span className="badge badge-success"><CheckCircle size={13} /> Résolu</span>
                          <button className="btn btn-outline" style={{ padding: '4px 10px', fontSize: '0.78rem' }} onClick={() => void setTicketStatus(ticket, 'open')}>
                            <RotateCcw size={13} /> Rouvrir
                          </button>
                        </>
                      )}
                    </div>
                  </div>

                  <div style={{ background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px', fontSize: '0.92rem', lineHeight: '1.5' }}>
                    {ticket.message || <em style={{ color: 'var(--text-secondary)' }}>Aucune description.</em>}
                  </div>

                  {ticket.replies.length > 0 && (
                    <div style={{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
                      {ticket.replies.map((reply, idx) => (
                        <div
                          key={idx}
                          style={{
                            background: reply.sender === 'admin' ? 'rgba(56, 189, 248, 0.1)' : 'rgba(0,0,0,0.12)',
                            padding: '10px 14px',
                            borderRadius: '8px',
                            marginLeft: reply.sender === 'admin' ? '24px' : '0',
                            marginRight: reply.sender === 'admin' ? '0' : '24px',
                            border: reply.sender === 'admin' ? '1px solid var(--primary-color)' : '1px solid var(--border-color)',
                          }}
                        >
                          <div style={{ fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: '4px', fontWeight: 'bold' }}>
                            {reply.sender === 'admin' ? 'Support GMH VTC (Admin)' : 'Utilisateur'}{' '}
                            <span style={{ fontWeight: 'normal', marginLeft: '6px' }}>
                              {toDateSafe(reply.timestamp)?.toLocaleString('fr-FR') || ''}
                            </span>
                          </div>
                          <div style={{ fontSize: '0.9rem' }}>{reply.message}</div>
                        </div>
                      ))}
                    </div>
                  )}

                  {ticket.status === 'open' && (
                    <div style={{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
                      <textarea
                        placeholder="Rédiger une réponse..."
                        className="input-field"
                        rows={3}
                        value={replyText[key] || ''}
                        onChange={(e) => setReplyText((prev) => ({ ...prev, [key]: e.target.value }))}
                      />
                      <div style={{ display: 'flex', justifyContent: 'flex-end', gap: '10px', flexWrap: 'wrap' }}>
                        <button
                          className="btn btn-primary"
                          onClick={() => void sendReply(ticket)}
                          disabled={!replyText[key]?.trim() || sendingKey === key}
                        >
                          <Send size={15} /> {sendingKey === key ? 'Envoi...' : 'Envoyer'}
                        </button>
                        <button
                          className="btn btn-outline"
                          style={{ borderColor: 'var(--success-color)', color: 'var(--success-color)' }}
                          onClick={() => void setTicketStatus(ticket, 'resolved')}
                        >
                          <CheckCircle size={15} /> Marquer résolu
                        </button>
                      </div>
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </div>
    </div>
  );
};
