import React, { useEffect, useState } from 'react';
import { onAuthStateChanged, signOut, type User } from 'firebase/auth';
import { auth } from '../firebase';
import { getAdminAccessError } from './adminAuth';
import { AuthContext } from './authContextObject';

export const AuthProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [currentUser, setCurrentUser] = useState<User | null>(null);
  const [loading, setLoading] = useState(true);
  const [isAdmin, setIsAdmin] = useState(false);
  const [authError, setAuthError] = useState<string | null>(null);

  useEffect(() => {
    const unsubscribe = onAuthStateChanged(auth, async (user) => {
      setCurrentUser(user);

      if (user) {
        const accessError = await getAdminAccessError(user);
        if (!accessError) {
          setAuthError(null);
          setIsAdmin(true);
        } else {
          setAuthError(accessError);
          setIsAdmin(false);
          await signOut(auth);
        }
      } else {
        setIsAdmin(false);
      }

      setLoading(false);
    });

    return unsubscribe;
  }, []);

  const clearAuthError = () => setAuthError(null);

  const logout = async () => {
    setAuthError(null);
    await signOut(auth);
  };

  return (
    <AuthContext.Provider value={{ currentUser, loading, isAdmin, authError, clearAuthError, logout }}>
      {!loading && children}
    </AuthContext.Provider>
  );
};
