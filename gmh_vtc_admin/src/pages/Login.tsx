import React, { useState } from 'react';
import { useNavigate, Navigate } from 'react-router-dom';
import { sendPasswordResetEmail, signInWithEmailAndPassword, signOut } from 'firebase/auth';
import { auth } from '../firebase';
import { getAdminAccessError } from '../context/adminAuth';
import { useAuth } from '../context/authContextObject';
import { ShieldAlert, ShieldCheck } from 'lucide-react';

export const Login: React.FC = () => {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState('');
  const [success, setSuccess] = useState('');
  const [loading, setLoading] = useState(false);
  const navigate = useNavigate();
  const { currentUser, isAdmin, authError, clearAuthError } = useAuth();

  if (currentUser && isAdmin) {
    return <Navigate to="/" replace />;
  }

  const displayedError = error || authError;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    clearAuthError();
    setSuccess('');
    setLoading(true);

    try {
      const cred = await signInWithEmailAndPassword(auth, email.trim(), password);
      const accessError = await getAdminAccessError(cred.user);
      if (accessError) {
        setError(accessError);
        await signOut(auth);
        return;
      }
      navigate('/');
    } catch (err: unknown) {
      const code = (err as { code?: string })?.code;
      console.error(err);
      if (code === 'auth/too-many-requests') {
        setError('Trop de tentatives. Veuillez réessayer plus tard.');
      } else if (code === 'auth/user-disabled') {
        setError('Ce compte a été désactivé.');
      } else if (code === 'auth/network-request-failed') {
        setError('Erreur réseau. Vérifiez votre connexion Internet.');
      } else {
        setError('Identifiants incorrects ou erreur serveur.');
      }
    } finally {
      setLoading(false);
    }
  };

  return (
    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', minHeight: '100vh', padding: '16px' }}>
      <div className="glass-panel animate-fade-in" style={{ width: '100%', maxWidth: '400px', padding: '32px' }}>
        <div style={{ textAlign: 'center', marginBottom: '32px' }}>
          <h1 style={{ fontSize: '2rem', fontWeight: 'bold', color: 'var(--primary-color)', marginBottom: '8px' }}>GMH VTC</h1>
          <p style={{ color: 'var(--text-secondary)' }}>Portail administrateur</p>
        </div>

        {displayedError && (
          <div style={{ padding: '12px', backgroundColor: 'rgba(239, 68, 68, 0.2)', border: '1px solid var(--error-color)', borderRadius: '8px', color: '#fca5a5', marginBottom: '24px', display: 'flex', alignItems: 'center', gap: '8px' }}>
            <ShieldAlert size={20} />
            <span style={{ fontSize: '0.875rem' }}>{displayedError}</span>
          </div>
        )}

        {success && (
          <div style={{ padding: '12px', backgroundColor: 'rgba(16, 185, 129, 0.2)', border: '1px solid var(--success-color)', borderRadius: '8px', color: '#6ee7b7', marginBottom: '24px', display: 'flex', alignItems: 'center', gap: '8px' }}>
            <ShieldCheck size={20} />
            <span style={{ fontSize: '0.875rem' }}>{success}</span>
          </div>
        )}

        <form onSubmit={handleSubmit} style={{ display: 'flex', flexDirection: 'column', gap: '20px' }}>
          <div>
            <label style={{ display: 'block', marginBottom: '8px', color: 'var(--text-secondary)', fontSize: '0.875rem' }}>Adresse e-mail</label>
            <input
              type="email"
              className="input-field"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              placeholder="admin@gmhvtc.fr"
              required
            />
          </div>
          <div>
            <label style={{ display: 'block', marginBottom: '8px', color: 'var(--text-secondary)', fontSize: '0.875rem' }}>Mot de passe</label>
            <input
              type="password"
              className="input-field"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              placeholder="••••••••"
              required
            />
          </div>
          <button type="submit" className="btn btn-primary" style={{ marginTop: '8px' }} disabled={loading}>
            {loading ? 'Connexion...' : 'Se connecter'}
          </button>
          <button
            type="button"
            style={{ background: 'none', border: 'none', color: 'var(--primary-color)', cursor: 'pointer', fontSize: '0.85rem', textAlign: 'center' }}
            disabled={loading}
            onClick={async () => {
              setError('');
              setSuccess('');
              const target = email.trim();
              if (!target) {
                setError("Saisissez votre adresse e-mail ci-dessus avant de demander une réinitialisation.");
                return;
              }
              setLoading(true);
              try {
                await sendPasswordResetEmail(auth, target);
                setSuccess('E-mail de réinitialisation envoyé (si le compte existe).');
              } catch {
                setError("Impossible d'envoyer l'e-mail de réinitialisation.");
              } finally {
                setLoading(false);
              }
            }}
          >
            Mot de passe oublié ?
          </button>
        </form>
      </div>
    </div>
  );
};
