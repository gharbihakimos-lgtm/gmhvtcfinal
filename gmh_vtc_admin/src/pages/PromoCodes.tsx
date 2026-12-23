import React, { useCallback, useEffect, useState } from 'react';
import {
  collection,
  getDocs,
  addDoc,
  updateDoc,
  deleteDoc,
  doc,
  serverTimestamp,
  Timestamp,
} from 'firebase/firestore';
import { db } from '../firebase';
import { Tag, Plus, Pencil, Trash2, X, Search, Download } from 'lucide-react';
import { downloadCsv } from '../utils/exportCsv';
import { logAdminAudit } from '../utils/adminUsersApi';

interface PromoCode {
  id: string;
  code: string;
  description: string;
  active: boolean;
  discountPercent: number;
  discountFixed: number;
  maxUses: number;
  usedCount: number;
  expiresAt?: Timestamp | null;
}

interface PromoForm {
  code: string;
  description: string;
  discountType: 'percent' | 'fixed';
  discountValue: string;
  maxUses: string;
  expiresAt: string;
  active: boolean;
}

const emptyForm = (): PromoForm => ({
  code: '',
  description: '',
  discountType: 'percent',
  discountValue: '10',
  maxUses: '',
  expiresAt: '',
  active: true,
});

const labelStyle: React.CSSProperties = {
  display: 'block',
  fontSize: '0.8rem',
  color: 'var(--text-secondary)',
  marginBottom: '6px',
};

