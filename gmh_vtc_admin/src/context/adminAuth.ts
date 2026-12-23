import { doc, getDoc } from 'firebase/firestore';
import type { User } from 'firebase/auth';
import { db } from '../firebase';

export const allowedAdminEmails = [
  'admin@gmhvtc.com',
  'admin@gmhvtc.fr',
  'hakim@gmhvtc.com',
  'admin@gmhmotors.fr',
  'admin@gmh.fr',
  'contact@gmhmotors.fr',
];

export async function getAdminAccessError(user: User): Promise<string | null> {
  const email = user.email?.toLowerCase();
  if (user.emailVerified && email && allowedAdminEmails.includes(email)) {
    return null;
  }

  try {
    const adminDoc = await getDoc(doc(db, 'admins', user.uid));
    if (adminDoc.exists() && adminDoc.data()?.role === 'admin') {
      return null;
    }
  } catch {
    // Fall through to explicit error message below.
  }

  if (email && allowedAdminEmails.includes(email) && !user.emailVerified) {
    return "L'adresse e-mail de ce compte administrateur n'est pas vérifiée dans Firebase Auth.";
  }
  return "Ce compte n'est pas autorisé à accéder au portail administrateur.";
}
