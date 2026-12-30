import React, { useCallback, useState, useEffect } from 'react';
import { Save, Shield, Trash2, UserPlus } from 'lucide-react';
import { doc, getDoc, serverTimestamp, setDoc } from 'firebase/firestore';
import { db } from '../firebase';
import { useToast } from '../context/ToastContext';
import {
  adminAddAdmin,
  adminListAdmins,
  adminRemoveAdmin,
  formatAdminCallableError,
  logAdminAudit,
  type AdminAccountRecord,
} from '../utils/adminUsersApi';

interface Quest {
  id: string;
  target: number;
  bonus: number;
  active: boolean;
}

interface CategoryPricing {
  baseFare: string;
  perKmRate: string;
  perMinRate: string;
}

const CATEGORIES = ['Éco', 'Élec', 'Confort', 'Premium', 'Van', 'Groupe'] as const;

const defaultCategoryPricing = (): Record<(typeof CATEGORIES)[number], CategoryPricing> => ({
  Éco: { baseFare: '2.00', perKmRate: '1.50', perMinRate: '0.25' },
  Élec: { baseFare: '2.50', perKmRate: '1.65', perMinRate: '0.30' },
  Confort: { baseFare: '3.50', perKmRate: '1.90', perMinRate: '0.35' },
  Premium: { baseFare: '6.00', perKmRate: '2.80', perMinRate: '0.50' },
  Van: { baseFare: '5.00', perKmRate: '2.20', perMinRate: '0.40' },
  Groupe: { baseFare: '6.00', perKmRate: '2.00', perMinRate: '0.40' },
});

const labelStyle: React.CSSProperties = {
  display: 'block',
  marginBottom: '6px',
  color: 'var(--text-secondary)',
  fontSize: '0.85rem',
};