export const PromoCodes: React.FC = () => {
  const [promos, setPromos] = useState<PromoCode[]>([]);
  const [loading, setLoading] = useState(true);
  const [search, setSearch] = useState('');
  const [formOpen, setFormOpen] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [form, setForm] = useState<PromoForm>(emptyForm());
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  const fetchPromos = useCallback(async () => {
    setLoading(true);
    try {
      const snap = await getDocs(collection(db, 'promo_codes'));
      const list: PromoCode[] = snap.docs.map((docSnap) => {
        const d = docSnap.data();
        return {
          id: docSnap.id,
          code: d.code || '',
          description: d.description || '',
          active: d.active === true,
          discountPercent: Number(d.discountPercent || 0),
          discountFixed: Number(d.discountFixed || 0),
          maxUses: typeof d.maxUses === 'number' ? d.maxUses : -1,
          usedCount: Number(d.usedCount || 0),
          expiresAt: d.expiresAt || null,
        };
      });
      setPromos(list.sort((a, b) => a.code.localeCompare(b.code, 'fr')));
    } catch (err) {
      console.error('Error loading promo codes:', err);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    let active = true;
    void Promise.resolve().then(() => {
      if (active) void fetchPromos();
    });
    return () => { active = false; };
  }, [fetchPromos]);

  const openCreate = () => {
    setEditingId(null);
    setForm(emptyForm());
    setError('');
    setFormOpen(true);
  };

  const openEdit = (promo: PromoCode) => {
    const isFixed = promo.discountFixed > 0;
    const expiryDate = promo.expiresAt?.toDate?.();
    setEditingId(promo.id);
    setForm({
      code: promo.code,
      description: promo.description,
      discountType: isFixed ? 'fixed' : 'percent',
      discountValue: String(isFixed ? promo.discountFixed : promo.discountPercent),
      maxUses: promo.maxUses > 0 ? String(promo.maxUses) : '',
      expiresAt: expiryDate ? expiryDate.toISOString().split('T')[0] : '',
      active: promo.active,
    });
    setError('');
    setFormOpen(true);
  };

  const handleSave = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    const code = form.code.trim().toUpperCase();
    if (!code) {
      setError('Le code est obligatoire.');
      return;
    }
    const val = parseFloat(form.discountValue);
    if (!Number.isFinite(val) || val <= 0) {
      setError('La réduction doit être supérieure à 0.');
      return;
    }
    if (form.discountType === 'percent' && val > 100) {
      setError('Le pourcentage ne peut pas dépasser 100 %.');
      return;
    }
    const duplicate = promos.find((p) => p.code.toUpperCase() === code && p.id !== editingId);
    if (duplicate) {
      setError(`Le code "${code}" existe déjà.`);
      return;
    }

    const maxUsesParsed = form.maxUses.trim() ? parseInt(form.maxUses, 10) : -1;
    const expiresAt = form.expiresAt
      ? Timestamp.fromDate(new Date(`${form.expiresAt}T23:59:59`))
      : null;

    const data = {
      code,
      description: form.description.trim(),
      active: form.active,
      discountPercent: form.discountType === 'percent' ? val : 0,
      discountFixed: form.discountType === 'fixed' ? val : 0,
      maxUses: Number.isFinite(maxUsesParsed) && maxUsesParsed > 0 ? maxUsesParsed : -1,
      expiresAt,
      updatedAt: serverTimestamp(),
    };

    setSaving(true);
    try {
      if (editingId) {
        await updateDoc(doc(db, 'promo_codes', editingId), data);
        await logAdminAudit('promo_updated', 'promo_code', editingId, { code, active: data.active });
      } else {
        const ref = await addDoc(collection(db, 'promo_codes'), {
          ...data,
          usedCount: 0,
          usedBy: [],
          createdAt: serverTimestamp(),
        });
        await logAdminAudit('promo_created', 'promo_code', ref.id, { code });
      }
      setFormOpen(false);
      await fetchPromos();
    } catch (err) {
      console.error(err);
      setError("Erreur lors de l'enregistrement du code promo.");
    } finally {
      setSaving(false);
    }
  };

  const toggleActive = async (promo: PromoCode) => {
    try {
      await updateDoc(doc(db, 'promo_codes', promo.id), {
        active: !promo.active,
        updatedAt: serverTimestamp(),
      });
      await logAdminAudit('promo_toggled', 'promo_code', promo.id, { code: promo.code, active: !promo.active });
      setPromos((prev) => prev.map((p) => (p.id === promo.id ? { ...p, active: !p.active } : p)));
    } catch (err) {
      console.error(err);
    }
  };

  const handleDelete = async (promo: PromoCode) => {
    if (!window.confirm(`Supprimer le code promo "${promo.code}" ?`)) return;
    try {
      await deleteDoc(doc(db, 'promo_codes', promo.id));
      await logAdminAudit('promo_deleted', 'promo_code', promo.id, { code: promo.code });
      setPromos((prev) => prev.filter((p) => p.id !== promo.id));
    } catch (err) {
      console.error(err);
    }
  };

  const filtered = promos.filter(
    (p) =>
      p.code.toLowerCase().includes(search.toLowerCase()) ||
      p.description.toLowerCase().includes(search.toLowerCase())
  );

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '20px', gap: '12px', flexWrap: 'wrap' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '10px' }}>
          <Tag size={22} color="var(--primary-color)" />
          <h3 style={{ fontSize: '1.25rem', fontWeight: '500' }}>Codes Promo ({promos.length})</h3>
        </div>

        <div style={{ display: 'flex', gap: '10px', flexWrap: 'wrap', alignItems: 'center' }}>
          <div style={{ display: 'flex', alignItems: 'center', background: 'rgba(15, 23, 42, 0.6)', border: '1px solid var(--border-color)', borderRadius: '8px', padding: '0 12px', width: '240px' }}>
            <Search size={16} color="var(--text-secondary)" />
            <input
              type="text"
              placeholder="Rechercher un code..."
              style={{ background: 'transparent', border: 'none', color: 'var(--text-primary)', padding: '9px', width: '100%', outline: 'none' }}
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
          <button
            className="btn btn-outline"
            onClick={() =>
              downloadCsv(
                'codes-promo-gmh-vtc.csv',
                ['Code', 'Description', 'Réduction (%)', 'Réduction (€)', 'Utilisations', 'Max', 'Expiration', 'Actif'],
                filtered.map((p) => [
                  p.code,
                  p.description,
                  p.discountPercent,
                  p.discountFixed,
                  p.usedCount,
                  p.maxUses > 0 ? p.maxUses : 'Illimité',
                  p.expiresAt?.toDate ? p.expiresAt.toDate().toLocaleDateString('fr-FR') : 'Aucune',
                  p.active ? 'Oui' : 'Non',
                ])
              )
            }
          >
            <Download size={16} /> Export CSV
          </button>
          <button className="btn btn-primary" onClick={openCreate}>
            <Plus size={18} /> Créer un code promo
          </button>
        </div>
      </div>

      <div className="glass-panel table-container">
        {loading ? (
          <div style={{ padding: '40px', textAlign: 'center', color: 'var(--text-secondary)' }}>Chargement des codes promo...</div>
        ) : (
          <table>
            <thead>
              <tr>
                <th>Code</th>
                <th>Description</th>
                <th>Réduction</th>
                <th>Utilisations</th>
                <th>Expiration</th>
                <th>Statut</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map((promo) => {
                const exp = promo.expiresAt?.toDate?.();
                const isExpired = exp ? exp < new Date() : false;
                const isExhausted = promo.maxUses > 0 && promo.usedCount >= promo.maxUses;
                return (
                  <tr key={promo.id}>
                    <td><strong style={{ fontFamily: 'monospace', letterSpacing: '0.05em' }}>{promo.code}</strong></td>
                    <td>{promo.description || '—'}</td>
                    <td>
                      {promo.discountFixed > 0
                        ? `-${promo.discountFixed.toFixed(2)} €`
                        : `-${promo.discountPercent} %`}
                    </td>
                    <td>
                      {promo.usedCount} / {promo.maxUses > 0 ? promo.maxUses : '∞'}
                    </td>
                    <td style={{ color: isExpired ? '#f87171' : undefined }}>
                      {exp ? exp.toLocaleDateString('fr-FR') : 'Illimitée'}
                      {isExpired ? ' (expiré)' : ''}
                    </td>
                    <td>
                      <button
                        type="button"
                        className={`badge ${promo.active && !isExpired && !isExhausted ? 'badge-success' : 'badge-error'}`}
                        style={{ cursor: 'pointer', fontFamily: 'inherit' }}
                        onClick={() => void toggleActive(promo)}
                        title="Cliquer pour activer ou désactiver"
                      >
                        {!promo.active ? 'Inactif' : isExpired ? 'Expiré' : isExhausted ? 'Épuisé' : 'Actif'}
                      </button>
                    </td>
                    <td>
                      <div style={{ display: 'flex', gap: '6px' }}>
                        <button className="btn btn-outline" style={{ padding: '4px 8px' }} onClick={() => openEdit(promo)} title="Modifier">
                          <Pencil size={15} />
                        </button>
                        <button
                          className="btn btn-outline"
                          style={{ padding: '4px 8px', borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                          onClick={() => void handleDelete(promo)}
                          title="Supprimer"
                        >
                          <Trash2 size={15} />
                        </button>
                      </div>
                    </td>
                  </tr>
                );
              })}
              {filtered.length === 0 && (
                <tr>
                  <td colSpan={7} style={{ textAlign: 'center', padding: '24px', color: 'var(--text-secondary)' }}>
                    Aucun code promo trouvé.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        )}
      </div>

      {formOpen && (
        <div style={{ position: 'fixed', inset: 0, backgroundColor: 'rgba(0,0,0,0.75)', zIndex: 120, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '16px' }}>
          <form onSubmit={handleSave} className="glass-panel animate-fade-in" style={{ width: '100%', maxWidth: '500px', display: 'flex', flexDirection: 'column' }}>
            <div style={{ padding: '20px 24px', borderBottom: '1px solid var(--border-color)', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <h2 style={{ fontSize: '1.15rem' }}>{editingId ? 'Modifier le code promo' : 'Nouveau code promo'}</h2>
              <button type="button" onClick={() => setFormOpen(false)} style={{ background: 'none', border: 'none', color: 'var(--text-primary)', cursor: 'pointer' }}>
                <X size={24} />
              </button>
            </div>

            <div style={{ padding: '24px', display: 'flex', flexDirection: 'column', gap: '14px' }}>
              {error && (
                <div style={{ padding: '10px 12px', background: 'rgba(239,68,68,0.2)', border: '1px solid var(--error-color)', borderRadius: '8px', color: '#fca5a5', fontSize: '0.85rem' }}>
                  {error}
                </div>
              )}

              <div>
                <label style={labelStyle}>Code *</label>
                <input
                  className="input-field"
                  value={form.code}
                  onChange={(e) => setForm({ ...form, code: e.target.value.toUpperCase() })}
                  placeholder="EX: BIENVENUE10"
                  required
                />
              </div>

              <div>
                <label style={labelStyle}>Description</label>
                <input
                  className="input-field"
                  value={form.description}
                  onChange={(e) => setForm({ ...form, description: e.target.value })}
                  placeholder="Ex: -10% sur votre première course"
                />
              </div>

              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '12px' }}>
                <div>
                  <label style={labelStyle}>Type de réduction</label>
                  <select
                    className="input-field"
                    value={form.discountType}
                    onChange={(e) => setForm({ ...form, discountType: e.target.value as 'percent' | 'fixed' })}
                  >
                    <option value="percent">Pourcentage (%)</option>
                    <option value="fixed">Montant fixe (€)</option>
                  </select>
                </div>
                <div>
                  <label style={labelStyle}>Valeur *</label>
                  <input
                    type="number"
                    step="0.01"
                    min="0.01"
                    className="input-field"
                    value={form.discountValue}
                    onChange={(e) => setForm({ ...form, discountValue: e.target.value })}
                    required
                  />
                </div>
              </div>

              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '12px' }}>
                <div>
                  <label style={labelStyle}>Utilisations max (vide = illimité)</label>
                  <input
                    type="number"
                    min="1"
                    className="input-field"
                    value={form.maxUses}
                    onChange={(e) => setForm({ ...form, maxUses: e.target.value })}
                  />
                </div>
                <div>
                  <label style={labelStyle}>Date d'expiration</label>
                  <input
                    type="date"
                    className="input-field"
                    value={form.expiresAt}
                    onChange={(e) => setForm({ ...form, expiresAt: e.target.value })}
                  />
                </div>
              </div>

              <label style={{ display: 'inline-flex', alignItems: 'center', gap: '8px', cursor: 'pointer' }}>
                <input
                  type="checkbox"
                  checked={form.active}
                  onChange={(e) => setForm({ ...form, active: e.target.checked })}
                />
                Code promo actif
              </label>
            </div>

            <div style={{ padding: '16px 24px', borderTop: '1px solid var(--border-color)', background: 'rgba(0,0,0,0.2)', display: 'flex', justifyContent: 'flex-end', gap: '10px' }}>
              <button type="button" className="btn btn-outline" onClick={() => setFormOpen(false)}>Annuler</button>
              <button type="submit" className="btn btn-primary" disabled={saving}>
                {saving ? 'Enregistrement...' : editingId ? 'Enregistrer' : 'Créer'}
              </button>
            </div>
          </form>
        </div>
      )}
    </div>
  );
};
