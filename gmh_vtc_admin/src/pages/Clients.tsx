import React, { useCallback, useEffect, useState } from 'react';
import { collection, getDocs, query, where } from 'firebase/firestore';
import { getFunctions, httpsCallable } from 'firebase/functions';
import { db } from '../firebase';
import {
  Search,
  X,
  Eye,
  Phone,
  Mail,
  User,
  Plus,
  Pencil,
  Copy,
  Check,
  Download,
  Trash2,
  UserX,
  UserCheck,
} from 'lucide-react';
import {
  adminCreateUser,
  adminDeleteUser,
  adminSetUserDisabled,
  adminUpdateUser,
  BANNER_PRESETS,
  formatAdminCallableError,
  type ClientPayload,
} from '../utils/adminUsersApi';
import { downloadCsv } from '../utils/exportCsv';
import { parseMoney, toDateSafe } from '../utils/firestoreDate';
import { formatAddress } from '../utils/formatAddress';
import { getRideStatusBadgeClass, getRideStatusLabel } from '../utils/rideStatus';

interface Client {
  id: string;
  firstName: string;
  lastName: string;
  email: string;
  phone: string;
  disabled?: boolean;
  preferredLanguage: string;
  homeCity: string;
  bio: string;
  bannerPreset: string;
  referralCode: string;
  averageRating?: number;
  ratingCount?: number;
  unpaidDebtCents?: number;
}

interface ClientRideSummary {
  id: string;
  date: string;
  pickup: string;
  destination: string;
  price: number;
  status: string;
}

interface ClientFormState {
  firstName: string;
  lastName: string;
  email: string;
  phone: string;
  preferredLanguage: string;
  homeCity: string;
  bio: string;
  bannerPreset: string;
  referralCode: string;
  password: string;
  emailVerifiedMode: 'keep' | 'verified' | 'unverified';
}

const emptyClientForm = (): ClientFormState => ({
  firstName: '',
  lastName: '',
  email: '',
  phone: '',
  preferredLanguage: 'Français',
  homeCity: 'Rennes',
  bio: '',
  bannerPreset: 'Bleu Minuit',
  referralCode: '',
  password: '',
  emailVerifiedMode: 'unverified',
});

const clientToForm = (client: Client): ClientFormState => ({
  firstName: client.firstName,
  lastName: client.lastName,
  email: client.email,
  phone: client.phone,
  preferredLanguage: client.preferredLanguage || 'Français',
  homeCity: client.homeCity || 'Rennes',
  bio: client.bio || '',
  bannerPreset: client.bannerPreset || 'Bleu Minuit',
  referralCode: client.referralCode || '',
  password: '',
  emailVerifiedMode: 'keep',
});

const labelStyle: React.CSSProperties = {
  display: 'block',
  fontSize: '0.8rem',
  color: 'var(--text-secondary)',
  marginBottom: '6px',
};

