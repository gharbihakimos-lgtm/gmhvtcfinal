import React, { useCallback, useEffect, useState } from 'react';
import {
  collection,
  getDocs,
  onSnapshot,
  doc,
  writeBatch,
  serverTimestamp,
  query,
  where,
  updateDoc,
} from 'firebase/firestore';
import { getFunctions, httpsCallable } from 'firebase/functions';
import { db } from '../firebase';
import { useToast } from '../context/ToastContext';
import {
  ShieldCheck,
  ShieldAlert,
  FileText,
  Search,
  X,
  User,
  Phone,
  Mail,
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
  logAdminAudit,
  parseCsvList,
  type DriverPayload,
} from '../utils/adminUsersApi';
import { downloadCsv } from '../utils/exportCsv';
import { isDateStringExpired, parseMoney, toDateSafe } from '../utils/firestoreDate';
import { formatAddress } from '../utils/formatAddress';
import { getRideStatusBadgeClass, getRideStatusLabel } from '../utils/rideStatus';

interface VehicleDetails {
  brand?: string;
  model?: string;
  registration?: string;
  color?: string;
}

interface DocumentReview {
  status?: 'pending' | 'approved' | 'rejected';
  reason?: string;
  expiresAt?: string;
}

interface Driver {
  id: string;
  firstName: string;
  lastName: string;
  email: string;
  status: string;
  disabled?: boolean;
  phone: string;
  vtcCardNumber: string;
  bio: string;
  languages: string[];
  workingZone: string[];
  seniority: string;
  bannerPreset: string;
  stripeAccountId: string;
  documents?: Record<string, string | undefined>;
  documentReviews?: Record<string, DocumentReview>;
  vehicle?: string;
  vehicleDetails?: VehicleDetails;
  vehicleCategories: string[];
}

interface DriverStripeAdminStatus {
  connected: boolean;
  accountId: string | null;
  detailsSubmitted: boolean;
  hasBankAccount: boolean;
  payoutsEnabled: boolean;
  bankName: string | null;
  bankLast4: string | null;
  payoutScheduleInterval: string | null;
  availableEur: number;
  pendingEur: number;
  requirementsDue?: string[];
}

interface DriverVehicle {
  id: string;
  brand: string;
  model: string;
  registration: string;
  category: string;
  status: 'pending' | 'approved' | 'rejected';
  documents: Record<string, string>;
}

interface SelfieCheck {
  id: string;
  imageUrl: string;
  status: 'pending' | 'approved' | 'rejected';
  platform: string;
  createdAtMs: number;
  createdAtLabel: string;
}

interface DriverRideSummary {
  id: string;
  date: string;
  pickup: string;
  destination: string;
  price: number;
  status: string;
}

interface DriverFormState {
  firstName: string;
  lastName: string;
  email: string;
  phone: string;
  vtcCardNumber: string;
  status: string;
  vehicle: string;
  brand: string;
  model: string;
  registration: string;
  color: string;
  vehicleCategories: string[];
  bio: string;
  languagesText: string;
  workingZoneText: string;
  seniority: string;
  bannerPreset: string;
  stripeAccountId: string;
  password: string;
  emailVerifiedMode: 'keep' | 'verified' | 'unverified';
}

const VEHICLE_CATEGORIES = ['Éco', 'Élec', 'Confort', 'Premium', 'Van'];

const DOC_LABELS: Record<string, string> = {
  id_recto: "Pièce d'identité (recto)",
  id_verso: "Pièce d'identité (verso)",
  photo: 'Photo de profil',
  vtc_recto: 'Carte VTC (recto)',
  vtc_verso: 'Carte VTC (verso)',
  license_recto: 'Permis de conduire (recto)',
  license_verso: 'Permis de conduire (verso)',
  rir: "Relevé d'information (RIR)",
  carte_grise: 'Carte grise',
  assurance: 'Assurance',
  car_photo: 'Photo du véhicule',
};

function isPdfUrl(url: string): boolean {
  return /\.pdf(\?|$)/i.test(url);
}

const emptyDriverForm = (): DriverFormState => ({
  firstName: '',
  lastName: '',
  email: '',
  phone: '',
  vtcCardNumber: '',
  status: 'approved',
  vehicle: 'Berline',
  brand: '',
  model: '',
  registration: '',
  color: '',
  vehicleCategories: [],
  bio: 'Chauffeur professionnel GMH VTC.',
  languagesText: 'Français',
  workingZoneText: 'Rennes',
  seniority: 'Nouveau',
  bannerPreset: 'Bleu Minuit',
  stripeAccountId: '',
  password: '',
  emailVerifiedMode: 'unverified',
});

const driverToForm = (driver: Driver): DriverFormState => ({
  firstName: driver.firstName,
  lastName: driver.lastName,
  email: driver.email,
  phone: driver.phone,
  vtcCardNumber: driver.vtcCardNumber,
  status: driver.status || 'pending_approval',
  vehicle: driver.vehicle || '',
  brand: driver.vehicleDetails?.brand || '',
  model: driver.vehicleDetails?.model || '',
  registration: driver.vehicleDetails?.registration || '',
  color: driver.vehicleDetails?.color || '',
  vehicleCategories: [...driver.vehicleCategories],
  bio: driver.bio,
  languagesText: driver.languages.join(', '),
  workingZoneText: driver.workingZone.join(', '),
  seniority: driver.seniority,
  bannerPreset: driver.bannerPreset || 'Bleu Minuit',
  stripeAccountId: driver.stripeAccountId,
  password: '',
  emailVerifiedMode: 'keep',
});

const labelStyle: React.CSSProperties = {
  display: 'block',
  fontSize: '0.8rem',
  color: 'var(--text-secondary)',
  marginBottom: '6px',
};

function hasExpiringOrExpiredDoc(driver: Driver): boolean {
  const reviews = driver.documentReviews || {};
  const today = new Date();
  const in30Days = new Date(today.getTime() + 30 * 24 * 60 * 60 * 1000);
  const cutoff = in30Days.toISOString().split('T')[0];
  return Object.values(reviews).some((rev) => {
    if (!rev?.expiresAt) return false;
    return isDateStringExpired(rev.expiresAt) || rev.expiresAt <= cutoff;
  });
}