export const Settings: React.FC = () => {
  const { showToast } = useToast();
  const [clientBaseFare, setClientBaseFare] = useState('10.60');
  const [driverBaseFare, setDriverBaseFare] = useState('9.00');
  const [perKmRate, setPerKmRate] = useState('1.50');
  const [commission, setCommission] = useState('15');
  const [cancellationFee, setCancellationFee] = useState('7.00');
  const [freeWaitMinutes, setFreeWaitMinutes] = useState('2');
  const [waitFeePerMinute, setWaitFeePerMinute] = useState('0.50');
  const [nightSurge, setNightSurge] = useState('1.20');
  const [weekendSurge, setWeekendSurge] = useState('1.10');
  const [categoryPricing, setCategoryPricing] = useState(defaultCategoryPricing());
  const [requirePinCode, setRequirePinCode] = useState(false);
  const [quests, setQuests] = useState<Quest[]>([
    { id: 'quest1', target: 5, bonus: 20, active: false },
    { id: 'quest2', target: 10, bonus: 45, active: false },
    { id: 'quest3', target: 15, bonus: 80, active: false },
  ]);
  const [saving, setSaving] = useState(false);
  const [loading, setLoading] = useState(true);

  // Admin accounts management
  const [admins, setAdmins] = useState<AdminAccountRecord[]>([]);
  const [newAdminEmail, setNewAdminEmail] = useState('');
  const [adminBusy, setAdminBusy] = useState(false);
  const [adminMessage, setAdminMessage] = useState('');

  const loadAdmins = useCallback(async () => {
    try {
      setAdmins(await adminListAdmins());
    } catch {
      setAdmins([]);
    }
  }, []);

  useEffect(() => {
    const fetchConfig = async () => {
      try {
        const docSnap = await getDoc(doc(db, 'config', 'pricing'));
        if (docSnap.exists()) {
          const data = docSnap.data();
          if (data.clientBaseFare !== undefined) setClientBaseFare(String(data.clientBaseFare));
          else if (data.baseFare !== undefined) setClientBaseFare(String(data.baseFare));
          if (data.driverBaseFare !== undefined) setDriverBaseFare(String(data.driverBaseFare));
          else if (data.baseFare !== undefined) setDriverBaseFare(String(data.baseFare));
          if (data.perKmRate !== undefined) setPerKmRate(String(data.perKmRate));
          if (data.commission !== undefined) setCommission(String(data.commission));
          if (data.cancellationFee !== undefined) setCancellationFee(String(data.cancellationFee));
          if (data.freeWaitMinutes !== undefined) setFreeWaitMinutes(String(data.freeWaitMinutes));
          if (data.waitFeePerMinute !== undefined) setWaitFeePerMinute(String(data.waitFeePerMinute));
          if (data.nightSurge !== undefined) setNightSurge(String(data.nightSurge));
          if (data.weekendSurge !== undefined) setWeekendSurge(String(data.weekendSurge));
          if (data.categories && typeof data.categories === 'object') {
            setCategoryPricing((prev) => {
              const next = { ...prev };
              for (const cat of CATEGORIES) {
                const c = data.categories[cat];
                if (c) {
                  next[cat] = {
                    baseFare: String(c.baseFare ?? prev[cat].baseFare),
                    perKmRate: String(c.perKmRate ?? prev[cat].perKmRate),
                    perMinRate: String(c.perMinRate ?? prev[cat].perMinRate),
                  };
                }
              }
              return next;
            });
          }
        }

        const globalSnap = await getDoc(doc(db, 'settings', 'global'));
        if (globalSnap.exists()) {
          const data = globalSnap.data();
          if (data.requirePinCode !== undefined) setRequirePinCode(Boolean(data.requirePinCode));
          if (Array.isArray(data.quests)) {
            setQuests(data.quests);
          } else if (data.dailyQuestTarget || data.dailyQuestBonus) {
            setQuests([
              { id: 'quest1', target: data.dailyQuestTarget || 5, bonus: data.dailyQuestBonus || 20, active: true },
              { id: 'quest2', target: 10, bonus: 45, active: false },
              { id: 'quest3', target: 15, bonus: 80, active: false },
            ]);
          }
        }
      } catch (err) {
        console.error(err);
      } finally {
        setLoading(false);
      }
    };
    let active = true;
    void fetchConfig();
    void Promise.resolve().then(() => {
      if (active) void loadAdmins();
    });
    return () => { active = false; };
  }, [loadAdmins]);

  const handleSave = async (e: React.FormEvent) => {
    e.preventDefault();
    const parsedCommission = parseFloat(commission);
    if (!Number.isFinite(parsedCommission) || parsedCommission < 0 || parsedCommission > 100) {
      showToast('La commission doit être comprise entre 0 et 100 %.', 'error');
      return;
    }
    const parsedNightSurge = parseFloat(nightSurge);
    const parsedWeekendSurge = parseFloat(weekendSurge);
    if (parsedNightSurge < 1 || parsedWeekendSurge < 1) {
      showToast('Les majorations nuit et week-end doivent être au moins égales à 1.', 'error');
      return;
    }
    setSaving(true);
    try {
      const categoriesPayload: Record<string, { baseFare: number; perKmRate: number; perMinRate: number }> = {};
      for (const cat of CATEGORIES) {
        categoriesPayload[cat] = {
          baseFare: Math.max(0, parseFloat(categoryPricing[cat].baseFare) || 0),
          perKmRate: Math.max(0, parseFloat(categoryPricing[cat].perKmRate) || 0),
          perMinRate: Math.max(0, parseFloat(categoryPricing[cat].perMinRate) || 0),
        };
      }

      const firstActiveQuest = quests.find((q) => q.active);

      await setDoc(
        doc(db, 'config', 'pricing'),
        {
          clientBaseFare: Math.max(0, parseFloat(clientBaseFare) || 0),
          driverBaseFare: Math.max(0, parseFloat(driverBaseFare) || 0),
          perKmRate: Math.max(0, parseFloat(perKmRate) || 0),
          commission: parsedCommission,
          cancellationFee: Math.max(0, parseFloat(cancellationFee) || 0),
          freeWaitMinutes: Math.max(0, parseInt(freeWaitMinutes, 10) || 0),
          waitFeePerMinute: Math.max(0, parseFloat(waitFeePerMinute) || 0),
          nightSurge: parsedNightSurge || 1,
          weekendSurge: parsedWeekendSurge || 1,
          categories: categoriesPayload,
          updatedAt: serverTimestamp(),
        },
        { merge: true }
      );

      await setDoc(
        doc(db, 'settings', 'global'),
        {
          requirePinCode,
          quests,
          // Keep legacy fields synced for the current driver app version.
          dailyQuestTarget: firstActiveQuest ? firstActiveQuest.target : 0,
          dailyQuestBonus: firstActiveQuest ? firstActiveQuest.bonus : 0,
          updatedAt: serverTimestamp(),
        },
        { merge: true }
      );

      await logAdminAudit('settings_updated', 'config', 'pricing', {
        commission: parsedCommission,
        requirePinCode,
      });

      showToast('Paramètres sauvegardés avec succès !', 'success');
    } catch (err) {
      console.error(err);
      showToast('Erreur lors de la sauvegarde.', 'error');
    } finally {
      setSaving(false);
    }
  };

  const handleAddAdmin = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newAdminEmail.trim()) return;
    setAdminBusy(true);
    setAdminMessage('');
    try {
      await adminAddAdmin(newAdminEmail.trim());
      setNewAdminEmail('');
      setAdminMessage('Administrateur ajouté dans Firestore (collection admins).');
      await loadAdmins();
    } catch (err) {
      setAdminMessage(formatAdminCallableError(err));
    } finally {
      setAdminBusy(false);
    }
  };

  const handleRemoveAdmin = async (uid: string, email: string) => {
    if (!window.confirm(`Retirer les droits administrateur de ${email || uid} ?`)) return;
    setAdminBusy(true);
    setAdminMessage('');
    try {
      await adminRemoveAdmin(uid);
      setAdminMessage('Accès administrateur retiré.');
      await loadAdmins();
    } catch (err) {
      setAdminMessage(formatAdminCallableError(err));
    } finally {
      setAdminBusy(false);
    }
  };

  if (loading) return <div style={{ padding: '24px' }}>Chargement...</div>;

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: '24px' }}>
      <h3 style={{ fontSize: '1.25rem', fontWeight: '500' }}>Paramètres de la Plateforme</h3>

      <div className="dashboard-grid-2" style={{ display: 'grid', gridTemplateColumns: 'minmax(320px, 1.4fr) minmax(280px, 1fr)', gap: '20px', alignItems: 'start' }}>
        <div className="glass-panel" style={{ padding: '24px' }}>
          <form onSubmit={handleSave} style={{ display: 'flex', flexDirection: 'column', gap: '22px' }}>
            <h4 style={{ fontSize: '1.05rem', fontWeight: 500 }}>Tarification globale & frais</h4>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(180px, 1fr))', gap: '14px' }}>
              <div>
                <label style={labelStyle}>Base minimum client (€)</label>
                <input type="number" step="0.1" className="input-field" value={clientBaseFare} onChange={(e) => setClientBaseFare(e.target.value)} />
              </div>
              <div>
                <label style={labelStyle}>Base minimum chauffeur (€)</label>
                <input type="number" step="0.1" className="input-field" value={driverBaseFare} onChange={(e) => setDriverBaseFare(e.target.value)} />
              </div>
              <div>
                <label style={labelStyle}>Tarif par km (€/km)</label>
                <input type="number" step="0.1" className="input-field" value={perKmRate} onChange={(e) => setPerKmRate(e.target.value)} />
              </div>
              <div>
                <label style={labelStyle}>Commission plateforme (%)</label>
                <input type="number" step="1" className="input-field" value={commission} onChange={(e) => setCommission(e.target.value)} />
              </div>
              <div>
                <label style={labelStyle}>Frais d'annulation (€)</label>
                <input type="number" step="0.5" className="input-field" value={cancellationFee} onChange={(e) => setCancellationFee(e.target.value)} />
              </div>
              <div>
                <label style={labelStyle}>Attente gratuite (min)</label>
                <input type="number" step="1" className="input-field" value={freeWaitMinutes} onChange={(e) => setFreeWaitMinutes(e.target.value)} />
              </div>
              <div>
                <label style={labelStyle}>Frais d'attente (€/min)</label>
                <input type="number" step="0.1" className="input-field" value={waitFeePerMinute} onChange={(e) => setWaitFeePerMinute(e.target.value)} />
              </div>
              <div>
                <label style={labelStyle}>Majoration nuit (×)</label>
                <input type="number" step="0.05" className="input-field" value={nightSurge} onChange={(e) => setNightSurge(e.target.value)} />
              </div>
              <div>
                <label style={labelStyle}>Majoration week-end (×)</label>
                <input type="number" step="0.05" className="input-field" value={weekendSurge} onChange={(e) => setWeekendSurge(e.target.value)} />
              </div>
            </div>

            <hr style={{ borderColor: 'rgba(255,255,255,0.1)' }} />

            <h4 style={{ fontSize: '1.05rem', fontWeight: 500 }}>Tarifs par catégorie de véhicule</h4>
            <div style={{ display: 'flex', flexDirection: 'column', gap: '12px' }}>
              {CATEGORIES.map((cat) => (
                <div key={cat} style={{ padding: '12px', backgroundColor: 'rgba(255,255,255,0.03)', borderRadius: '8px', border: '1px solid rgba(255,255,255,0.06)' }}>
                  <div style={{ fontWeight: 600, marginBottom: '8px', fontSize: '0.9rem' }}>{cat}</div>
                  <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: '10px' }}>
                    <div>
                      <label style={{ ...labelStyle, fontSize: '0.75rem' }}>Base (€)</label>
                      <input
                        type="number"
                        step="0.1"
                        className="input-field"
                        value={categoryPricing[cat].baseFare}
                        onChange={(e) =>
                          setCategoryPricing((prev) => ({
                            ...prev,
                            [cat]: { ...prev[cat], baseFare: e.target.value },
                          }))
                        }
                      />
                    </div>
                    <div>
                      <label style={{ ...labelStyle, fontSize: '0.75rem' }}>€/km</label>
                      <input
                        type="number"
                        step="0.05"
                        className="input-field"
                        value={categoryPricing[cat].perKmRate}
                        onChange={(e) =>
                          setCategoryPricing((prev) => ({
                            ...prev,
                            [cat]: { ...prev[cat], perKmRate: e.target.value },
                          }))
                        }
                      />
                    </div>
                    <div>
                      <label style={{ ...labelStyle, fontSize: '0.75rem' }}>€/min</label>
                      <input
                        type="number"
                        step="0.05"
                        className="input-field"
                        value={categoryPricing[cat].perMinRate}
                        onChange={(e) =>
                          setCategoryPricing((prev) => ({
                            ...prev,
                            [cat]: { ...prev[cat], perMinRate: e.target.value },
                          }))
                        }
                      />
                    </div>
                  </div>
                </div>
              ))}
            </div>

            <hr style={{ borderColor: 'rgba(255,255,255,0.1)' }} />

            <h4 style={{ fontSize: '1.05rem', fontWeight: 500 }}>Quêtes du Jour (Chauffeurs)</h4>
            {quests.map((quest, index) => (
              <div key={quest.id} style={{ padding: '14px', backgroundColor: 'rgba(255,255,255,0.02)', borderRadius: '8px', border: '1px solid rgba(255,255,255,0.05)' }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '12px' }}>
                  <h5 style={{ margin: 0 }}>Quête {index + 1}</h5>
                  <label style={{ display: 'flex', alignItems: 'center', gap: '8px', cursor: 'pointer' }}>
                    <input
                      type="checkbox"
                      checked={quest.active}
                      onChange={(e) => {
                        const next = [...quests];
                        next[index] = { ...next[index], active: e.target.checked };
                        setQuests(next);
                      }}
                    />
                    <span style={{ fontSize: '0.85rem', color: quest.active ? 'var(--primary-color)' : 'var(--text-secondary)' }}>
                      {quest.active ? 'Activée' : 'Désactivée'}
                    </span>
                  </label>
                </div>
                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '12px' }}>
                  <div>
                    <label style={labelStyle}>Courses cible</label>
                    <input
                      type="number"
                      className="input-field"
                      value={quest.target}
                      onChange={(e) => {
                        const next = [...quests];
                        next[index] = { ...next[index], target: parseInt(e.target.value, 10) || 0 };
                        setQuests(next);
                      }}
                    />
                  </div>
                  <div>
                    <label style={labelStyle}>Bonus (€)</label>
                    <input
                      type="number"
                      className="input-field"
                      value={quest.bonus}
                      onChange={(e) => {
                        const next = [...quests];
                        next[index] = { ...next[index], bonus: parseInt(e.target.value, 10) || 0 };
                        setQuests(next);
                      }}
                    />
                  </div>
                </div>
              </div>
            ))}

            <hr style={{ borderColor: 'rgba(255,255,255,0.1)' }} />

            <h4 style={{ fontSize: '1.05rem', fontWeight: 500 }}>Sécurité</h4>
            <label style={{ display: 'flex', alignItems: 'center', gap: '10px', cursor: 'pointer' }}>
              <input type="checkbox" checked={requirePinCode} onChange={(e) => setRequirePinCode(e.target.checked)} />
              <span>Exiger le Code PIN au démarrage des courses</span>
            </label>

            <button type="submit" className="btn btn-primary" style={{ alignSelf: 'flex-start' }} disabled={saving}>
              <Save size={18} />
              {saving ? 'Enregistrement...' : 'Sauvegarder les modifications'}
            </button>
          </form>
        </div>

        {/* Admins Management */}
        <div className="glass-panel" style={{ padding: '24px' }}>
          <h4 style={{ fontSize: '1.05rem', fontWeight: 500, display: 'flex', alignItems: 'center', gap: '8px', marginBottom: '10px' }}>
            <Shield size={18} color="var(--primary-color)" /> Comptes Administrateurs
          </h4>
          <p style={{ color: 'var(--text-secondary)', fontSize: '0.84rem', marginBottom: '16px' }}>
            Les comptes ajoutés ici sont inscrits dans la collection <code>admins</code> et disposent d'un accès complet au portail administrateur, à Firestore, à Storage et aux fonctions serveur (le compte doit déjà exister dans Firebase Auth).
          </p>

          <form onSubmit={handleAddAdmin} style={{ display: 'flex', gap: '8px', marginBottom: '14px' }}>
            <input
              type="email"
              className="input-field"
              placeholder="email@domaine.fr"
              value={newAdminEmail}
              onChange={(e) => setNewAdminEmail(e.target.value)}
              required
            />
            <button type="submit" className="btn btn-primary" disabled={adminBusy}>
              <UserPlus size={16} />
            </button>
          </form>

          {adminMessage && (
            <p style={{ fontSize: '0.84rem', color: 'var(--text-secondary)', marginBottom: '12px' }}>{adminMessage}</p>
          )}

          <div style={{ display: 'flex', flexDirection: 'column', gap: '8px' }}>
            {admins.map((admin) => (
              <div
                key={admin.uid}
                style={{
                  display: 'flex',
                  justifyContent: 'space-between',
                  alignItems: 'center',
                  gap: '8px',
                  background: 'rgba(0,0,0,0.2)',
                  padding: '10px 12px',
                  borderRadius: '8px',
                }}
              >
                <div style={{ overflow: 'hidden' }}>
                  <div style={{ fontSize: '0.88rem', fontWeight: 500, textOverflow: 'ellipsis', overflow: 'hidden' }}>{admin.email || admin.uid}</div>
                  <div style={{ fontSize: '0.72rem', fontFamily: 'monospace', color: 'var(--text-secondary)' }}>{admin.uid}</div>
                </div>
                <button
                  className="btn btn-outline"
                  style={{ padding: '4px 8px', borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                  disabled={adminBusy}
                  onClick={() => void handleRemoveAdmin(admin.uid, admin.email)}
                  title="Retirer"
                >
                  <Trash2 size={14} />
                </button>
              </div>
            ))}
            {admins.length === 0 && (
              <p style={{ fontSize: '0.84rem', color: 'var(--text-secondary)' }}>
                Aucun document dans <code>admins</code> pour le moment (votre accès actuel fonctionne via l'allowlist e-mail vérifié).
              </p>
            )}
          </div>
        </div>
      </div>
    </div>
  );
};