export const Clients: React.FC = () => {
  const [clients, setClients] = useState<Client[]>([]);
  const [loading, setLoading] = useState(true);
  const [searchTerm, setSearchTerm] = useState('');
  const [selectedClient, setSelectedClient] = useState<Client | null>(null);

  const [clientRides, setClientRides] = useState<ClientRideSummary[]>([]);
  const [loadingRides, setLoadingRides] = useState(false);

  const [formOpen, setFormOpen] = useState(false);
  const [editingClientId, setEditingClientId] = useState<string | null>(null);
  const [form, setForm] = useState<ClientFormState>(emptyClientForm());
  const [formError, setFormError] = useState('');
  const [savingForm, setSavingForm] = useState(false);

  const [createdInfo, setCreatedInfo] = useState<{
    email: string;
    temporaryPassword?: string;
  } | null>(null);
  const [copiedPwd, setCopiedPwd] = useState(false);
  const [debtBusy, setDebtBusy] = useState(false);

  const handleClearClientDebt = async (client: Client, action: 'paid' | 'waive') => {
    const label = action === 'paid' ? 'marquer cette dette comme encaissée' : 'annuler cette dette';
    if (!window.confirm(`Voulez-vous vraiment ${label} pour ${client.firstName} ${client.lastName} ?`)) {
      return;
    }
    setDebtBusy(true);
    try {
      const fn = httpsCallable(getFunctions(undefined, 'europe-west1'), 'clearClientDebt');
      await fn({ clientId: client.id, action });
      await fetchClients();
    } catch (err) {
      window.alert(formatAdminCallableError(err));
    } finally {
      setDebtBusy(false);
    }
  };

  const fetchClients = useCallback(async () => {
    setLoading(true);
    try {
      const snap = await getDocs(collection(db, 'users'));
      const list: Client[] = [];
      snap.forEach((docSnap) => {
        const data = docSnap.data();
        list.push({
          id: docSnap.id,
          firstName: data.firstName || '',
          lastName: data.lastName || '',
          email: data.email || '',
          phone: data.phone || '',
          disabled: data.disabled === true,
          preferredLanguage: data.preferredLanguage || 'Français',
          homeCity: data.homeCity || 'Rennes',
          bio: data.bio || '',
          bannerPreset: data.bannerPreset || 'Bleu Minuit',
          referralCode: data.referralCode || '',
          averageRating: typeof data.averageRating === 'number' ? data.averageRating : undefined,
          ratingCount: typeof data.ratingCount === 'number' ? data.ratingCount : undefined,
          unpaidDebtCents: typeof data.unpaidDebtCents === 'number' ? data.unpaidDebtCents : 0,
        });
      });
      setClients(list);
      setSelectedClient((prev) => (prev ? list.find((c) => c.id === prev.id) || null : null));
    } catch (err) {
      console.error(err);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    let active = true;
    void Promise.resolve().then(() => {
      if (active) void fetchClients();
    });
    return () => { active = false; };
  }, [fetchClients]);

  const openClientDetail = (client: Client) => {
    setSelectedClient(client);
    setClientRides([]);
    setLoadingRides(true);
    void getDocs(query(collection(db, 'rides'), where('clientId', '==', client.id)))
      .then((snap) => {
        const list = snap.docs
          .map((docSnap) => {
            const d = docSnap.data();
            const dt = toDateSafe(d.createdAt);
            return {
              id: docSnap.id,
              date: dt ? dt.toLocaleDateString('fr-FR', { day: '2-digit', month: '2-digit', year: 'numeric' }) : '—',
              timeMs: dt ? dt.getTime() : 0,
              pickup: formatAddress(d.pickup?.address || d.pickupAddress),
              destination: formatAddress(d.destination?.address || d.destinationAddress || d.dropoff?.address),
              price: parseMoney(d.finalPrice ?? d.price),
              status: d.status || '—',
            };
          })
          .sort((a, b) => b.timeMs - a.timeMs);
        setClientRides(list);
      })
      .catch((err) => {
        console.error('Error loading client rides:', err);
        setClientRides([]);
      })
      .finally(() => setLoadingRides(false));
  };

  const openCreateModal = () => {
    setEditingClientId(null);
    setForm(emptyClientForm());
    setFormError('');
    setFormOpen(true);
  };

  const openEditModal = (client: Client) => {
    setEditingClientId(client.id);
    setForm(clientToForm(client));
    setFormError('');
    setFormOpen(true);
  };

  const closeFormModal = () => {
    if (savingForm) return;
    setFormOpen(false);
    setFormError('');
  };

  const handleSaveClient = async (e: React.FormEvent) => {
    e.preventDefault();
    setFormError('');

    const email = form.email.trim();
    if (!email) {
      setFormError("L'adresse e-mail est obligatoire.");
      return;
    }
    if (!form.firstName.trim() && !form.lastName.trim()) {
      setFormError('Le prénom ou le nom est obligatoire.');
      return;
    }
    if (form.password.trim() && form.password.trim().length < 6) {
      setFormError('Le mot de passe doit contenir au moins 6 caractères.');
      return;
    }

    const payload: ClientPayload = {
      firstName: form.firstName.trim(),
      lastName: form.lastName.trim(),
      email,
      phone: form.phone.trim(),
      preferredLanguage: form.preferredLanguage.trim() || 'Français',
      homeCity: form.homeCity.trim() || 'Rennes',
      bio: form.bio.trim(),
      bannerPreset: form.bannerPreset,
      referralCode: form.referralCode.trim(),
      ...(form.password.trim() ? { password: form.password.trim() } : {}),
      ...(form.emailVerifiedMode === 'verified'
        ? { emailVerified: true }
        : form.emailVerifiedMode === 'unverified'
          ? { emailVerified: false }
          : {}),
    };

    setSavingForm(true);
    try {
      if (editingClientId) {
        const res = await adminUpdateUser('client', editingClientId, payload);
        await fetchClients();
        setFormOpen(false);
        if (res.authWarning) {
          alert(`Profil client mis à jour.\n\nAttention : ${res.authWarning}`);
        } else {
          alert('Profil client mis à jour avec succès.');
        }
      } else {
        const res = await adminCreateUser('client', payload);
        await fetchClients();
        setFormOpen(false);
        if (res.passwordGenerated && res.temporaryPassword) {
          setCopiedPwd(false);
          setCreatedInfo({ email: res.email, temporaryPassword: res.temporaryPassword });
        } else {
          alert(`Client créé avec succès (${res.email}).`);
        }
      }
    } catch (error) {
      console.error('Erreur sauvegarde client:', error);
      setFormError(formatAdminCallableError(error));
    } finally {
      setSavingForm(false);
    }
  };

  const handleToggleDisabled = async (client: Client) => {
    const nextDisabled = !client.disabled;
    if (!window.confirm(nextDisabled ? `Bloquer le compte de ${client.firstName} ${client.lastName} ?` : `Débloquer le compte de ${client.firstName} ${client.lastName} ?`)) {
      return;
    }
    try {
      await adminSetUserDisabled('client', client.id, nextDisabled);
      await fetchClients();
      alert(nextDisabled ? 'Compte bloqué.' : 'Compte réactivé.');
    } catch (err) {
      alert(formatAdminCallableError(err));
    }
  };

  const handleDeleteClient = async (client: Client) => {
    if (!window.confirm(`Suppression RGPD : supprimer DÉFINITIVEMENT le client ${client.firstName} ${client.lastName} (${client.email}) de Firebase Auth et Firestore ?`)) {
      return;
    }
    try {
      await adminDeleteUser('client', client.id);
      setSelectedClient(null);
      await fetchClients();
      alert('Client supprimé.');
    } catch (err) {
      alert(formatAdminCallableError(err));
    }
  };

  const copyPassword = async (password: string) => {
    try {
      await navigator.clipboard.writeText(password);
      setCopiedPwd(true);
      setTimeout(() => setCopiedPwd(false), 2000);
    } catch {
      // ignore clipboard errors
    }
  };

  const term = searchTerm.toLowerCase();
  const filteredClients = clients.filter(
    (c) =>
      `${c.firstName} ${c.lastName}`.toLowerCase().includes(term) ||
      c.email.toLowerCase().includes(term) ||
      c.phone.toLowerCase().includes(term) ||
      c.id.toLowerCase().includes(term)
  );

  const exportClientsCsv = () => {
    downloadCsv(
      'clients-gmh-vtc.csv',
      ['ID', 'Prénom', 'Nom', 'E-mail', 'Téléphone', 'Ville', 'Langue', 'Code parrainage', 'Note moyenne', 'Bloqué'],
      filteredClients.map((c) => [
        c.id,
        c.firstName,
        c.lastName,
        c.email,
        c.phone,
        c.homeCity,
        c.preferredLanguage,
        c.referralCode,
        c.averageRating ?? '',
        c.disabled ? 'Oui' : 'Non',
      ])
    );
  };

  const completedRides = clientRides.filter((r) => r.status === 'completed');
  const totalSpent = completedRides.reduce((sum, r) => sum + r.price, 0);

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '24px', gap: '12px', flexWrap: 'wrap' }}>
        <h3 style={{ fontSize: '1.25rem', fontWeight: '500' }}>Liste des clients ({filteredClients.length})</h3>

        <div style={{ display: 'flex', gap: '10px', alignItems: 'center', flexWrap: 'wrap' }}>
          <div style={{ display: 'flex', alignItems: 'center', background: 'rgba(15, 23, 42, 0.6)', border: '1px solid var(--border-color)', borderRadius: '8px', padding: '0 12px', width: '260px' }}>
            <Search size={18} color="var(--text-secondary)" />
            <input
              type="text"
              placeholder="Rechercher un client..."
              style={{ background: 'transparent', border: 'none', color: 'var(--text-primary)', padding: '9px', width: '100%', outline: 'none' }}
              value={searchTerm}
              onChange={(e) => setSearchTerm(e.target.value)}
            />
          </div>
          <button className="btn btn-outline" onClick={exportClientsCsv}>
            <Download size={16} /> Export CSV
          </button>
          <button className="btn btn-primary" onClick={openCreateModal}>
            <Plus size={18} /> Ajouter un client
          </button>
        </div>
      </div>

      <div className="glass-panel table-container">
        {loading ? (
          <div style={{ padding: '40px', textAlign: 'center', color: 'var(--text-secondary)' }}>Chargement des clients...</div>
        ) : (
          <table>
            <thead>
              <tr>
                <th>Nom complet</th>
                <th>E-mail</th>
                <th>Téléphone</th>
                <th>Ville</th>
                <th>Statut</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {filteredClients.map((client) => (
                <tr key={client.id} onClick={() => openClientDetail(client)} style={{ cursor: 'pointer' }}>
                  <td>
                    <div style={{ fontWeight: '500' }}>{client.firstName} {client.lastName}</div>
                    <div style={{ fontSize: '0.72rem', fontFamily: 'monospace', color: 'var(--text-secondary)' }}>{client.id.slice(0, 10)}...</div>
                  </td>
                  <td>{client.email}</td>
                  <td>{client.phone}</td>
                  <td>{client.homeCity}</td>
                  <td>
                    <div style={{ display: 'flex', gap: '6px', flexWrap: 'wrap', alignItems: 'center' }}>
                      {client.disabled ? (
                        <span className="badge badge-error">Bloqué</span>
                      ) : (
                        <span className="badge badge-success">Actif</span>
                      )}
                      {(client.unpaidDebtCents ?? 0) > 0 && (
                        <span className="badge badge-error">
                          Dette : {((client.unpaidDebtCents ?? 0) / 100).toFixed(2)} €
                        </span>
                      )}
                    </div>
                  </td>
                  <td onClick={(e) => e.stopPropagation()}>
                    <div style={{ display: 'flex', gap: '6px' }}>
                      <button
                        className="btn btn-outline"
                        style={{ padding: '4px 8px', borderColor: 'var(--primary-color)', color: 'var(--primary-color)' }}
                        title="Modifier le profil"
                        onClick={() => openEditModal(client)}
                      >
                        <Pencil size={15} />
                      </button>
                      <button
                        className="btn btn-outline"
                        style={{ padding: '4px 8px' }}
                        title="Voir détails"
                        onClick={() => openClientDetail(client)}
                      >
                        <Eye size={15} />
                      </button>
                    </div>
                  </td>
                </tr>
              ))}
              {filteredClients.length === 0 && (
                <tr>
                  <td colSpan={6} style={{ textAlign: 'center', padding: '24px', color: 'var(--text-secondary)' }}>
                    Aucun client trouvé.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        )}
      </div>

      {selectedClient && (
        <div style={{ position: 'fixed', inset: 0, backgroundColor: 'rgba(0,0,0,0.75)', zIndex: 100, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '16px' }}>
          <div className="glass-panel animate-fade-in" style={{ width: '100%', maxWidth: '720px', maxHeight: '90vh', display: 'flex', flexDirection: 'column', position: 'relative' }}>
            <div style={{ padding: '20px 24px', borderBottom: '1px solid var(--border-color)', display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '10px', flexWrap: 'wrap' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
                <div style={{ background: 'var(--primary-color)', borderRadius: '50%', padding: '12px', display: 'flex', alignItems: 'center', justifyContent: 'center' }}>
                  <User size={22} color="white" />
                </div>
                <div>
                  <h2 style={{ fontSize: '1.2rem', marginBottom: '2px' }}>{selectedClient.firstName} {selectedClient.lastName}</h2>
                  <p style={{ color: 'var(--text-secondary)', margin: 0, fontSize: '0.82rem', fontFamily: 'monospace' }}>ID : {selectedClient.id}</p>
                </div>
              </div>
              <div style={{ display: 'flex', gap: '8px', alignItems: 'center' }}>
                <button className="btn btn-outline" onClick={() => void handleToggleDisabled(selectedClient)}>
                  {selectedClient.disabled ? <UserCheck size={15} /> : <UserX size={15} />}
                  {selectedClient.disabled ? 'Débloquer' : 'Bloquer'}
                </button>
                <button
                  className="btn btn-outline"
                  style={{ borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                  onClick={() => void handleDeleteClient(selectedClient)}
                >
                  <Trash2 size={15} /> Supprimer
                </button>
                <button onClick={() => setSelectedClient(null)} style={{ background: 'none', border: 'none', color: 'var(--text-primary)', cursor: 'pointer' }}>
                  <X size={24} />
                </button>
              </div>
            </div>

            <div style={{ padding: '24px', overflowY: 'auto', flex: 1, display: 'flex', flexDirection: 'column', gap: '14px' }}>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '12px' }}>
                <div style={{ display: 'flex', alignItems: 'center', gap: '12px', background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                  <Mail size={18} color="var(--primary-color)" />
                  <div>
                    <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>E-mail</div>
                    <div><a href={`mailto:${selectedClient.email}`} style={{ color: 'var(--text-primary)', textDecoration: 'none' }}>{selectedClient.email || 'Non renseigné'}</a></div>
                  </div>
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: '12px', background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                  <Phone size={18} color="var(--primary-color)" />
                  <div>
                    <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Téléphone</div>
                    <div><a href={`tel:${selectedClient.phone}`} style={{ color: 'var(--text-primary)', textDecoration: 'none' }}>{selectedClient.phone || 'Non renseigné'}</a></div>
                  </div>
                </div>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Ville / Langue</div>
                  <div>{selectedClient.homeCity || '—'} · {selectedClient.preferredLanguage || 'Français'}</div>
                </div>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>
                    Total dépensé ({completedRides.length} terminée{completedRides.length > 1 ? 's' : ''})
                  </div>
                  <div style={{ fontWeight: 600, color: '#34d399' }}>{totalSpent.toFixed(2)} €</div>
                </div>
                {selectedClient.referralCode && (
                  <div style={{ background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                    <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Code parrainage</div>
                    <div style={{ fontFamily: 'monospace' }}>{selectedClient.referralCode}</div>
                  </div>
                )}
                {selectedClient.averageRating !== undefined && (
                  <div style={{ background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                    <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Note moyenne</div>
                    <div>
                      {selectedClient.averageRating.toFixed(2)} / 5
                      {selectedClient.ratingCount ? ` (${selectedClient.ratingCount})` : ''}
                    </div>
                  </div>
                )}
              </div>

              {(selectedClient.unpaidDebtCents ?? 0) > 0 && (
                <div style={{ background: 'rgba(239, 68, 68, 0.14)', border: '1px solid rgba(239, 68, 68, 0.45)', padding: '14px', borderRadius: '10px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '10px' }}>
                  <div>
                    <div style={{ fontSize: '0.78rem', color: '#f87171', fontWeight: 700 }}>
                      Dette client (frais no-show espèces)
                    </div>
                    <div style={{ fontSize: '1.15rem', fontWeight: 800, color: '#ef4444' }}>
                      {((selectedClient.unpaidDebtCents ?? 0) / 100).toFixed(2)} €
                    </div>
                  </div>
                  <div style={{ display: 'flex', gap: '8px', flexWrap: 'wrap' }}>
                    <button
                      className="btn btn-primary"
                      style={{ background: '#10b981', borderColor: '#10b981', padding: '7px 12px', fontSize: '0.82rem' }}
                      disabled={debtBusy}
                      onClick={() => void handleClearClientDebt(selectedClient, 'paid')}
                    >
                      Marquer encaissée
                    </button>
                    <button
                      className="btn btn-outline"
                      style={{ borderColor: '#ef4444', color: '#ef4444', padding: '7px 12px', fontSize: '0.82rem' }}
                      disabled={debtBusy}
                      onClick={() => void handleClearClientDebt(selectedClient, 'waive')}
                    >
                      Annuler la dette
                    </button>
                  </div>
                </div>
              )}

              {selectedClient.bio && (
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)', marginBottom: '4px' }}>Biographie</div>
                  <div style={{ fontSize: '0.9rem' }}>{selectedClient.bio}</div>
                </div>
              )}

              <section style={{ background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '10px' }}>
                <h4 style={{ fontSize: '0.95rem', marginBottom: '10px' }}>Historique des courses ({clientRides.length})</h4>
                {loadingRides ? (
                  <p style={{ color: 'var(--text-secondary)', fontSize: '0.85rem' }}>Chargement...</p>
                ) : clientRides.length === 0 ? (
                  <p style={{ color: 'var(--text-secondary)', fontSize: '0.85rem' }}>Aucune course pour ce client.</p>
                ) : (
                  <div className="table-container">
                    <table>
                      <thead>
                        <tr>
                          <th>Date</th>
                          <th>Trajet</th>
                          <th>Statut</th>
                          <th style={{ textAlign: 'right' }}>Prix</th>
                        </tr>
                      </thead>
                      <tbody>
                        {clientRides.slice(0, 10).map((r) => (
                          <tr key={r.id}>
                            <td style={{ whiteSpace: 'nowrap' }}>{r.date}</td>
                            <td style={{ maxWidth: '280px', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                              {r.pickup} → {r.destination}
                            </td>
                            <td><span className={getRideStatusBadgeClass(r.status)}>{getRideStatusLabel(r.status)}</span></td>
                            <td style={{ textAlign: 'right', fontWeight: 600 }}>{r.price.toFixed(2)} €</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                )}
              </section>
            </div>

            <div style={{ padding: '16px 24px', display: 'flex', justifyContent: 'flex-end', gap: '12px', borderTop: '1px solid var(--border-color)', background: 'rgba(0,0,0,0.2)' }}>
              <button className="btn btn-outline" onClick={() => openEditModal(selectedClient)}>
                <Pencil size={16} /> Modifier le profil
              </button>
              <button className="btn btn-primary" onClick={() => setSelectedClient(null)}>Fermer</button>
            </div>
          </div>
        </div>
      )}

      {formOpen && (
        <div style={{ position: 'fixed', inset: 0, backgroundColor: 'rgba(0,0,0,0.75)', zIndex: 120, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '16px' }}>
          <form
            onSubmit={handleSaveClient}
            className="glass-panel animate-fade-in"
            style={{ width: '100%', maxWidth: '640px', maxHeight: '92vh', display: 'flex', flexDirection: 'column' }}
          >
            <div style={{ padding: '20px 24px', borderBottom: '1px solid var(--border-color)', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <h2 style={{ fontSize: '1.2rem' }}>{editingClientId ? 'Modifier le client' : 'Ajouter un client'}</h2>
              <button type="button" onClick={closeFormModal} style={{ background: 'none', border: 'none', color: 'var(--text-primary)', cursor: 'pointer' }}>
                <X size={24} />
              </button>
            </div>

            <div style={{ padding: '24px', overflowY: 'auto', flex: 1, display: 'flex', flexDirection: 'column', gap: '16px' }}>
              {formError && (
                <div style={{ padding: '12px', background: 'rgba(239, 68, 68, 0.2)', border: '1px solid var(--error-color)', borderRadius: '8px', color: '#fca5a5', fontSize: '0.875rem' }}>
                  {formError}
                </div>
              )}

              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '14px' }}>
                <div>
                  <label style={labelStyle}>Prénom *</label>
                  <input className="input-field" value={form.firstName} onChange={(e) => setForm({ ...form, firstName: e.target.value })} required />
                </div>
                <div>
                  <label style={labelStyle}>Nom *</label>
                  <input className="input-field" value={form.lastName} onChange={(e) => setForm({ ...form, lastName: e.target.value })} required />
                </div>
                <div>
                  <label style={labelStyle}>Adresse e-mail *</label>
                  <input type="email" className="input-field" value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} required />
                </div>
                <div>
                  <label style={labelStyle}>Téléphone</label>
                  <input type="tel" className="input-field" value={form.phone} onChange={(e) => setForm({ ...form, phone: e.target.value })} placeholder="+33 6 00 00 00 00" />
                </div>
                <div>
                  <label style={labelStyle}>Ville</label>
                  <input className="input-field" value={form.homeCity} onChange={(e) => setForm({ ...form, homeCity: e.target.value })} />
                </div>
                <div>
                  <label style={labelStyle}>Langue préférée</label>
                  <input className="input-field" value={form.preferredLanguage} onChange={(e) => setForm({ ...form, preferredLanguage: e.target.value })} />
                </div>
                <div>
                  <label style={labelStyle}>Code parrainage</label>
                  <input className="input-field" value={form.referralCode} onChange={(e) => setForm({ ...form, referralCode: e.target.value })} />
                </div>
                <div>
                  <label style={labelStyle}>Bannière</label>
                  <select className="input-field" value={form.bannerPreset} onChange={(e) => setForm({ ...form, bannerPreset: e.target.value })}>
                    {BANNER_PRESETS.map((preset) => (
                      <option key={preset} value={preset}>{preset}</option>
                    ))}
                    {!BANNER_PRESETS.includes(form.bannerPreset) && form.bannerPreset && (
                      <option value={form.bannerPreset}>{form.bannerPreset}</option>
                    )}
                  </select>
                </div>
              </div>

              <div>
                <label style={labelStyle}>Biographie</label>
                <textarea className="input-field" rows={3} value={form.bio} onChange={(e) => setForm({ ...form, bio: e.target.value })} />
              </div>

              <div style={{ borderTop: '1px solid var(--border-color)', paddingTop: '14px' }}>
                <h4 style={{ fontSize: '0.95rem', marginBottom: '12px' }}>Accès Firebase Auth</h4>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '14px' }}>
                  <div>
                    <label style={labelStyle}>
                      {editingClientId ? 'Nouveau mot de passe (optionnel)' : 'Mot de passe (vide = généré auto)'}
                    </label>
                    <input
                      type="text"
                      className="input-field"
                      value={form.password}
                      onChange={(e) => setForm({ ...form, password: e.target.value })}
                      placeholder={editingClientId ? 'Laisser vide pour ne pas changer' : 'Min. 6 caractères ou auto'}
                    />
                  </div>
                  <div>
                    <label style={labelStyle}>Statut e-mail vérifié</label>
                    <select
                      className="input-field"
                      value={form.emailVerifiedMode}
                      onChange={(e) =>
                        setForm({
                          ...form,
                          emailVerifiedMode: e.target.value as 'keep' | 'verified' | 'unverified',
                        })
                      }
                    >
                      {editingClientId && <option value="keep">Conserver l'état actuel</option>}
                      <option value="unverified">Non vérifié</option>
                      <option value="verified">Vérifié</option>
                    </select>
                  </div>
                </div>
              </div>
            </div>

            <div style={{ padding: '16px 24px', borderTop: '1px solid var(--border-color)', background: 'rgba(0,0,0,0.2)', display: 'flex', justifyContent: 'flex-end', gap: '12px' }}>
              <button type="button" className="btn btn-outline" onClick={closeFormModal} disabled={savingForm}>Annuler</button>
              <button type="submit" className="btn btn-primary" disabled={savingForm}>
                {savingForm ? 'Enregistrement...' : editingClientId ? 'Enregistrer les modifications' : 'Créer le client'}
              </button>
            </div>
          </form>
        </div>
      )}

      {createdInfo && (
        <div style={{ position: 'fixed', inset: 0, backgroundColor: 'rgba(0,0,0,0.75)', zIndex: 130, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '16px' }}>
          <div className="glass-panel animate-fade-in" style={{ width: '100%', maxWidth: '460px', padding: '24px' }}>
            <h3 style={{ fontSize: '1.15rem', marginBottom: '12px' }}>Client créé avec succès</h3>
            <p style={{ color: 'var(--text-secondary)', fontSize: '0.9rem', marginBottom: '16px' }}>
              Notez ce mot de passe temporaire : il ne sera plus affiché après fermeture.
            </p>
            <div style={{ background: 'rgba(0,0,0,0.3)', padding: '12px', borderRadius: '8px', marginBottom: '12px', fontSize: '0.9rem' }}>
              <div style={{ color: 'var(--text-secondary)', fontSize: '0.75rem' }}>E-mail</div>
              <div style={{ fontFamily: 'monospace' }}>{createdInfo.email}</div>
            </div>
            {createdInfo.temporaryPassword && (
              <div style={{ background: 'rgba(0,0,0,0.3)', padding: '12px', borderRadius: '8px', marginBottom: '20px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '8px' }}>
                <div>
                  <div style={{ color: 'var(--text-secondary)', fontSize: '0.75rem' }}>Mot de passe temporaire</div>
                  <div style={{ fontFamily: 'monospace', fontSize: '1rem', fontWeight: 600 }}>{createdInfo.temporaryPassword}</div>
                </div>
                <button className="btn btn-outline" onClick={() => void copyPassword(createdInfo.temporaryPassword!)} title="Copier">
                  {copiedPwd ? <Check size={16} /> : <Copy size={16} />}
                </button>
              </div>
            )}
            <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
              <button className="btn btn-primary" onClick={() => setCreatedInfo(null)}>Fermer</button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
