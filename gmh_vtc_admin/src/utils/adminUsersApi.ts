import { addDoc, collection, serverTimestamp } from 'firebase/firestore';
import { getFunctions, httpsCallable } from 'firebase/functions';
import { auth, db } from '../firebase';

export type AdminUserType = 'driver' | 'client';

export interface DriverPayload {
  firstName: string;
  lastName: string;
  email: string;
  phone: string;
  vtcCardNumber: string;
  status: string;
  vehicle: string;
  vehicleDetails: {
    brand: string;
    model: string;
    registration: string;
    color?: string;
  };
  vehicleCategories: string[];
  bio: string;
  languages: string[];
  workingZone: string[];
  seniority: string;
  bannerPreset: string;
  stripeAccountId?: string;
  emailVerified?: boolean;
  password?: string;
}

export interface ClientPayload {
  firstName: string;
  lastName: string;
  email: string;
  phone: string;
  preferredLanguage: string;
  homeCity: string;
  bio: string;
  bannerPreset: string;
  referralCode?: string;
  emailVerified?: boolean;
  password?: string;
}

export interface AdminCreateUserResponse {
  uid: string;
  email: string;
  userType: AdminUserType;
  passwordGenerated: boolean;
  temporaryPassword?: string;
}

export interface AdminUpdateUserResponse {
  uid: string;
  email: string;
  userType: AdminUserType;
  authSynced: boolean;
  authWarning?: string;
}

export interface AdminSetDisabledResponse {
  uid: string;
  disabled: boolean;
  authSynced: boolean;
}

export interface AdminDeleteUserResponse {
  uid: string;
  deleted: boolean;
  authDeleted: boolean;
}

export interface AdminPushResponse {
  id: string;
  totalTokens: number;
  sentCount: number;
  failureCount: number;
  cleanedTokens?: number;
  status: 'sent' | 'partial' | 'failed' | 'no_tokens';
}

export type PushTarget =
  | 'all'
  | 'drivers'
  | 'approved_drivers'
  | 'pending_drivers'
  | 'clients'
  | 'user';

export interface AdminAccountRecord {
  uid: string;
  email: string;
  role: string;
  createdAt: number | null;
}

const getAdminFunctions = () => getFunctions(undefined, 'europe-west1');

export async function adminCreateUser(
  userType: 'driver',
  payload: DriverPayload
): Promise<AdminCreateUserResponse>;
export async function adminCreateUser(
  userType: 'client',
  payload: ClientPayload
): Promise<AdminCreateUserResponse>;
export async function adminCreateUser(
  userType: AdminUserType,
  payload: DriverPayload | ClientPayload
): Promise<AdminCreateUserResponse> {
  const call = httpsCallable<Record<string, unknown>, AdminCreateUserResponse>(
    getAdminFunctions(),
    'adminCreateUser'
  );
  const res = await call({ userType, ...payload });
  return res.data;
}

export async function adminUpdateUser(
  userType: 'driver',
  uid: string,
  payload: DriverPayload
): Promise<AdminUpdateUserResponse>;
export async function adminUpdateUser(
  userType: 'client',
  uid: string,
  payload: ClientPayload
): Promise<AdminUpdateUserResponse>;
export async function adminUpdateUser(
  userType: AdminUserType,
  uid: string,
  payload: DriverPayload | ClientPayload
): Promise<AdminUpdateUserResponse> {
  const call = httpsCallable<Record<string, unknown>, AdminUpdateUserResponse>(
    getAdminFunctions(),
    'adminUpdateUser'
  );
  const res = await call({ userType, uid, ...payload });
  return res.data;
}

export async function adminSetUserDisabled(
  userType: AdminUserType,
  uid: string,
  disabled: boolean
): Promise<AdminSetDisabledResponse> {
  const call = httpsCallable<Record<string, unknown>, AdminSetDisabledResponse>(
    getAdminFunctions(),
    'adminSetUserDisabled'
  );
  return (await call({ userType, uid, disabled })).data;
}

export async function adminDeleteUser(
  userType: AdminUserType,
  uid: string
): Promise<AdminDeleteUserResponse> {
  const call = httpsCallable<Record<string, unknown>, AdminDeleteUserResponse>(
    getAdminFunctions(),
    'adminDeleteUser'
  );
  return (await call({ userType, uid })).data;
}

export async function adminSendPushNotification(payload: {
  title: string;
  message: string;
  target: PushTarget;
  zone?: string;
  saveToInbox?: boolean;
  targetUserId?: string;
  targetUserType?: AdminUserType;
}): Promise<AdminPushResponse> {
  const call = httpsCallable<Record<string, unknown>, AdminPushResponse>(
    getAdminFunctions(),
    'adminSendPushNotification'
  );
  return (await call(payload)).data;
}

export async function adminListAdmins(): Promise<AdminAccountRecord[]> {
  const call = httpsCallable<Record<string, unknown>, { admins: AdminAccountRecord[] }>(
    getAdminFunctions(),
    'adminManageAdmins'
  );
  return (await call({ action: 'list' })).data.admins;
}

export async function adminAddAdmin(email: string): Promise<AdminAccountRecord> {
  const call = httpsCallable<Record<string, unknown>, AdminAccountRecord>(
    getAdminFunctions(),
    'adminManageAdmins'
  );
  return (await call({ action: 'add', email })).data;
}

export async function adminRemoveAdmin(uid: string): Promise<void> {
  const call = httpsCallable<Record<string, unknown>, unknown>(
    getAdminFunctions(),
    'adminManageAdmins'
  );
  await call({ action: 'remove', uid });
}

export async function logAdminAudit(
  action: string,
  targetType: string,
  targetId: string,
  details: Record<string, unknown> = {}
): Promise<void> {
  try {
    await addDoc(collection(db, 'audit_logs'), {
      action,
      targetType,
      targetId,
      details,
      adminUid: auth.currentUser?.uid || '',
      adminEmail: auth.currentUser?.email || '',
      createdAt: serverTimestamp(),
    });
  } catch (err) {
    console.warn('Audit log skipped:', err);
  }
}

export function formatAdminCallableError(err: unknown): string {
  const error = err as { code?: string; message?: string };
  if (error?.message && error.message !== 'internal' && error.message !== 'INTERNAL') {
    return error.message;
  }
  switch (error?.code) {
    case 'functions/already-exists':
      return 'Cette adresse e-mail est déjà utilisée.';
    case 'functions/invalid-argument':
      return 'Certains champs sont invalides ou manquants.';
    case 'functions/permission-denied':
      return 'Accès refusé : privilèges administrateur requis.';
    case 'functions/unauthenticated':
      return 'Session expirée : veuillez vous reconnecter.';
    case 'functions/not-found':
      return 'Fonction serveur ou ressource introuvable.';
    default:
      return 'Une erreur est survenue lors de la sauvegarde.';
  }
}

export function parseCsvList(input: string): string[] {
  return input
    .split(',')
    .map((item) => item.trim())
    .filter(Boolean);
}

export const BANNER_PRESETS = ['Bleu Minuit', 'Or Champagne', 'Émeraude', 'Obsidienne'];