export const Drivers: React.FC = () => {
  const { showToast } = useToast();
  const [drivers, setDrivers] = useState<Driver[]>([]);
  const [loading, setLoading] = useState(true);
  const [searchTerm, setSearchTerm] = useState('');
  const [statusFilter, setStatusFilter] = useState<'all' | 'pending' | 'approved' | 'suspended' | 'expiring_docs' | 'no_stripe'>('all');
  const [selectedDriver, setSelectedDriver] = useState<Driver | null>(null);
  const [savingCategories, setSavingCategories] = useState(false);

  const [driverRides, setDriverRides] = useState<DriverRideSummary[]>([]);
  const [loadingDriverRides, setLoadingDriverRides] = useState(false);

  const [driverVehicles, setDriverVehicles] = useState<DriverVehicle[]>([]);
  const [selfieChecks, setSelfieChecks] = useState<SelfieCheck[]>([]);
  const [savingSelfieId, setSavingSelfieId] = useState<string | null>(null);
  const [requestingSelfie, setRequestingSelfie] = useState(false);
  const [savingVehicleId, setSavingVehicleId] = useState<string | null>(null);

  const [stripeStatus, setStripeStatus] = useState<DriverStripeAdminStatus | null>(null);
  const [loadingStripeStatus, setLoadingStripeStatus] = useState(false);
  const [stripeActionBusy, setStripeActionBusy] = useState(false);
  const [stripeError, setStripeError] = useState('');

  const [docReviewsDraft, setDocReviewsDraft] = useState<Record<string, DocumentReview>>({});
  const [savingDocKey, setSavingDocKey] = useState<string | null>(null);
  const [docFeedback, setDocFeedback] = useState('');

  const [formOpen, setFormOpen] = useState(false);
  const [editingDriverId, setEditingDriverId] = useState<string | null>(null);
  const [form, setForm] = useState<DriverFormState>(emptyDriverForm());
  const [formError, setFormError] = useState('');
  const [savingForm, setSavingForm] = useState(false);

  const [createdInfo, setCreatedInfo] = useState<{
    email: string;
    temporaryPassword?: string;
  } | null>(null);
  const [copiedPwd, setCopiedPwd] = useState(false);

  const fetchDrivers = useCallback(() => {
    setLoading(true);
    return onSnapshot(collection(db, 'drivers'), (snap) => {
      const list: Driver[] = [];
      snap.forEach((docSnap) => {
        const data = docSnap.data();
        list.push({
          id: docSnap.id,
          firstName: data.firstName || '',
          lastName: data.lastName || '',
          email: data.email || '',
          status: data.status || 'pending_approval',
          disabled: data.disabled === true,
          phone: data.phone || '',
          vtcCardNumber: data.vtcCardNumber || '',
          bio: data.bio || '',
          languages: Array.isArray(data.languages) ? data.languages : [],
          workingZone: Array.isArray(data.workingZone) ? data.workingZone : [],
          seniority: data.seniority || '',
          bannerPreset: data.bannerPreset || 'Bleu Minuit',
          stripeAccountId: data.stripeAccountId || '',
          documents: data.documents,
          documentReviews: data.documentReviews || {},
          vehicle: data.vehicle || '',
          vehicleDetails: data.vehicleDetails || undefined,
          vehicleCategories: Array.isArray(data.vehicleCategories) ? data.vehicleCategories : [],
        });
      });
      setDrivers(list);
      setSelectedDriver((prev) => (prev ? list.find((d) => d.id === prev.id) || null : null));
      setLoading(false);
    }, (err) => {
      console.error(err);
      setLoading(false);
    });
  }, []);

  useEffect(() => {
    let unsubscribe: (() => void) | undefined;
    let active = true;
    void Promise.resolve().then(() => {
      if (active) unsubscribe = fetchDrivers();
    });
    return () => {
      active = false;
      unsubscribe?.();
    };
  }, [fetchDrivers]);

  const loadDriverStripeStatus = useCallback(async (driverId: string) => {
    setLoadingStripeStatus(true);
    setStripeError('');
    try {
      const call = httpsCallable<{ driverId: string }, DriverStripeAdminStatus>(
        getFunctions(undefined, 'europe-west1'),
        'getDriverStripeAdminStatus',
      );
      const res = await call({ driverId });
      setStripeStatus(res.data);
    } catch (err) {
      setStripeStatus(null);
      setStripeError(formatAdminCallableError(err));
    } finally {
      setLoadingStripeStatus(false);
    }
  }, []);

  const handleUpdatePayoutSchedule = async (interval: 'manual' | 'daily') => {
    if (!selectedDriver) return;
    setStripeActionBusy(true);
    setStripeError('');
    try {
      const call = httpsCallable<{ driverId: string; interval: 'manual' | 'daily' }, { interval: string }>(
        getFunctions(undefined, 'europe-west1'),
        'updateDriverPayoutSchedule',
      );
      await call({ driverId: selectedDriver.id, interval });
      showToast(
        interval === 'manual'
          ? 'Mode de versement passé en manuel (sur bouton).'
          : 'Mode de versement passé en automatique (quotidien).',
        'success',
      );
      await loadDriverStripeStatus(selectedDriver.id);
    } catch (err) {
      setStripeError(formatAdminCallableError(err));
    } finally {
      setStripeActionBusy(false);
    }
  };

  const handleTriggerDriverPayout = async () => {
    if (!selectedDriver || !stripeStatus) return;
    if (stripeStatus.availableEur <= 0) return;
    if (!window.confirm(
      `Lancer un virement bancaire Stripe de ${stripeStatus.availableEur.toFixed(2)} € vers le RIB du chauffeur ${selectedDriver.firstName} ${selectedDriver.lastName} ?`,
    )) return;
    setStripeActionBusy(true);
    setStripeError('');
    try {
      const call = httpsCallable<
        { driverId: string; amountEur: number },
        { payoutId: string; amountEur: number; status: string }
      >(
        getFunctions(undefined, 'europe-west1'),
        'triggerDriverStripePayout',
      );
      const res = await call({ driverId: selectedDriver.id, amountEur: stripeStatus.availableEur });
      showToast(`Virement lancé (${res.data.amountEur.toFixed(2)} € · ${res.data.status}).`, 'success');
      await loadDriverStripeStatus(selectedDriver.id);
    } catch (err) {
      setStripeError(formatAdminCallableError(err));
    } finally {
      setStripeActionBusy(false);
    }
  };

  useEffect(() => {
    if (!selectedDriver) return;
    const unsub = onSnapshot(
      collection(db, 'drivers', selectedDriver.id, 'vehicles'),
      (snap) => {
        setDriverVehicles(
          snap.docs.map((d) => {
            const data = d.data();
            return {
              id: d.id,
              brand: data.brand || '',
              model: data.model || '',
              registration: data.registration || '',
              category: data.category || 'Éco',
              status: data.status === 'approved' ? 'approved' : (data.status === 'rejected' ? 'rejected' : 'pending'),
              documents: (data.documents && typeof data.documents === 'object') ? data.documents : {},
            };
          })
        );
      },
      () => setDriverVehicles([])
    );
    return () => {
      unsub();
      setDriverVehicles([]);
    };
  }, [selectedDriver]);

  useEffect(() => {
    if (!selectedDriver) return;
    const unsub = onSnapshot(
      collection(db, 'drivers', selectedDriver.id, 'selfie_checks'),
      (snap) => {
        const items: SelfieCheck[] = snap.docs.map((d) => {
          const data = d.data();
          const dt = toDateSafe(data.createdAt);
          return {
            id: d.id,
            imageUrl: typeof data.imageUrl === 'string' ? data.imageUrl : '',
            status: data.status === 'approved' ? 'approved' : (data.status === 'rejected' ? 'rejected' : 'pending'),
            platform: typeof data.platform === 'string' ? data.platform : '',
            createdAtMs: dt ? dt.getTime() : 0,
            createdAtLabel: dt ? dt.toLocaleString('fr-FR') : 'Date inconnue',
          };
        });
        items.sort((a, b) => b.createdAtMs - a.createdAtMs);
        setSelfieChecks(items);
      },
      () => setSelfieChecks([])
    );
    return () => {
      unsub();
      setSelfieChecks([]);
    };
  }, [selectedDriver]);

  const handleReviewSelfie = async (checkId: string, status: 'approved' | 'rejected') => {
    if (!selectedDriver) return;
    setSavingSelfieId(checkId);
    try {
      await updateDoc(doc(db, 'drivers', selectedDriver.id, 'selfie_checks', checkId), {
        status,
        reviewedAt: serverTimestamp(),
      });
    } finally {
      setSavingSelfieId(null);
    }
  };

  const handleRequestSelfieNow = async () => {
    if (!selectedDriver) return;
    setRequestingSelfie(true);
    try {
      await updateDoc(doc(db, 'drivers', selectedDriver.id), {
        nextSelfieCheckDueAt: new Date(),
      });
      setDocFeedback('Un contrôle selfie sera demandé au chauffeur à sa prochaine mise en ligne.');
    } finally {
      setRequestingSelfie(false);
    }
  };

  const handleReviewVehicle = async (
    vehicle: DriverVehicle,
    status: 'approved' | 'rejected',
    category: string
  ) => {
    if (!selectedDriver) return;
    setSavingVehicleId(vehicle.id);
    try {
      const batch = writeBatch(db);
      batch.update(doc(db, 'drivers', selectedDriver.id, 'vehicles', vehicle.id), {
        status,
        category,
        updatedAt: serverTimestamp(),
      });
      if (status === 'approved' && !selectedDriver.vehicleCategories.includes(category)) {
        const nextCats = [...selectedDriver.vehicleCategories, category];
        batch.update(doc(db, 'drivers', selectedDriver.id), {
          vehicleCategories: nextCats,
          updatedAt: serverTimestamp(),
        });
      }
      await batch.commit();
      await logAdminAudit(`vehicle_${status}`, 'driver_vehicle', `${selectedDriver.id}/${vehicle.id}`, {
        category,
        registration: vehicle.registration,
      });
      showToast(
        status === 'approved'
          ? `Véhicule ${vehicle.brand} ${vehicle.model} validé (${category}).`
          : `Véhicule ${vehicle.brand} ${vehicle.model} refusé.`,
        status === 'approved' ? 'success' : 'error'
      );
    } catch (err) {
      console.error(err);
      showToast("Impossible de mettre à jour ce véhicule.", 'error');
    } finally {
      setSavingVehicleId(null);
    }
  };

  const openDriverDossier = (driver: Driver) => {
    setSelectedDriver(driver);
    setDocReviewsDraft(driver.documentReviews || {});
    setDocFeedback('');
    setStripeStatus(null);
    setStripeError('');
    if (driver.stripeAccountId) {
      void loadDriverStripeStatus(driver.id);
    }
    setDriverRides([]);
    setLoadingDriverRides(true);
    void getDocs(query(collection(db, 'rides'), where('driverId', '==', driver.id)))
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
        setDriverRides(list);
      })
      .catch((err) => {
        console.error('Error loading driver rides:', err);
        setDriverRides([]);
      })
      .finally(() => setLoadingDriverRides(false));
  };

  const openCreateModal = () => {
    setEditingDriverId(null);
    setForm(emptyDriverForm());
    setFormError('');
    setFormOpen(true);
  };

  const openEditModal = (driver: Driver) => {
    setEditingDriverId(driver.id);
    setForm(driverToForm(driver));
    setFormError('');
    setFormOpen(true);
  };

  const closeFormModal = () => {
    if (savingForm) return;
    setFormOpen(false);
    setFormError('');
  };

  const toggleFormCategory = (category: string) => {
    setForm((prev) => ({
      ...prev,
      vehicleCategories: prev.vehicleCategories.includes(category)
        ? prev.vehicleCategories.filter((c) => c !== category)
        : [...prev.vehicleCategories, category],
    }));
  };

  const handleSaveDriver = async (e: React.FormEvent) => {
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

    const languages = parseCsvList(form.languagesText);
    const workingZone = parseCsvList(form.workingZoneText);
    const vehicleDetails: DriverPayload['vehicleDetails'] = {
      brand: form.brand.trim(),
      model: form.model.trim(),
      registration: form.registration.trim(),
      ...(form.color.trim() ? { color: form.color.trim() } : {}),
    };

    const payload: DriverPayload = {
      firstName: form.firstName.trim(),
      lastName: form.lastName.trim(),
      email,
      phone: form.phone.trim(),
      vtcCardNumber: form.vtcCardNumber.trim(),
      status: form.status,
      vehicle: form.vehicle.trim(),
      vehicleDetails,
      vehicleCategories: form.vehicleCategories,
      bio: form.bio.trim(),
      languages: languages.length ? languages : ['Français'],
      workingZone: workingZone.length ? workingZone : ['Rennes'],
      seniority: form.seniority.trim(),
      bannerPreset: form.bannerPreset,
      stripeAccountId: form.stripeAccountId.trim(),
      ...(form.password.trim() ? { password: form.password.trim() } : {}),
      ...(form.emailVerifiedMode === 'verified'
        ? { emailVerified: true }
        : form.emailVerifiedMode === 'unverified'
          ? { emailVerified: false }
          : {}),
    };

    setSavingForm(true);
    try {
      if (editingDriverId) {
        const res = await adminUpdateUser('driver', editingDriverId, payload);
        await fetchDrivers();
        setFormOpen(false);
        if (res.authWarning) {
          alert(`Profil chauffeur mis à jour.\n\nAttention : ${res.authWarning}`);
        } else {
          alert('Profil chauffeur mis à jour avec succès.');
        }
      } else {
        const res = await adminCreateUser('driver', payload);
        await fetchDrivers();
        setFormOpen(false);
        if (res.passwordGenerated && res.temporaryPassword) {
          setCopiedPwd(false);
          setCreatedInfo({ email: res.email, temporaryPassword: res.temporaryPassword });
        } else {
          alert(`Chauffeur créé avec succès (${res.email}).`);
        }
      }
    } catch (error) {
      console.error('Erreur sauvegarde chauffeur:', error);
      setFormError(formatAdminCallableError(error));
    } finally {
      setSavingForm(false);
    }
  };

  const toggleVehicleCategory = (category: string) => {
    if (!selectedDriver) return;
    const categories = selectedDriver.vehicleCategories.includes(category)
      ? selectedDriver.vehicleCategories.filter((item) => item !== category)
      : [...selectedDriver.vehicleCategories, category];
    setSelectedDriver({ ...selectedDriver, vehicleCategories: categories });
  };

  const saveVehicleCategories = async () => {
    if (!selectedDriver) return;
    setSavingCategories(true);
    try {
      const batch = writeBatch(db);
      batch.update(doc(db, 'drivers', selectedDriver.id), {
        vehicleCategories: selectedDriver.vehicleCategories,
        updatedAt: serverTimestamp(),
      });
      batch.set(
        doc(db, 'driver_public', selectedDriver.id),
        {
          vehicleCategories: selectedDriver.vehicleCategories,
          updatedAt: serverTimestamp(),
        },
        { merge: true }
      );
      await batch.commit();
      await logAdminAudit('driver_categories_updated', 'driver', selectedDriver.id, {
        vehicleCategories: selectedDriver.vehicleCategories,
      });
      setDrivers((prev) =>
        prev.map((driver) =>
          driver.id === selectedDriver.id
            ? { ...driver, vehicleCategories: selectedDriver.vehicleCategories }
            : driver
        )
      );
      alert('Catégories de courses enregistrées.');
    } catch (error) {
      console.error('Erreur catégories chauffeur:', error);
      alert("Impossible d'enregistrer les catégories de courses.");
    } finally {
      setSavingCategories(false);
    }
  };

  const saveDocumentReview = async (docKey: string, reviewOverride?: Partial<DocumentReview>) => {
    if (!selectedDriver) return;
    setSavingDocKey(docKey);
    setDocFeedback('');
    const current = docReviewsDraft[docKey] || {};
    const merged: DocumentReview = {
      status: reviewOverride?.status ?? current.status ?? 'pending',
      reason: reviewOverride?.reason ?? current.reason ?? '',
      expiresAt: reviewOverride?.expiresAt ?? current.expiresAt ?? '',
    };
    try {
      await updateDoc(doc(db, 'drivers', selectedDriver.id), {
        [`documentReviews.${docKey}`]: merged,
        updatedAt: serverTimestamp(),
      });
      await logAdminAudit('driver_document_reviewed', 'driver', selectedDriver.id, {
        docKey,
        ...merged,
      });
      const updatedMap = { ...docReviewsDraft, [docKey]: merged };
      setDocReviewsDraft(updatedMap);
      setDrivers((prev) =>
        prev.map((d) => (d.id === selectedDriver.id ? { ...d, documentReviews: updatedMap } : d))
      );
      setSelectedDriver({ ...selectedDriver, documentReviews: updatedMap });
      setDocFeedback(
        `${DOC_LABELS[docKey] || docKey} enregistré (${merged.status === 'approved' ? 'validé' : merged.status === 'rejected' ? 'refusé' : 'à vérifier'}).`
      );
    } catch (err) {
      console.error(err);
      alert("Impossible d'enregistrer la validation du document.");
    } finally {
      setSavingDocKey(null);
    }
  };

  const updateStatus = async (id: string, newStatus: string): Promise<boolean> => {
    const targetDriver = drivers.find((d) => d.id === id) || selectedDriver;
    if (
      newStatus === 'approved' &&
      (!targetDriver || targetDriver.vehicleCategories.length === 0)
    ) {
      alert(
        'Veuillez cocher et enregistrer au moins une catégorie de véhicule (ex. Éco) avant de valider ce chauffeur.'
      );
      return false;
    }
    try {
      const batch = writeBatch(db);
      batch.update(doc(db, 'drivers', id), {
        status: newStatus,
        approved: newStatus === 'approved',
        ...(newStatus === 'approved' ? { docsExpiredSuspended: false, expiredDocumentKeys: [] } : {}),
        updatedAt: serverTimestamp(),
      });
      await batch.commit();
      await logAdminAudit('driver_status_changed', 'driver', id, { status: newStatus });
      setDrivers((prev) => prev.map((d) => (d.id === id ? { ...d, status: newStatus } : d)));
      if (selectedDriver && selectedDriver.id === id) {
        setSelectedDriver({ ...selectedDriver, status: newStatus });
      }
      alert(`Statut mis à jour avec succès : ${newStatus === 'approved' ? 'Validé' : 'Suspendu'}`);
      return true;
    } catch (error) {
      console.error('Erreur de mise à jour:', error);
      alert('Erreur lors de la mise à jour du statut.');
      return false;
    }
  };

  const handleToggleDisabled = async (driver: Driver) => {
    const nextDisabled = !driver.disabled;
    const msg = nextDisabled
      ? `Désactiver le compte Auth de ${driver.firstName} ${driver.lastName} ? Il ne pourra plus se connecter.`
      : `Réactiver le compte Auth de ${driver.firstName} ${driver.lastName} ?`;
    if (!window.confirm(msg)) return;
    try {
      await adminSetUserDisabled('driver', driver.id, nextDisabled);
      await fetchDrivers();
      showToast(nextDisabled ? 'Compte désactivé.' : 'Compte réactivé.', 'success');
    } catch (err) {
      showToast(formatAdminCallableError(err), 'error');
    }
  };

  const handleDeleteDriver = async (driver: Driver) => {
    if (!window.confirm(`Supprimer DÉFINITIVEMENT le chauffeur ${driver.firstName} ${driver.lastName} (${driver.email}) de Firebase Auth et Firestore ?`)) {
      return;
    }
    try {
      await adminDeleteUser('driver', driver.id);
      setSelectedDriver(null);
      await fetchDrivers();
      showToast('Chauffeur supprimé.', 'success');
    } catch (err) {
      showToast(formatAdminCallableError(err), 'error');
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

  const counts = {
    all: drivers.length,
    pending: drivers.filter((d) => d.status === 'pending' || d.status === 'pending_approval').length,
    approved: drivers.filter((d) => d.status === 'approved').length,
    suspended: drivers.filter((d) => d.status === 'suspended').length,
    expiringDocs: drivers.filter(hasExpiringOrExpiredDoc).length,
    noStripe: drivers.filter((d) => !d.stripeAccountId).length,
  };

  const term = searchTerm.toLowerCase();
  const filteredDrivers = drivers.filter((d) => {
    if (statusFilter === 'pending' && d.status !== 'pending' && d.status !== 'pending_approval') return false;
    if (statusFilter === 'approved' && d.status !== 'approved') return false;
    if (statusFilter === 'suspended' && d.status !== 'suspended') return false;
    if (statusFilter === 'expiring_docs' && !hasExpiringOrExpiredDoc(d)) return false;
    if (statusFilter === 'no_stripe' && Boolean(d.stripeAccountId)) return false;
    return (
      `${d.firstName} ${d.lastName}`.toLowerCase().includes(term) ||
      d.email.toLowerCase().includes(term) ||
      d.phone.toLowerCase().includes(term) ||
      d.id.toLowerCase().includes(term)
    );
  });

  const exportDriversCsv = () => {
    downloadCsv(
      'chauffeurs-gmh-vtc.csv',
      ['ID', 'Prénom', 'Nom', 'E-mail', 'Téléphone', 'Statut', 'Carte VTC', 'Véhicule', 'Immatriculation', 'Catégories', 'Zones', 'Stripe Connect'],
      filteredDrivers.map((d) => [
        d.id,
        d.firstName,
        d.lastName,
        d.email,
        d.phone,
        d.status,
        d.vtcCardNumber,
        d.vehicle || '',
        d.vehicleDetails?.registration || '',
        d.vehicleCategories.join(', '),
        d.workingZone.join(', '),
        d.stripeAccountId,
      ])
    );
  };

  const completedDriverRides = driverRides.filter((r) => r.status === 'completed');
  const driverTotalRevenue = completedDriverRides.reduce((sum, r) => sum + r.price, 0);

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '16px', gap: '12px', flexWrap: 'wrap' }}>
        <h3 style={{ fontSize: '1.25rem', fontWeight: '500' }}>Liste des chauffeurs ({filteredDrivers.length})</h3>

        <div style={{ display: 'flex', gap: '10px', alignItems: 'center', flexWrap: 'wrap' }}>
          <div style={{ display: 'flex', alignItems: 'center', background: 'rgba(15, 23, 42, 0.6)', border: '1px solid var(--border-color)', borderRadius: '8px', padding: '0 12px', width: '260px' }}>
            <Search size={18} color="var(--text-secondary)" />
            <input
              type="text"
              placeholder="Rechercher un chauffeur..."
              style={{ background: 'transparent', border: 'none', color: 'var(--text-primary)', padding: '9px', width: '100%', outline: 'none' }}
              value={searchTerm}
              onChange={(e) => setSearchTerm(e.target.value)}
            />
          </div>
          <button className="btn btn-outline" onClick={exportDriversCsv}>
            <Download size={16} /> Export CSV
          </button>
          <button className="btn btn-primary" onClick={openCreateModal}>
            <Plus size={18} /> Ajouter un chauffeur
          </button>
        </div>
      </div>

      <div className="tab-bar" style={{ marginBottom: '18px' }}>
        <button className={`tab-btn ${statusFilter === 'all' ? 'active' : ''}`} onClick={() => setStatusFilter('all')}>
          Tous ({counts.all})
        </button>
        <button className={`tab-btn ${statusFilter === 'pending' ? 'active' : ''}`} onClick={() => setStatusFilter('pending')}>
          En attente ({counts.pending})
        </button>
        <button className={`tab-btn ${statusFilter === 'approved' ? 'active' : ''}`} onClick={() => setStatusFilter('approved')}>
          Validés ({counts.approved})
        </button>
        <button className={`tab-btn ${statusFilter === 'suspended' ? 'active' : ''}`} onClick={() => setStatusFilter('suspended')}>
          Suspendus ({counts.suspended})
        </button>
        <button className={`tab-btn ${statusFilter === 'expiring_docs' ? 'active' : ''}`} onClick={() => setStatusFilter('expiring_docs')}>
          Docs expirés / &lt;30j ({counts.expiringDocs})
        </button>
        <button className={`tab-btn ${statusFilter === 'no_stripe' ? 'active' : ''}`} onClick={() => setStatusFilter('no_stripe')}>
          Sans Stripe ({counts.noStripe})
        </button>
      </div>

      <div className="glass-panel table-container">
        {loading ? (
          <div style={{ padding: '40px', textAlign: 'center', color: 'var(--text-secondary)' }}>Chargement des chauffeurs...</div>
        ) : (
          <table>
            <thead>
              <tr>
                <th>Nom complet</th>
                <th>E-mail</th>
                <th>Téléphone</th>
                <th>Catégories</th>
                <th>Statut</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {filteredDrivers.map((driver) => (
                <tr key={driver.id} onClick={() => openDriverDossier(driver)} style={{ cursor: 'pointer' }}>
                  <td>
                    <div style={{ fontWeight: '500' }}>{driver.firstName} {driver.lastName}</div>
                    <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>
                      ID : {driver.id.slice(0, 8)}... {driver.disabled ? '· Auth désactivé' : ''}
                    </div>
                  </td>
                  <td>{driver.email}</td>
                  <td>{driver.phone}</td>
                  <td>{driver.vehicleCategories.length ? driver.vehicleCategories.join(', ') : 'À configurer'}</td>
                  <td>
                    {driver.status === 'approved' ? (
                      <span className="badge badge-success">Validé</span>
                    ) : driver.status === 'pending' || driver.status === 'pending_approval' ? (
                      <span className="badge badge-warning">En attente</span>
                    ) : (
                      <span className="badge badge-error">Suspendu</span>
                    )}
                  </td>
                  <td onClick={(e) => e.stopPropagation()}>
                    <div style={{ display: 'flex', gap: '6px' }}>
                      <button
                        className="btn btn-outline"
                        style={{ padding: '4px 8px', borderColor: 'var(--primary-color)', color: 'var(--primary-color)' }}
                        onClick={() => openEditModal(driver)}
                        title="Modifier le profil"
                      >
                        <Pencil size={15} />
                      </button>
                      {driver.status !== 'approved' && (
                        <button
                          className="btn btn-outline"
                          style={{ padding: '4px 8px', borderColor: 'var(--success-color)', color: 'var(--success-color)' }}
                          onClick={() => void updateStatus(driver.id, 'approved')}
                          title="Valider"
                        >
                          <ShieldCheck size={15} />
                        </button>
                      )}
                      {driver.status !== 'suspended' && (
                        <button
                          className="btn btn-outline"
                          style={{ padding: '4px 8px', borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                          onClick={() => void updateStatus(driver.id, 'suspended')}
                          title="Suspendre"
                        >
                          <ShieldAlert size={15} />
                        </button>
                      )}
                      <button
                        className="btn btn-outline"
                        style={{ padding: '4px 8px' }}
                        title="Voir le dossier"
                        onClick={() => openDriverDossier(driver)}
                      >
                        <FileText size={15} />
                      </button>
                    </div>
                  </td>
                </tr>
              ))}
              {filteredDrivers.length === 0 && (
                <tr>
                  <td colSpan={6} style={{ textAlign: 'center', padding: '24px', color: 'var(--text-secondary)' }}>
                    Aucun chauffeur trouvé.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        )}
      </div>

      {selectedDriver && (
        <div style={{ position: 'fixed', inset: 0, backgroundColor: 'rgba(0,0,0,0.75)', zIndex: 100, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '16px' }}>
          <div className="glass-panel animate-fade-in" style={{ width: '95%', maxWidth: '1040px', maxHeight: '92vh', display: 'flex', flexDirection: 'column', position: 'relative' }}>
            <div style={{ padding: '20px 24px', borderBottom: '1px solid var(--border-color)', display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '12px', flexWrap: 'wrap' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: '12px' }}>
                <div style={{ background: 'var(--primary-color)', borderRadius: '50%', padding: '12px', display: 'flex', alignItems: 'center', justifyContent: 'center' }}>
                  <User size={22} color="white" />
                </div>
                <div>
                  <h2 style={{ fontSize: '1.2rem', marginBottom: '2px' }}>
                    Dossier chauffeur : {selectedDriver.firstName} {selectedDriver.lastName}
                  </h2>
                  <p style={{ color: 'var(--text-secondary)', margin: 0, fontSize: '0.82rem', fontFamily: 'monospace' }}>ID : {selectedDriver.id}</p>
                </div>
              </div>
              <div style={{ display: 'flex', alignItems: 'center', gap: '8px', flexWrap: 'wrap' }}>
                <button className="btn btn-outline" onClick={() => openEditModal(selectedDriver)}>
                  <Pencil size={15} /> Modifier le profil
                </button>
                <button className="btn btn-outline" onClick={() => void handleToggleDisabled(selectedDriver)}>
                  {selectedDriver.disabled ? <UserCheck size={15} /> : <UserX size={15} />}
                  {selectedDriver.disabled ? 'Réactiver Auth' : 'Désactiver Auth'}
                </button>
                <button
                  className="btn btn-outline"
                  style={{ borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                  onClick={() => void handleDeleteDriver(selectedDriver)}
                >
                  <Trash2 size={15} /> Supprimer
                </button>
                <button onClick={() => setSelectedDriver(null)} style={{ background: 'none', border: 'none', color: 'var(--text-primary)', cursor: 'pointer' }}>
                  <X size={24} />
                </button>
              </div>
            </div>

            <div style={{ padding: '24px', overflowY: 'auto', flex: 1 }}>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '14px', marginBottom: '20px' }}>
                <div style={{ display: 'flex', alignItems: 'center', gap: '12px', background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                  <Mail size={18} color="var(--primary-color)" />
                  <div>
                    <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>E-mail</div>
                    <div><a href={`mailto:${selectedDriver.email}`} style={{ color: 'var(--text-primary)', textDecoration: 'none' }}>{selectedDriver.email || 'Non renseigné'}</a></div>
                  </div>
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: '12px', background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                  <Phone size={18} color="var(--primary-color)" />
                  <div>
                    <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Téléphone</div>
                    <div><a href={`tel:${selectedDriver.phone}`} style={{ color: 'var(--text-primary)', textDecoration: 'none' }}>{selectedDriver.phone || 'Non renseigné'}</a></div>
                  </div>
                </div>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Véhicule</div>
                  <div>{selectedDriver.vehicle || 'Non renseigné'} {selectedDriver.vehicleDetails?.registration ? `(${selectedDriver.vehicleDetails.registration})` : ''}</div>
                </div>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '14px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Carte VTC / Zones</div>
                  <div>{selectedDriver.vtcCardNumber || '—'} · {selectedDriver.workingZone.join(', ') || '—'}</div>
                </div>
              </div>

              <section style={{ margin: '18px 0 24px', padding: '16px', borderRadius: '10px', background: 'rgba(0,0,0,0.2)' }}>
                <h3 style={{ margin: '0 0 6px', fontSize: '1rem' }}>Catégories de courses autorisées</h3>
                <p style={{ color: 'var(--text-secondary)', margin: '0 0 12px', fontSize: '0.85rem' }}>
                  Le chauffeur recevra uniquement les courses cochées.
                </p>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: '10px 22px' }}>
                  {VEHICLE_CATEGORIES.map((category) => (
                    <label key={category} style={{ display: 'inline-flex', gap: '8px', alignItems: 'center', cursor: 'pointer' }}>
                      <input type="checkbox" checked={selectedDriver.vehicleCategories.includes(category)} onChange={() => toggleVehicleCategory(category)} />
                      {category}
                    </label>
                  ))}
                </div>
                <button className="btn btn-primary" style={{ marginTop: '12px' }} onClick={() => void saveVehicleCategories()} disabled={savingCategories}>
                  {savingCategories ? 'Enregistrement…' : 'Enregistrer les catégories'}
                </button>
              </section>

              <section style={{ margin: '0 0 24px', padding: '16px', borderRadius: '10px', background: 'rgba(0,0,0,0.2)' }}>
                <h3 style={{ margin: '0 0 6px', fontSize: '1rem' }}>Véhicules soumis par le chauffeur ({driverVehicles.length})</h3>
                {driverVehicles.length === 0 ? (
                  <p style={{ color: 'var(--text-secondary)', fontSize: '0.85rem', margin: '8px 0 0' }}>
                    Aucun véhicule supplémentaire soumis.
                  </p>
                ) : (
                  <div style={{ display: 'grid', gap: '12px', marginTop: '10px' }}>
                    {driverVehicles.map((v) => {
                      const docEntries: Array<[string, string]> = [
                        ['carte_grise', 'Carte grise'],
                        ['assurance_onereuse', 'Assurance onéreuse'],
                        ['macaron', 'Macaron VTC'],
                        ['car_photo', 'Photo'],
                      ];
                      return (
                        <div key={v.id} style={{ padding: '12px', borderRadius: '8px', border: '1px solid rgba(255,255,255,0.08)', background: 'rgba(15,23,42,0.5)' }}>
                          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '8px' }}>
                            <div>
                              <strong>{v.brand} {v.model}</strong> <span style={{ color: 'var(--text-secondary)', fontSize: '0.82rem' }}>({v.registration})</span>
                            </div>
                            <span className={`badge ${v.status === 'approved' ? 'badge-success' : v.status === 'rejected' ? 'badge-danger' : 'badge-warning'}`}>
                              {v.status === 'approved' ? 'Validé' : v.status === 'rejected' ? 'Refusé' : 'En attente'}
                            </span>
                          </div>
                          <div style={{ display: 'flex', flexWrap: 'wrap', gap: '8px', marginTop: '8px' }}>
                            {docEntries.map(([key, label]) =>
                              v.documents[key] ? (
                                <a
                                  key={key}
                                  href={v.documents[key]}
                                  target="_blank"
                                  rel="noopener noreferrer"
                                  className="btn btn-outline"
                                  style={{ padding: '3px 8px', fontSize: '0.75rem' }}
                                >
                                  {label}
                                </a>
                              ) : null
                            )}
                          </div>
                          <div style={{ display: 'flex', flexWrap: 'wrap', gap: '8px', alignItems: 'center', marginTop: '10px' }}>
                            <select
                              className="input-field"
                              style={{ maxWidth: '160px', padding: '5px 8px', fontSize: '0.82rem' }}
                              value={v.category}
                              disabled={savingVehicleId === v.id}
                              onChange={(e) => {
                                const newCat = e.target.value;
                                setDriverVehicles((prev) =>
                                  prev.map((item) => (item.id === v.id ? { ...item, category: newCat } : item))
                                );
                              }}
                            >
                              {VEHICLE_CATEGORIES.map((cat) => (
                                <option key={cat} value={cat}>{cat}</option>
                              ))}
                            </select>
                            <button
                              className="btn btn-primary"
                              style={{ padding: '5px 10px', fontSize: '0.78rem', background: 'var(--success-color)' }}
                              disabled={savingVehicleId === v.id}
                              onClick={() => void handleReviewVehicle(v, 'approved', v.category)}
                            >
                              Valider ({v.category})
                            </button>
                            <button
                              className="btn btn-outline"
                              style={{ padding: '5px 10px', fontSize: '0.78rem', borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                              disabled={savingVehicleId === v.id}
                              onClick={() => void handleReviewVehicle(v, 'rejected', v.category)}
                            >
                              Refuser
                            </button>
                          </div>
                        </div>
                      );
                    })}
                  </div>
                )}
              </section>

              <section style={{ margin: '0 0 24px', padding: '16px', borderRadius: '10px', background: 'rgba(0,0,0,0.2)' }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '10px', flexWrap: 'wrap', gap: '8px' }}>
                  <h3 style={{ fontSize: '1rem', margin: 0 }}>RIB et versements Stripe Connect</h3>
                  {selectedDriver.stripeAccountId && (
                    <button
                      className="btn btn-outline"
                      style={{ padding: '4px 10px', fontSize: '0.78rem' }}
                      disabled={loadingStripeStatus || stripeActionBusy}
                      onClick={() => void loadDriverStripeStatus(selectedDriver.id)}
                    >
                      {loadingStripeStatus ? 'Chargement…' : 'Actualiser'}
                    </button>
                  )}
                </div>
                {!selectedDriver.stripeAccountId ? (
                  <p style={{ color: 'var(--text-secondary)', fontSize: '0.85rem', margin: 0 }}>
                    Ce chauffeur n’a pas encore configuré son RIB sur Stripe Connect.
                  </p>
                ) : loadingStripeStatus && !stripeStatus ? (
                  <p style={{ color: 'var(--text-secondary)', fontSize: '0.85rem', margin: 0 }}>
                    Vérification du compte Stripe…
                  </p>
                ) : stripeStatus ? (
                  <div style={{ display: 'flex', flexDirection: 'column', gap: '10px', fontSize: '0.85rem' }}>
                    <div style={{ display: 'flex', gap: '8px', flexWrap: 'wrap', alignItems: 'center' }}>
                      <span className={`badge ${stripeStatus.payoutsEnabled && stripeStatus.hasBankAccount ? 'badge-success' : 'badge-warning'}`}>
                        {stripeStatus.payoutsEnabled && stripeStatus.hasBankAccount
                          ? 'Versements actifs'
                          : stripeStatus.hasBankAccount
                            ? 'Vérification Stripe en cours'
                            : 'RIB manquant'}
                      </span>
                      {stripeStatus.hasBankAccount && (
                        <span style={{ color: 'var(--text-secondary)' }}>
                          {stripeStatus.bankName || 'Banque'} •••• {stripeStatus.bankLast4 || '****'}
                        </span>
                      )}
                      <span style={{ color: 'var(--text-secondary)', fontFamily: 'monospace', fontSize: '0.78rem' }}>
                        {stripeStatus.accountId}
                      </span>
                    </div>
                    <div style={{ display: 'flex', gap: '16px', flexWrap: 'wrap' }}>
                      <div>Disponible : <strong style={{ color: '#10b981' }}>{stripeStatus.availableEur.toFixed(2)} €</strong></div>
                      <div>En attente : <strong>{stripeStatus.pendingEur.toFixed(2)} €</strong></div>
                      <div>
                        Mode : <strong>{stripeStatus.payoutScheduleInterval === 'manual' ? 'Manuel (sur bouton)' : `Automatique (${stripeStatus.payoutScheduleInterval || 'daily'})`}</strong>
                      </div>
                    </div>
                    <div style={{ display: 'flex', gap: '8px', flexWrap: 'wrap', alignItems: 'center' }}>
                      <button
                        className="btn btn-outline"
                        style={{ padding: '6px 12px', fontSize: '0.8rem' }}
                        disabled={stripeActionBusy}
                        onClick={() => void handleUpdatePayoutSchedule(stripeStatus.payoutScheduleInterval === 'manual' ? 'daily' : 'manual')}
                      >
                        {stripeStatus.payoutScheduleInterval === 'manual'
                          ? 'Passer en versements automatiques'
                          : 'Passer en versements manuels'}
                      </button>
                      <button
                        className="btn btn-primary"
                        style={{ padding: '6px 12px', fontSize: '0.8rem' }}
                        disabled={stripeActionBusy || !stripeStatus.payoutsEnabled || stripeStatus.availableEur <= 0}
                        onClick={() => void handleTriggerDriverPayout()}
                      >
                        {stripeActionBusy ? 'En cours…' : `Lancer un virement (${stripeStatus.availableEur.toFixed(2)} €)`}
                      </button>
                    </div>
                    <p style={{ color: 'var(--text-secondary)', fontSize: '0.75rem', margin: 0 }}>
                      Le RIB complet n’est jamais stocké dans l’application : il est géré et vérifié par Stripe.
                    </p>
                  </div>
                ) : null}
                {stripeError && (
                  <p style={{ color: 'var(--error-color)', fontSize: '0.82rem', marginTop: '8px', marginBottom: 0 }}>
                    {stripeError}
                  </p>
                )}
              </section>

              <section style={{ margin: '0 0 24px', padding: '16px', borderRadius: '10px', background: 'rgba(0,0,0,0.2)' }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '10px', flexWrap: 'wrap', gap: '8px' }}>
                  <h3 style={{ fontSize: '1rem', margin: 0 }}>Historique des courses ({driverRides.length})</h3>
                  <span className="badge badge-success">
                    CA cumulé ({completedDriverRides.length} terminée{completedDriverRides.length > 1 ? 's' : ''}) : {driverTotalRevenue.toFixed(2)} €
                  </span>
                </div>
                {loadingDriverRides ? (
                  <p style={{ color: 'var(--text-secondary)', fontSize: '0.85rem' }}>Chargement...</p>
                ) : driverRides.length === 0 ? (
                  <p style={{ color: 'var(--text-secondary)', fontSize: '0.85rem' }}>Aucune course enregistrée pour ce chauffeur.</p>
                ) : (
                  <div className="table-container">
                    <table>
                      <thead>
                        <tr>
                          <th>Date</th>
                          <th>Départ → Arrivée</th>
                          <th>Statut</th>
                          <th style={{ textAlign: 'right' }}>Montant</th>
                        </tr>
                      </thead>
                      <tbody>
                        {driverRides.slice(0, 10).map((r) => (
                          <tr key={r.id}>
                            <td style={{ whiteSpace: 'nowrap' }}>{r.date}</td>
                            <td style={{ maxWidth: '300px', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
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

              <section style={{ margin: '0 0 24px', padding: '16px', borderRadius: '10px', background: 'rgba(0,0,0,0.2)', border: '1px solid rgba(59,130,246,0.25)' }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '8px', marginBottom: '12px' }}>
                  <h3 style={{ margin: 0, fontSize: '1rem' }}>
                    Contrôles selfie d&apos;identité ({selfieChecks.length})
                  </h3>
                  <button
                    className="btn btn-outline"
                    style={{ padding: '5px 10px', fontSize: '0.8rem', borderColor: 'rgba(59,130,246,0.5)', color: '#60a5fa' }}
                    onClick={() => void handleRequestSelfieNow()}
                    disabled={requestingSelfie}
                  >
                    {requestingSelfie ? 'Planification…' : 'Demander un selfie maintenant'}
                  </button>
                </div>

                {selfieChecks.length === 0 ? (
                  <p style={{ color: 'var(--text-secondary)', fontSize: '0.85rem', margin: 0 }}>
                    Aucun contrôle selfie aléatoire envoyé pour le moment.
                  </p>
                ) : (
                  <div style={{ display: 'grid', gap: '14px' }}>
                    {selfieChecks.map((check) => (
                      <div key={check.id} style={{ padding: '12px', borderRadius: '10px', border: '1px solid rgba(255,255,255,0.08)', background: 'rgba(15,23,42,0.5)' }}>
                        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '8px', marginBottom: '10px' }}>
                          <span style={{ fontSize: '0.82rem', color: 'var(--text-secondary)' }}>
                            {check.createdAtLabel}{check.platform ? ` • ${check.platform}` : ''}
                          </span>
                          <span className={`badge ${check.status === 'approved' ? 'badge-success' : check.status === 'rejected' ? 'badge-danger' : 'badge-warning'}`}>
                            {check.status === 'approved' ? 'Validé' : check.status === 'rejected' ? 'Refusé' : 'À vérifier'}
                          </span>
                        </div>
                        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(150px, 1fr))', gap: '12px', alignItems: 'start' }}>
                          <div>
                            <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)', marginBottom: '4px' }}>
                              Selfie de référence (inscription)
                            </div>
                            {selectedDriver.documents?.photo ? (
                              <a href={selectedDriver.documents.photo} target="_blank" rel="noopener noreferrer">
                                <img
                                  src={selectedDriver.documents.photo}
                                  alt="Référence chauffeur"
                                  style={{ width: '100%', maxHeight: '200px', objectFit: 'cover', borderRadius: '8px', border: '1px solid rgba(255,255,255,0.12)' }}
                                />
                              </a>
                            ) : (
                              <div style={{ padding: '24px 12px', textAlign: 'center', fontSize: '0.78rem', color: 'var(--text-secondary)', borderRadius: '8px', border: '1px dashed rgba(255,255,255,0.15)' }}>
                                Aucune photo de référence
                              </div>
                            )}
                          </div>
                          <div>
                            <div style={{ fontSize: '0.75rem', color: '#60a5fa', marginBottom: '4px' }}>
                              Selfie de contrôle
                            </div>
                            {check.imageUrl ? (
                              <a href={check.imageUrl} target="_blank" rel="noopener noreferrer">
                                <img
                                  src={check.imageUrl}
                                  alt="Selfie de contrôle"
                                  style={{ width: '100%', maxHeight: '200px', objectFit: 'cover', borderRadius: '8px', border: '1px solid rgba(59,130,246,0.4)' }}
                                />
                              </a>
                            ) : (
                              <div style={{ padding: '24px 12px', textAlign: 'center', fontSize: '0.78rem', color: 'var(--text-secondary)', borderRadius: '8px', border: '1px dashed rgba(255,255,255,0.15)' }}>
                                Image indisponible
                              </div>
                            )}
                          </div>
                        </div>
                        <div style={{ display: 'flex', gap: '8px', marginTop: '10px' }}>
                          <button
                            className="btn btn-primary"
                            style={{ padding: '5px 12px', fontSize: '0.78rem' }}
                            disabled={savingSelfieId === check.id || check.status === 'approved'}
                            onClick={() => void handleReviewSelfie(check.id, 'approved')}
                          >
                            Valider
                          </button>
                          <button
                            className="btn btn-outline"
                            style={{ padding: '5px 12px', fontSize: '0.78rem', borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                            disabled={savingSelfieId === check.id || check.status === 'rejected'}
                            onClick={() => void handleReviewSelfie(check.id, 'rejected')}
                          >
                            Refuser
                          </button>
                        </div>
                      </div>
                    ))}
                  </div>
                )}
              </section>

              <h3 style={{ fontSize: '1.05rem', marginBottom: '10px', borderBottom: '1px solid var(--border-color)', paddingBottom: '8px' }}>
                Documents fournis et validation
              </h3>
              {docFeedback && (
                <div style={{ padding: '10px 12px', marginBottom: '14px', borderRadius: '8px', background: 'rgba(16, 185, 129, 0.15)', border: '1px solid var(--success-color)', color: '#6ee7b7', fontSize: '0.85rem' }}>
                  {docFeedback}
                </div>
              )}
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(280px, 1fr))', gap: '16px' }}>
                {Object.entries(DOC_LABELS).map(([docKey, label]) => {
                  const docUrl = selectedDriver.documents?.[docKey];
                  const review = docReviewsDraft[docKey] || {};
                  const reviewStatus = review.status || 'pending';
                  const isExpired = isDateStringExpired(review.expiresAt);
                  return (
                    <div key={docKey} style={{ background: 'rgba(0,0,0,0.3)', padding: '14px', borderRadius: '12px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: '8px' }}>
                        <h4 style={{ fontSize: '0.9rem' }}>{label}</h4>
                        <span className={`badge ${reviewStatus === 'approved' ? 'badge-success' : reviewStatus === 'rejected' ? 'badge-error' : 'badge-warning'}`} style={{ fontSize: '0.7rem', padding: '2px 8px' }}>
                          {reviewStatus === 'approved' ? 'Validé' : reviewStatus === 'rejected' ? 'Refusé' : 'À vérifier'}
                        </span>
                      </div>
                      {docUrl ? (
                        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', background: 'rgba(0,0,0,0.2)', borderRadius: '8px', overflow: 'hidden' }}>
                          <a href={docUrl} target="_blank" rel="noopener noreferrer" style={{ width: '100%', display: 'flex', justifyContent: 'center', textDecoration: 'none' }}>
                            {isPdfUrl(docUrl) ? (
                              <div style={{ padding: '20px', textAlign: 'center' }}>
                                <FileText size={28} style={{ marginBottom: '6px', color: 'var(--primary-color)' }} />
                                <div style={{ fontSize: '0.8rem', color: 'var(--text-secondary)' }}>Ouvrir le PDF</div>
                              </div>
                            ) : (
                              <>
                                <img
                                  src={docUrl}
                                  alt={label}
                                  style={{ width: '100%', objectFit: 'contain', maxHeight: '150px' }}
                                  onError={(e) => {
                                    (e.target as HTMLImageElement).style.display = 'none';
                                    (e.target as HTMLImageElement).nextElementSibling?.classList.remove('hidden');
                                  }}
                                />
                                <div className="hidden" style={{ padding: '20px', textAlign: 'center' }}>
                                  <FileText size={28} style={{ marginBottom: '6px', color: 'var(--primary-color)' }} />
                                  <div style={{ fontSize: '0.8rem', color: 'var(--text-secondary)' }}>Ouvrir le document</div>
                                </div>
                              </>
                            )}
                          </a>
                        </div>
                      ) : (
                        <div style={{ minHeight: '90px', display: 'flex', alignItems: 'center', justifyContent: 'center', color: 'var(--text-secondary)', background: 'rgba(255,255,255,0.02)', borderRadius: '8px', border: '1px dashed rgba(255,255,255,0.1)', fontSize: '0.85rem' }}>
                          Non fourni
                        </div>
                      )}

                      <div>
                        <label style={{ fontSize: '0.72rem', color: isExpired ? '#f87171' : 'var(--text-secondary)' }}>
                          Expiration {isExpired ? '(EXPIRÉ !)' : ''}
                        </label>
                        <input
                          type="date"
                          className="input-field"
                          style={{ padding: '5px 8px', fontSize: '0.8rem' }}
                          value={review.expiresAt || ''}
                          onChange={(e) =>
                            setDocReviewsDraft((prev) => ({
                              ...prev,
                              [docKey]: { ...prev[docKey], expiresAt: e.target.value },
                            }))
                          }
                        />
                      </div>

                      <input
                        type="text"
                        className="input-field"
                        style={{ padding: '5px 8px', fontSize: '0.8rem' }}
                        placeholder="Motif de refus / remarque"
                        value={review.reason || ''}
                        onChange={(e) =>
                          setDocReviewsDraft((prev) => ({
                            ...prev,
                            [docKey]: { ...prev[docKey], reason: e.target.value },
                          }))
                        }
                      />

                      <div style={{ display: 'flex', gap: '6px' }}>
                        <button
                          className="btn btn-outline"
                          style={{ flex: 1, padding: '4px 6px', fontSize: '0.75rem', borderColor: 'var(--success-color)', color: 'var(--success-color)' }}
                          disabled={savingDocKey === docKey}
                          onClick={() => void saveDocumentReview(docKey, { status: 'approved' })}
                        >
                          Valider
                        </button>
                        <button
                          className="btn btn-outline"
                          style={{ flex: 1, padding: '4px 6px', fontSize: '0.75rem', borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                          disabled={savingDocKey === docKey}
                          onClick={() => void saveDocumentReview(docKey, { status: 'rejected' })}
                        >
                          Refuser
                        </button>
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>

            <div style={{ padding: '16px 24px', display: 'flex', gap: '12px', justifyContent: 'flex-end', borderTop: '1px solid var(--border-color)', background: 'rgba(0,0,0,0.2)', flexWrap: 'wrap' }}>
              <button
                className="btn btn-outline"
                style={{ borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                onClick={async () => {
                  const ok = await updateStatus(selectedDriver.id, 'suspended');
                  if (ok) setSelectedDriver(null);
                }}
              >
                <ShieldAlert size={18} /> Rejeter / Suspendre
              </button>
              <button
                className="btn btn-primary"
                style={{ backgroundColor: 'var(--success-color)' }}
                onClick={async () => {
                  const ok = await updateStatus(selectedDriver.id, 'approved');
                  if (ok) setSelectedDriver(null);
                }}
              >
                <ShieldCheck size={18} /> Valider le profil
              </button>
            </div>
          </div>
        </div>
      )}

      {formOpen && (
        <div style={{ position: 'fixed', inset: 0, backgroundColor: 'rgba(0,0,0,0.75)', zIndex: 120, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '16px' }}>
          <form
            onSubmit={handleSaveDriver}
            className="glass-panel animate-fade-in"
            style={{ width: '100%', maxWidth: '760px', maxHeight: '92vh', display: 'flex', flexDirection: 'column' }}
          >
            <div style={{ padding: '20px 24px', borderBottom: '1px solid var(--border-color)', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <h2 style={{ fontSize: '1.2rem' }}>{editingDriverId ? 'Modifier le chauffeur' : 'Ajouter un chauffeur'}</h2>
              <button type="button" onClick={closeFormModal} style={{ background: 'none', border: 'none', color: 'var(--text-primary)', cursor: 'pointer' }}>
                <X size={24} />
              </button>
            </div>

            <div style={{ padding: '24px', overflowY: 'auto', flex: 1, display: 'flex', flexDirection: 'column', gap: '18px' }}>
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
                  <label style={labelStyle}>Numéro carte VTC</label>
                  <input className="input-field" value={form.vtcCardNumber} onChange={(e) => setForm({ ...form, vtcCardNumber: e.target.value })} />
                </div>
                <div>
                  <label style={labelStyle}>Statut</label>
                  <select className="input-field" value={form.status} onChange={(e) => setForm({ ...form, status: e.target.value })}>
                    <option value="pending_approval">En attente</option>
                    <option value="approved">Validé</option>
                    <option value="suspended">Suspendu</option>
                  </select>
                </div>
              </div>

              <div style={{ borderTop: '1px solid var(--border-color)', paddingTop: '14px' }}>
                <h4 style={{ fontSize: '0.95rem', marginBottom: '12px' }}>Véhicule et catégories</h4>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(180px, 1fr))', gap: '14px', marginBottom: '12px' }}>
                  <div>
                    <label style={labelStyle}>Type / libellé affiché</label>
                    <input className="input-field" value={form.vehicle} onChange={(e) => setForm({ ...form, vehicle: e.target.value })} placeholder="Ex : Berline, Mercedes Classe E" />
                  </div>
                  <div>
                    <label style={labelStyle}>Marque</label>
                    <input className="input-field" value={form.brand} onChange={(e) => setForm({ ...form, brand: e.target.value })} />
                  </div>
                  <div>
                    <label style={labelStyle}>Modèle</label>
                    <input className="input-field" value={form.model} onChange={(e) => setForm({ ...form, model: e.target.value })} />
                  </div>
                  <div>
                    <label style={labelStyle}>Immatriculation</label>
                    <input className="input-field" value={form.registration} onChange={(e) => setForm({ ...form, registration: e.target.value })} placeholder="AB-123-CD" />
                  </div>
                  <div>
                    <label style={labelStyle}>Couleur</label>
                    <input className="input-field" value={form.color} onChange={(e) => setForm({ ...form, color: e.target.value })} />
                  </div>
                </div>
                <div style={{ display: 'flex', flexWrap: 'wrap', gap: '10px 22px' }}>
                  {VEHICLE_CATEGORIES.map((category) => (
                    <label key={category} style={{ display: 'inline-flex', gap: '8px', alignItems: 'center', cursor: 'pointer' }}>
                      <input type="checkbox" checked={form.vehicleCategories.includes(category)} onChange={() => toggleFormCategory(category)} />
                      {category}
                    </label>
                  ))}
                </div>
              </div>

              <div style={{ borderTop: '1px solid var(--border-color)', paddingTop: '14px' }}>
                <h4 style={{ fontSize: '0.95rem', marginBottom: '12px' }}>Profil public et paiement</h4>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '14px', marginBottom: '12px' }}>
                  <div>
                    <label style={labelStyle}>Langues (séparées par des virgules)</label>
                    <input className="input-field" value={form.languagesText} onChange={(e) => setForm({ ...form, languagesText: e.target.value })} placeholder="Français, Anglais" />
                  </div>
                  <div>
                    <label style={labelStyle}>Zones d'activité (séparées par des virgules)</label>
                    <input className="input-field" value={form.workingZoneText} onChange={(e) => setForm({ ...form, workingZoneText: e.target.value })} placeholder="Rennes, Saint-Malo" />
                  </div>
                  <div>
                    <label style={labelStyle}>Ancienneté</label>
                    <input className="input-field" value={form.seniority} onChange={(e) => setForm({ ...form, seniority: e.target.value })} placeholder="Ex : 2 ans" />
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
                  <div>
                    <label style={labelStyle}>ID compte Stripe Connect (optionnel)</label>
                    <input className="input-field" value={form.stripeAccountId} onChange={(e) => setForm({ ...form, stripeAccountId: e.target.value })} placeholder="acct_..." />
                  </div>
                </div>
                <div>
                  <label style={labelStyle}>Biographie</label>
                  <textarea className="input-field" rows={3} value={form.bio} onChange={(e) => setForm({ ...form, bio: e.target.value })} />
                </div>
              </div>

              <div style={{ borderTop: '1px solid var(--border-color)', paddingTop: '14px' }}>
                <h4 style={{ fontSize: '0.95rem', marginBottom: '12px' }}>Accès Firebase Auth</h4>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '14px' }}>
                  <div>
                    <label style={labelStyle}>
                      {editingDriverId ? 'Nouveau mot de passe (optionnel)' : 'Mot de passe (vide = généré auto)'}
                    </label>
                    <input
                      type="text"
                      className="input-field"
                      value={form.password}
                      onChange={(e) => setForm({ ...form, password: e.target.value })}
                      placeholder={editingDriverId ? 'Laisser vide pour ne pas changer' : 'Min. 6 caractères ou auto'}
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
                      {editingDriverId && <option value="keep">Conserver l'état actuel</option>}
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
                {savingForm ? 'Enregistrement...' : editingDriverId ? 'Enregistrer les modifications' : 'Créer le chauffeur'}
              </button>
            </div>
          </form>
        </div>
      )}

      {createdInfo && (
        <div style={{ position: 'fixed', inset: 0, backgroundColor: 'rgba(0,0,0,0.75)', zIndex: 130, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '16px' }}>
          <div className="glass-panel animate-fade-in" style={{ width: '100%', maxWidth: '460px', padding: '24px' }}>
            <h3 style={{ fontSize: '1.15rem', marginBottom: '12px' }}>Chauffeur créé avec succès</h3>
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
