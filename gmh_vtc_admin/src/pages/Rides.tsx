import React, { useCallback, useEffect, useMemo, useState } from 'react';
import {
  collection,
  getDocs,
  addDoc,
  orderBy,
  query,
  limit,
  doc,
  updateDoc,
  serverTimestamp,
  Timestamp,
  type DocumentData,
} from 'firebase/firestore';
import { getFunctions, httpsCallable } from 'firebase/functions';
import { db } from '../firebase';
import { useToast } from '../context/ToastContext';
import { formatAddress } from '../utils/formatAddress';
import {
  Search,
  Download,
  Eye,
  X,
  UserCheck,
  Ban,
  RotateCcw,
  AlertTriangle,
  CalendarClock,
  Navigation,
  Plus,
} from 'lucide-react';
import { downloadCsv } from '../utils/exportCsv';
import { formatAdminCallableError, logAdminAudit } from '../utils/adminUsersApi';
import { parseMoney, toDateSafe, type TimestampLike } from '../utils/firestoreDate';
import {
  getCancelledByLabel,
  getRefundStatusLabel,
  getRideStatusBadgeClass,
  getRideStatusLabel,
} from '../utils/rideStatus';

interface Ride {
  id: string;
  source: 'rides' | 'scheduled_rides';
  groupId?: string;
  status: string;
  price: number;
  finalPrice?: number;
  tipAmount?: number;
  waitTimeSeconds?: number;
  commissionRate?: number;
  commissionAmount?: number;
  driverPayout?: number;
  vehicleType?: string;
  paymentMethod?: string;
  paymentIntentId?: string;
  stripeTransferId?: string;
  refundId?: string;
  refundStatus?: string;
  clientId?: string;
  clientName?: string;
  driverId?: string;
  driverName?: string;
  acceptedByDriverId?: string;
  acceptedByDriverName?: string;
  pickup: { name?: string; address?: string };
  destination: { shortName?: string; address?: string };
  paymentSettlement?: {
    status: string;
    commission?: number;
    remainingDueCents?: number;
    cashCommissionDeductedCents?: number;
    deductedFromRideId?: string;
  };
  adminNotificationDismissed?: boolean;
  cancelReason?: string;
  cancelledBy?: string;
  clientRating?: number;
  clientFeedback?: string;
  driverRating?: number;
  driverFeedback?: string;
  distanceKm?: number;
  durationMins?: number;
  safetyCheckRequired?: boolean;
  safetyCheckStatus?: string;
  safetyCheckReason?: string;
  dropoffDistanceMeters?: number;
  paymentReviewStatus?: string;
  originalFinalPrice?: number;
  safetyCheckDriverResponse?: { status?: string; incidentType?: string; note?: string };
  safetyCheckClientResponse?: { status?: string; incidentType?: string; note?: string };
  createdAt: TimestampLike | null;
  scheduledAt?: TimestampLike | null;
}

interface ApprovedDriverOption {
  id: string;
  name: string;
  vehicleCategories: string[];
}

function mapRideDoc(id: string, data: DocumentData, source: 'rides' | 'scheduled_rides'): Ride {
  const destFallback = data.destinationAddress || data.dropoff?.address || data.dropoffAddress || 'Inconnue';
  return {
    id,
    source,
    groupId: data.groupId || undefined,
    status: data.status || 'unknown',
    price: parseMoney(data.price),
    finalPrice: data.finalPrice !== undefined ? parseMoney(data.finalPrice) : undefined,
    tipAmount: data.tipAmount !== undefined ? parseMoney(data.tipAmount) : undefined,
    waitTimeSeconds: typeof data.waitTimeSeconds === 'number' ? data.waitTimeSeconds : undefined,
    commissionRate: typeof data.commissionRate === 'number' ? data.commissionRate : undefined,
    commissionAmount: typeof data.commissionAmount === 'number' ? data.commissionAmount : undefined,
    driverPayout: typeof data.driverPayout === 'number' ? data.driverPayout : undefined,
    vehicleType: data.vehicleType || '',
    paymentMethod: data.paymentMethod || '',
    paymentIntentId: data.paymentIntentId || '',
    stripeTransferId: data.stripeTransferId || '',
    refundId: data.refundId || '',
    refundStatus: data.refundStatus || '',
    clientId: data.clientId || '',
    clientName: data.clientName || '',
    driverId: data.driverId || '',
    driverName: data.driverName || '',
    acceptedByDriverId: data.acceptedByDriverId || '',
    acceptedByDriverName: data.acceptedByDriverName || '',
    pickup: {
      ...(data.pickup || {}),
      address: formatAddress(data.pickup?.address || data.pickupAddress, 'Inconnue'),
    },
    destination: {
      ...(data.destination || data.dropoff || {}),
      address: formatAddress(data.destination?.address || destFallback, 'Inconnue'),
    },
    paymentSettlement: data.paymentSettlement,
    adminNotificationDismissed: data.adminNotificationDismissed === true,
    cancelReason: data.cancelReason || data.driverCancelReason || '',
    cancelledBy: data.cancelledBy || '',
    clientRating: typeof data.clientRating === 'number' ? data.clientRating : undefined,
    clientFeedback: data.clientFeedback || '',
    driverRating: typeof data.driverRating === 'number' ? data.driverRating : undefined,
    driverFeedback: data.driverFeedback || '',
    distanceKm: typeof data.distanceKm === 'number' ? data.distanceKm : undefined,
    durationMins: typeof data.durationMins === 'number' ? data.durationMins : undefined,
    safetyCheckRequired: data.safetyCheckRequired === true,
    safetyCheckStatus: data.safetyCheckStatus || undefined,
    safetyCheckReason: data.safetyCheckReason || undefined,
    dropoffDistanceMeters: typeof data.dropoffDistanceMeters === 'number' ? data.dropoffDistanceMeters : undefined,
    paymentReviewStatus: data.paymentReviewStatus || undefined,
    originalFinalPrice: typeof data.originalFinalPrice === 'number' ? data.originalFinalPrice : undefined,
    safetyCheckDriverResponse: data.safetyCheckDriverResponse || undefined,
    safetyCheckClientResponse: data.safetyCheckClientResponse || undefined,
    createdAt: data.createdAt || null,
    scheduledAt: data.scheduledAt || data.scheduledTime || null,
  };
}

interface ClientOption {
  id: string;
  name: string;
}

export const Rides: React.FC = () => {
  const { showToast } = useToast();
  const [tab, setTab] = useState<'all' | 'scheduled' | 'review'>('all');
  const [rides, setRides] = useState<Ride[]>([]);
  const [scheduledLegacy, setScheduledLegacy] = useState<Ride[]>([]);
  const [approvedDrivers, setApprovedDrivers] = useState<ApprovedDriverOption[]>([]);
  const [driverNamesMap, setDriverNamesMap] = useState<Record<string, string>>({});
  const [clientNamesMap, setClientNamesMap] = useState<Record<string, string>>({});
  const [clientsList, setClientsList] = useState<ClientOption[]>([]);
  const [loading, setLoading] = useState(true);
  const [retrying, setRetrying] = useState<string | null>(null);
  const [refunding, setRefunding] = useState<string | null>(null);
  const [message, setMessage] = useState('');
  const [errorMsg, setErrorMsg] = useState('');
  const [rideLimit, setRideLimit] = useState(200);

  const [search, setSearch] = useState('');
  const [statusFilter, setStatusFilter] = useState('all');
  const [paymentFilter, setPaymentFilter] = useState('all');
  const [settlementFilter, setSettlementFilter] = useState('all');
  const [dateFrom, setDateFrom] = useState('');
  const [dateTo, setDateTo] = useState('');

  const [selectedRide, setSelectedRide] = useState<Ride | null>(null);
  const [assignDriverId, setAssignDriverId] = useState('');
  const [actionBusy, setActionBusy] = useState(false);

  const [createOpen, setCreateOpen] = useState(false);
  const [creating, setCreating] = useState(false);
  const [newRide, setNewRide] = useState({
    clientId: '',
    clientName: '',
    pickupAddress: '',
    destinationAddress: '',
    vehicleType: 'Éco',
    price: '20',
    paymentMethod: 'Espèces',
    scheduledFor: '',
    driverId: '',
  });

  const fetchDrivers = useCallback(async () => {
    try {
      const [driverSnap, clientSnap] = await Promise.all([
        getDocs(collection(db, 'drivers')),
        getDocs(collection(db, 'users')).catch(() => null),
      ]);
      const list: ApprovedDriverOption[] = [];
      const dMap: Record<string, string> = {};
      driverSnap.forEach((docSnap) => {
        const d = docSnap.data();
        const displayName = `${d.firstName || ''} ${d.lastName || ''}`.trim() || d.email || docSnap.id.slice(0, 8);
        dMap[docSnap.id] = displayName;
        if (d.status === 'approved') {
          list.push({
            id: docSnap.id,
            name: displayName,
            vehicleCategories: Array.isArray(d.vehicleCategories) ? d.vehicleCategories : [],
          });
        }
      });
      setDriverNamesMap(dMap);
      setApprovedDrivers(list);
      if (clientSnap) {
        const cMap: Record<string, string> = {};
        const cList: ClientOption[] = clientSnap.docs.map((docSnap) => {
          const c = docSnap.data();
          const displayName = `${c.firstName || ''} ${c.lastName || ''}`.trim() || c.email || docSnap.id.slice(0, 8);
          cMap[docSnap.id] = displayName;
          return {
            id: docSnap.id,
            name: displayName,
          };
        });
        cList.sort((a, b) => a.name.localeCompare(b.name, 'fr'));
        setClientNamesMap(cMap);
        setClientsList(cList);
      }
    } catch (err) {
      console.error('Error loading drivers list:', err);
    }
  }, []);

  const fetchRides = useCallback(async () => {
    setLoading(true);
    try {
      const q = query(collection(db, 'rides'), orderBy('createdAt', 'desc'), limit(rideLimit));
      const snap = await getDocs(q);
      const list = snap.docs.map((docSnap) => mapRideDoc(docSnap.id, docSnap.data(), 'rides'));
      setRides(list);

      let sList: Ride[] = [];
      try {
        const sSnap = await getDocs(collection(db, 'scheduled_rides'));
        sList = sSnap.docs.map((docSnap) => mapRideDoc(docSnap.id, docSnap.data(), 'scheduled_rides'));
        setScheduledLegacy(sList);
      } catch {
        setScheduledLegacy([]);
      }

      const combined = [...list, ...sList];
      setSelectedRide((prev) => {
        if (!prev) return null;
        return combined.find((r) => r.id === prev.id && r.source === prev.source) || null;
      });
    } catch (err) {
      console.error(err);
    } finally {
      setLoading(false);
    }
  }, [rideLimit]);

  useEffect(() => {
    let active = true;
    void Promise.resolve().then(() => {
      if (active) {
        void fetchRides();
        void fetchDrivers();
      }
    });
    return () => { active = false; };
  }, [fetchRides, fetchDrivers]);

  const resolveClientName = useCallback((ride: Ride) => {
    if (ride.vehicleType === 'Bonus Quête') return 'Bonus quotidien';
    if (ride.clientName && ride.clientName.trim()) return ride.clientName.trim();
    if (ride.clientId && clientNamesMap[ride.clientId]) return clientNamesMap[ride.clientId];
    return ride.clientId ? `Client (${ride.clientId.slice(0, 6)})` : '—';
  }, [clientNamesMap]);

  const resolveDriverName = useCallback((ride: Ride) => {
    if (ride.driverName && ride.driverName.trim()) return ride.driverName.trim();
    if (ride.acceptedByDriverName && ride.acceptedByDriverName.trim()) return ride.acceptedByDriverName.trim();
    if (ride.driverId && driverNamesMap[ride.driverId]) return driverNamesMap[ride.driverId];
    if (ride.acceptedByDriverId && driverNamesMap[ride.acceptedByDriverId]) return driverNamesMap[ride.acceptedByDriverId];
    return '';
  }, [driverNamesMap]);

  const getStatusBadge = (status: string) => (
    <span className={getRideStatusBadgeClass(status)}>{getRideStatusLabel(status)}</span>
  );

  const paymentLabel = (ride: Ride) => {
    if (ride.refundId) return `Remboursée (${getRefundStatusLabel(ride.refundStatus)})`;
    if (ride.stripeTransferId) return 'Transfert enregistré';
    switch (ride.paymentSettlement?.status) {
      case 'transferred': {
        const deducted = ride.paymentSettlement?.cashCommissionDeductedCents || 0;
        return deducted > 0
          ? `Transfert effectué (−${(deducted / 100).toFixed(2)} € espèces)`
          : 'Transfert chauffeur effectué';
      }
      case 'offset_by_cash_commission':
        return 'Compensée par commissions espèces';
      case 'cash_deducted':
        return 'Commission espèces déduite des gains CB';
      case 'cash_promo_subsidy_due':
        return 'Promo GMH supérieure à la commission (crédit chauffeur)';
      case 'cash_commission_due': {
        const rem = ride.paymentSettlement?.remainingDueCents;
        return rem !== undefined && rem > 0
          ? `Commission espèces à déduire (${(rem / 100).toFixed(2)} €)`
          : 'Commission espèces à déduire';
      }
      case 'cash_recorded': return 'Espèces reçues et saisies';
      case 'pending_admin_review': return 'En attente de vérification admin (non encaissé)';
      case 'cancelled_by_admin': return 'Annulé par admin (0 % / remboursé)';
      case 'cancellation_fee_transferred': return "Frais d'annulation virés au chauffeur";
      case 'cancellation_fee_review': return "Frais d'annulation capturés (virement à vérifier)";
      case 'cancellation_fee_captured': return "Frais d'annulation prélevés";
      case 'client_debt_recorded': return "Dette client enregistrée (no-show espèces)";
      case 'client_debt_settled': return "Dette client encaissée";
      case 'client_debt_waived': return "Dette client annulée";
      case 'balance_due': return 'Solde client à régler';
      case 'retry_needed': return 'Nouvelle tentative nécessaire';
      case 'review': return 'À vérifier';
      case 'cancelled': return 'Paiement annulé / remboursé';
      case 'bonus_manual': return 'Bonus manuel (hors cycle de course)';
      default:
        if (ride.vehicleType === 'Bonus Quête') return 'Bonus manuel (hors cycle de course)';
        return ride.status === 'completed' ? 'Non confirmé' : ride.paymentMethod || '—';
    }
  };

  const retrySettlement = async (rideId: string) => {
    if (!window.confirm('Relancer le règlement de cette course ? Un transfert Stripe peut être effectué.')) return;
    setRetrying(rideId);
    setMessage('');
    setErrorMsg('');
    try {
      const call = httpsCallable<{ rideId: string }, { status: string }>(
        getFunctions(undefined, 'europe-west1'),
        'retryRideSettlement'
      );
      const result = await call({ rideId });
      setMessage(result.data.status === 'transferred' ? 'Transfert confirmé.' : 'Règlement à vérifier.');
      await fetchRides();
    } catch (err) {
      setErrorMsg(formatAdminCallableError(err));
    } finally {
      setRetrying(null);
    }
  };

  const recordCash = async (rideId: string, commission: number) => {
    const reference = window.prompt('Référence du reçu ou du virement déjà reçu pour cette commission :');
    if (!reference?.trim() || !window.confirm(`Confirmer la réception de ${(commission / 100).toFixed(2)} € ?`)) return;
    setMessage('');
    setErrorMsg('');
    try {
      const call = httpsCallable<{ rideId: string; reference: string }, unknown>(
        getFunctions(undefined, 'europe-west1'),
        'recordCashCommission'
      );
      await call({ rideId, reference: reference.trim() });
      setMessage('Réception espèces enregistrée.');
      await fetchRides();
    } catch (err) {
      setErrorMsg(formatAdminCallableError(err));
    }
  };

  const handleRefund = async (ride: Ride) => {
    if (!ride.paymentIntentId) return;
    if (!window.confirm(`Rembourser le paiement Stripe (${ride.paymentIntentId}) pour cette course ?`)) return;
    setRefunding(ride.id);
    setMessage('');
    setErrorMsg('');
    try {
      const call = httpsCallable<{ paymentIntentId: string }, { refundId: string; status: string }>(
        getFunctions(undefined, 'europe-west1'),
        'refundPaymentIntent'
      );
      const result = await call({ paymentIntentId: ride.paymentIntentId });
      await updateDoc(doc(db, 'rides', ride.id), {
        refundId: result.data.refundId,
        refundStatus: result.data.status,
        refundedAt: serverTimestamp(),
      });
      await logAdminAudit('ride_refunded', 'ride', ride.id, {
        paymentIntentId: ride.paymentIntentId,
        refundId: result.data.refundId,
      });
      setMessage(`Remboursement effectué (${result.data.refundId}).`);
      await fetchRides();
    } catch (err) {
      setErrorMsg(
        `Remboursement impossible : ${formatAdminCallableError(err)} (vérifiez que la fonction serveur refundPaymentIntent et Secret Manager sont activés sur gmh-vtc-498613).`
      );
    } finally {
      setRefunding(null);
    }
  };

  const handleMarkTreated = async (ride: Ride) => {
    setActionBusy(true);
    setMessage('');
    setErrorMsg('');
    try {
      const targetCollection = ride.source === 'scheduled_rides' ? 'scheduled_rides' : 'rides';
      await updateDoc(doc(db, targetCollection, ride.id), {
        adminNotificationDismissed: true,
        adminNotificationDismissedAt: serverTimestamp(),
      });
      await logAdminAudit('ride_notification_dismissed', 'ride', ride.id, {
        status: ride.status,
        settlementStatus: ride.paymentSettlement?.status || '',
      });
      setRides((prev) =>
        prev.map((r) => (r.id === ride.id && r.source === ride.source ? { ...r, adminNotificationDismissed: true } : r))
      );
      showToast('Notification effacée (course marquée traitée).', 'success');
    } catch (err) {
      console.error(err);
      setErrorMsg("Impossible de marquer la notification comme traitée.");
    } finally {
      setActionBusy(false);
    }
  };

  const handleAssignDriver = async (ride: Ride) => {
    if (!assignDriverId) return;
    const driver = approvedDrivers.find((d) => d.id === assignDriverId);
    if (!driver) return;
    if (
      ride.vehicleType &&
      ride.vehicleType !== 'Bonus Quête' &&
      !driver.vehicleCategories.includes(ride.vehicleType)
    ) {
      setErrorMsg(
        `Le chauffeur ${driver.name} n'est pas habilité pour la catégorie « ${ride.vehicleType} ». Ajoutez cette catégorie dans sa fiche chauffeur avant de l'assigner.`
      );
      return;
    }
    setActionBusy(true);
    setMessage('');
    setErrorMsg('');
    try {
      const targetCollection = ride.source === 'scheduled_rides' ? 'scheduled_rides' : 'rides';
      if (ride.status === 'scheduled') {
        await updateDoc(doc(db, targetCollection, ride.id), {
          acceptedByDriverId: driver.id,
          acceptedByDriverName: driver.name,
          acceptedAt: serverTimestamp(),
          updatedAt: serverTimestamp(),
        });
      } else if (ride.status === 'pending') {
        // Keep status 'pending' so the driver's app immediately receives the
        // incoming ride alert and accepts it through acceptDriverRide.
        await updateDoc(doc(db, targetCollection, ride.id), {
          driverId: null,
          driverName: '',
          targetDriverId: driver.id,
          proposedDrivers: [driver.id],
          declinedDrivers: [],
          assignedByAdmin: true,
          activatedAt: serverTimestamp(),
          adminDispatchAt: serverTimestamp(),
          updatedAt: serverTimestamp(),
        });
      } else {
        await updateDoc(doc(db, targetCollection, ride.id), {
          driverId: driver.id,
          driverName: driver.name,
          targetDriverId: driver.id,
          adminDispatchAt: serverTimestamp(),
          updatedAt: serverTimestamp(),
        });
      }
      await logAdminAudit('ride_assigned', 'ride', ride.id, {
        driverId: driver.id,
        driverName: driver.name,
      });
      setMessage(`Chauffeur ${driver.name} assigné à la course.`);
      setAssignDriverId('');
      await fetchRides();
    } catch (err) {
      console.error(err);
      setErrorMsg("Impossible d'assigner ce chauffeur.");
    } finally {
      setActionBusy(false);
    }
  };

  const handleCancelRide = async (ride: Ride) => {
    const reason = window.prompt('Motif de l’annulation par l’administrateur :', 'Annulée par l’administration');
    if (reason === null) return;
    setActionBusy(true);
    setMessage('');
    setErrorMsg('');
    try {
      const targetCollection = ride.source === 'scheduled_rides' ? 'scheduled_rides' : 'rides';
      await updateDoc(doc(db, targetCollection, ride.id), {
        status: 'cancelled',
        cancelReason: reason.trim() || 'Annulée par l’administration',
        cancelledBy: 'admin',
        cancelledAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
      await logAdminAudit('ride_cancelled', 'ride', ride.id, {
        reason: reason.trim() || 'Annulée par l’administration',
      });
      setMessage('Course annulée.');
      await fetchRides();
    } catch (err) {
      console.error(err);
      setErrorMsg("Impossible d'annuler cette course.");
    } finally {
      setActionBusy(false);
    }
  };

  const scheduledRides = useMemo(() => {
    const fromRides = rides.filter((r) => r.status === 'scheduled');
    return [...fromRides, ...scheduledLegacy].sort((a, b) => {
      const aTime = toDateSafe(a.scheduledAt ?? a.createdAt)?.getTime() || 0;
      const bTime = toDateSafe(b.scheduledAt ?? b.createdAt)?.getTime() || 0;
      return aTime - bTime;
    });
  }, [rides, scheduledLegacy]);

  const reviewRides = useMemo(() => {
    return rides.filter(
      (r) =>
        r.paymentReviewStatus === 'pending_admin_review' ||
        (r.safetyCheckRequired &&
          r.safetyCheckStatus !== 'resolved_ok' &&
          r.safetyCheckStatus !== 'resolved_by_admin')
    );
  }, [rides]);

  const handleResolvePaymentReview = async (rideId: string, decision: 'full' | 'half' | 'none') => {
    const labelMap = {
      full: 'Paiement intégral (100 %)',
      half: 'Paiement à 50 %',
      none: 'Pas de paiement (0 %)',
    };
    setActionBusy(true);
    setErrorMsg('');
    try {
      const fn = httpsCallable(getFunctions(undefined, 'europe-west1'), 'resolveRidePaymentReview');
      await fn({ rideId, decision });
      showToast(`Décision enregistrée : ${labelMap[decision]}`, 'success');
      setMessage(`Course vérifiée : ${labelMap[decision]}`);
      await fetchRides();
    } catch (err) {
      console.error(err);
      setErrorMsg(formatAdminCallableError(err));
    } finally {
      setActionBusy(false);
    }
  };

  const activeList = tab === 'scheduled' ? scheduledRides : tab === 'review' ? reviewRides : rides;

  const handleCreateManualRide = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!newRide.pickupAddress.trim() || !newRide.destinationAddress.trim()) {
      showToast('Indiquez les adresses de départ et de destination.', 'error');
      return;
    }
    const price = parseFloat(newRide.price);
    if (!Number.isFinite(price) || price < 0) {
      showToast('Prix invalide.', 'error');
      return;
    }
    setCreating(true);
    try {
      const geocodeAddress = async (queryText: string): Promise<{ lat: number; lng: number } | null> => {
        try {
          const url = `https://nominatim.openstreetmap.org/search?format=json&limit=1&countrycodes=fr&q=${encodeURIComponent(queryText)}`;
          const res = await fetch(url, { headers: { 'Accept-Language': 'fr' } });
          if (!res.ok) return null;
          const results = (await res.json()) as Array<{ lat?: string; lon?: string }>;
          if (!Array.isArray(results) || results.length === 0) return null;
          const lat = Number(results[0].lat);
          const lng = Number(results[0].lon);
          if (!Number.isFinite(lat) || !Number.isFinite(lng)) return null;
          return { lat, lng };
        } catch {
          return null;
        }
      };

      const [pickupCoords, destCoords] = await Promise.all([
        geocodeAddress(newRide.pickupAddress.trim()),
        geocodeAddress(newRide.destinationAddress.trim()),
      ]);
      if (!pickupCoords || !destCoords) {
        showToast(
          `Adresse introuvable (${!pickupCoords ? 'départ' : 'destination'}). Précisez le numéro, la rue, le code postal et la ville.`,
          'error'
        );
        setCreating(false);
        return;
      }

      const selectedDriver = approvedDrivers.find((d) => d.id === newRide.driverId);
      if (selectedDriver && !selectedDriver.vehicleCategories.includes(newRide.vehicleType)) {
        showToast(
          `${selectedDriver.name} n'a pas la catégorie « ${newRide.vehicleType} ».`,
          'error'
        );
        setCreating(false);
        return;
      }
      const selectedClient = clientsList.find((c) => c.id === newRide.clientId);
      const scheduledDate = newRide.scheduledFor ? new Date(newRide.scheduledFor) : null;
      const isScheduled = scheduledDate && !Number.isNaN(scheduledDate.getTime()) && scheduledDate.getTime() > Date.now();
      const paymentMethod = newRide.vehicleType === 'Groupe' ? 'Espèces' : newRide.paymentMethod;
      const status = isScheduled ? 'scheduled' : 'pending';
      const resolvedClientName = newRide.clientName.trim() || selectedClient?.name || 'Client téléphone';

      const payload: Record<string, unknown> = {
        clientId: newRide.clientId || '',
        userId: newRide.clientId || '',
        clientName: resolvedClientName,
        status,
        vehicleType: newRide.vehicleType,
        price,
        basePrice: price,
        paymentMethod,
        pickupAddress: newRide.pickupAddress.trim(),
        pickupLat: pickupCoords.lat,
        pickupLng: pickupCoords.lng,
        pickup: { address: newRide.pickupAddress.trim(), lat: pickupCoords.lat, lng: pickupCoords.lng },
        destinationAddress: newRide.destinationAddress.trim(),
        destinationLat: destCoords.lat,
        destinationLng: destCoords.lng,
        destination: { address: newRide.destinationAddress.trim(), lat: destCoords.lat, lng: destCoords.lng },
        dropoff: { address: newRide.destinationAddress.trim(), lat: destCoords.lat, lng: destCoords.lng },
        createdBy: 'admin',
        createdAt: serverTimestamp(),
        activatedAt: serverTimestamp(),
      };
      if (isScheduled && scheduledDate) {
        payload.scheduledAt = Timestamp.fromDate(scheduledDate);
        if (selectedDriver) {
          payload.acceptedByDriverId = selectedDriver.id;
          payload.acceptedByDriverName = selectedDriver.name;
          payload.acceptedAt = serverTimestamp();
        }
      } else if (selectedDriver) {
        payload.targetDriverId = selectedDriver.id;
        payload.proposedDrivers = [selectedDriver.id];
        payload.declinedDrivers = [];
        payload.assignedByAdmin = true;
        payload.adminDispatchAt = serverTimestamp();
      } else {
        payload.targetDriverId = null;
        payload.proposedDrivers = [];
        payload.declinedDrivers = [];
      }

      const ref = await addDoc(collection(db, 'rides'), payload);
      await logAdminAudit('ride_created_manual', 'ride', ref.id, {
        clientName: resolvedClientName,
        vehicleType: newRide.vehicleType,
        price,
        status,
      });
      showToast('Course manuelle créée avec succès.', 'success');
      setCreateOpen(false);
      setNewRide({
        clientId: '',
        clientName: '',
        pickupAddress: '',
        destinationAddress: '',
        vehicleType: 'Éco',
        price: '20',
        paymentMethod: 'Espèces',
        scheduledFor: '',
        driverId: '',
      });
      await fetchRides();
    } catch (err) {
      showToast(formatAdminCallableError(err), 'error');
    } finally {
      setCreating(false);
    }
  };

  const filteredRides = useMemo(() => {
    const term = search.trim().toLowerCase();
    const fromMs = dateFrom ? new Date(`${dateFrom}T00:00:00`).getTime() : null;
    const toMs = dateTo ? new Date(`${dateTo}T23:59:59.999`).getTime() : null;
    return activeList.filter((ride) => {
      if (statusFilter !== 'all' && ride.status !== statusFilter) return false;
      if (paymentFilter !== 'all') {
        const isCash = (ride.paymentMethod || '').toLowerCase().includes('esp');
        if (paymentFilter === 'cash' && !isCash) return false;
        if (paymentFilter === 'card' && isCash) return false;
      }
      if (settlementFilter !== 'all') {
        if (settlementFilter === 'refunded' && !ride.refundId) return false;
        else if (settlementFilter !== 'refunded' && ride.paymentSettlement?.status !== settlementFilter) return false;
      }
      if (fromMs !== null || toMs !== null) {
        const d = toDateSafe(tab === 'scheduled' ? (ride.scheduledAt ?? ride.createdAt) : ride.createdAt);
        const ms = d ? d.getTime() : null;
        if (ms === null) return false;
        if (fromMs !== null && ms < fromMs) return false;
        if (toMs !== null && ms > toMs) return false;
      }
      if (!term) return true;
      return (
        ride.id.toLowerCase().includes(term) ||
        (ride.groupId || '').toLowerCase().includes(term) ||
        resolveClientName(ride).toLowerCase().includes(term) ||
        resolveDriverName(ride).toLowerCase().includes(term) ||
        (ride.pickup.address || ride.pickup.name || '').toLowerCase().includes(term) ||
        (ride.destination.address || ride.destination.shortName || '').toLowerCase().includes(term)
      );
    });
  }, [activeList, search, statusFilter, paymentFilter, settlementFilter, dateFrom, dateTo, tab, resolveClientName, resolveDriverName]);

  const exportRidesCsv = () => {
    downloadCsv(
      tab === 'scheduled' ? 'reservations-programmees.csv' : 'courses-gmh-vtc.csv',
      [
        'ID',
        'Date',
        'Prévue pour',
        'Statut',
        'Client',
        'Chauffeur',
        'Véhicule',
        'Départ',
        'Arrivée',
        'Prix (EUR)',
        'Prix final (EUR)',
        'Commission (EUR)',
        'Net chauffeur (EUR)',
        'Pourboire (EUR)',
        'Paiement',
        'ID paiement Stripe',
        'ID transfert Stripe',
      ],
      filteredRides.map((r) => [
        r.id,
        toDateSafe(r.createdAt)?.toLocaleString('fr-FR') || '',
        toDateSafe(r.scheduledAt)?.toLocaleString('fr-FR') || '',
        getRideStatusLabel(r.status),
        resolveClientName(r),
        resolveDriverName(r),
        r.vehicleType || '',
        formatAddress(r.pickup.address || r.pickup.name, ''),
        formatAddress(r.destination.address || r.destination.shortName, ''),
        r.price.toFixed(2),
        r.finalPrice !== undefined ? r.finalPrice.toFixed(2) : '',
        r.commissionAmount !== undefined ? r.commissionAmount.toFixed(2) : '',
        r.driverPayout !== undefined ? r.driverPayout.toFixed(2) : '',
        r.tipAmount !== undefined ? r.tipAmount.toFixed(2) : '',
        r.paymentMethod || '',
        r.paymentIntentId || '',
        r.stripeTransferId || '',
      ])
    );
  };

  return (
    <div>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '20px', flexWrap: 'wrap', gap: '12px' }}>
        <div className="tab-bar">
          <button className={`tab-btn ${tab === 'all' ? 'active' : ''}`} onClick={() => setTab('all')}>
            <Navigation size={15} /> Toutes les courses ({rides.length})
          </button>
          <button className={`tab-btn ${tab === 'scheduled' ? 'active' : ''}`} onClick={() => setTab('scheduled')}>
            <CalendarClock size={15} /> Réservations programmées ({scheduledRides.length})
          </button>
          <button className={`tab-btn ${tab === 'review' ? 'active' : ''}`} onClick={() => setTab('review')} style={reviewRides.length > 0 ? { color: '#f59e0b' } : undefined}>
            <AlertTriangle size={15} /> À vérifier ({reviewRides.length})
          </button>
        </div>

        <div style={{ display: 'flex', gap: '10px', flexWrap: 'wrap' }}>
          <button className="btn btn-outline" onClick={exportRidesCsv}>
            <Download size={16} /> Export CSV
          </button>
          <button className="btn btn-primary" onClick={() => setCreateOpen(true)}>
            <Plus size={16} /> Nouvelle course
          </button>
        </div>
      </div>

      <div style={{ display: 'flex', gap: '12px', marginBottom: '18px', flexWrap: 'wrap', alignItems: 'center' }}>
        <div style={{ display: 'flex', alignItems: 'center', background: 'rgba(15, 23, 42, 0.6)', border: '1px solid var(--border-color)', borderRadius: '8px', padding: '0 12px', flex: '1 1 260px', maxWidth: '380px' }}>
          <Search size={16} color="var(--text-secondary)" />
          <input
            type="text"
            placeholder="Rechercher (ID, client, chauffeur, adresse...)"
            style={{ background: 'transparent', border: 'none', color: 'var(--text-primary)', padding: '9px', width: '100%', outline: 'none' }}
            value={search}
            onChange={(e) => setSearch(e.target.value)}
          />
        </div>

        {tab === 'all' && (
          <select className="input-field" style={{ width: 'auto' }} value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
            <option value="all">Tous les statuts</option>
            <option value="pending">En attente</option>
            <option value="scheduled">Programmée</option>
            <option value="accepted">Acceptée</option>
            <option value="arrived">Chauffeur arrivé</option>
            <option value="in_progress">En cours</option>
            <option value="completed">Terminée</option>
            <option value="cancelled">Annulée</option>
          </select>
        )}

        <select className="input-field" style={{ width: 'auto' }} value={paymentFilter} onChange={(e) => setPaymentFilter(e.target.value)}>
          <option value="all">Tous paiements</option>
          <option value="card">Carte / Stripe</option>
          <option value="cash">Espèces</option>
        </select>

        <select className="input-field" style={{ width: 'auto' }} value={settlementFilter} onChange={(e) => setSettlementFilter(e.target.value)}>
          <option value="all">Tous règlements</option>
          <option value="review">À vérifier</option>
          <option value="retry_needed">Nouvelle tentative</option>
          <option value="cash_commission_due">Commission espèces due</option>
          <option value="balance_due">Solde client dû</option>
          <option value="cancellation_fee_captured">Frais d'annulation prélevés</option>
          <option value="transferred">Transférée</option>
          <option value="refunded">Remboursée</option>
        </select>

        <input type="date" className="input-field" style={{ width: 'auto' }} value={dateFrom} onChange={(e) => setDateFrom(e.target.value)} title="Date de début" />
        <input type="date" className="input-field" style={{ width: 'auto' }} value={dateTo} onChange={(e) => setDateTo(e.target.value)} title="Date de fin" />

        {tab === 'all' && rides.length >= rideLimit && (
          <button className="btn btn-outline" onClick={() => setRideLimit((l) => l + 200)}>
            Charger plus ({rideLimit}+)
          </button>
        )}
      </div>

      {message && (
        <div style={{ padding: '10px 14px', marginBottom: '14px', borderRadius: '8px', background: 'rgba(16, 185, 129, 0.15)', border: '1px solid var(--success-color)', color: '#6ee7b7', fontSize: '0.875rem' }}>
          {message}
        </div>
      )}
      {errorMsg && (
        <div style={{ padding: '10px 14px', marginBottom: '14px', borderRadius: '8px', background: 'rgba(239, 68, 68, 0.15)', border: '1px solid var(--error-color)', color: '#fca5a5', fontSize: '0.875rem' }}>
          {errorMsg}
        </div>
      )}

      <div className="glass-panel table-container">
        {loading ? (
          <div style={{ padding: '40px', textAlign: 'center', color: 'var(--text-secondary)' }}>Chargement des courses...</div>
        ) : (
          <table>
            <thead>
              <tr>
                <th>{tab === 'scheduled' ? 'Prévue pour' : 'Date'}</th>
                <th>Client / Chauffeur</th>
                <th>Départ → Arrivée</th>
                <th>Prix</th>
                <th>Statut</th>
                <th>Règlement</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {filteredRides.map((ride) => {
                const dateObj = tab === 'scheduled'
                  ? toDateSafe(ride.scheduledAt ?? ride.createdAt)
                  : toDateSafe(ride.createdAt);
                const dateLabel = dateObj
                  ? dateObj.toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })
                  : '—';
                const isBonus = ride.vehicleType === 'Bonus Quête';
                const clientLabel = resolveClientName(ride);
                const assignedDriver = resolveDriverName(ride);
                const priceDisplay = isBonus ? (ride.tipAmount ?? 0) : (ride.finalPrice ?? ride.price);

                return (
                  <tr key={`${ride.source}-${ride.id}`} onClick={() => { setSelectedRide(ride); setAssignDriverId(''); }} style={{ cursor: 'pointer' }}>
                    <td style={{ whiteSpace: 'nowrap' }}>{dateLabel}</td>
                    <td>
                      <div style={{ fontSize: '0.85rem', display: 'flex', alignItems: 'center', gap: '6px', flexWrap: 'wrap' }}>
                        <span style={{ fontWeight: 500, color: isBonus ? '#fbbf24' : 'inherit' }}>{clientLabel}</span>
                        {ride.groupId && (
                          <span className="badge badge-info" style={{ fontSize: '0.65rem' }} title={`Groupe ${ride.groupId}`}>
                            Groupe {ride.groupId.slice(0, 4)}
                          </span>
                        )}
                      </div>
                      <div style={{ fontSize: '0.75rem', color: assignedDriver ? 'var(--text-secondary)' : '#fbbf24' }}>
                        {assignedDriver || 'Aucun chauffeur'}
                      </div>
                      {(ride.clientId || ride.driverId) && !isBonus && (
                        <div style={{ fontSize: '0.65rem', color: 'var(--text-secondary)', opacity: 0.55, fontFamily: 'monospace' }}>
                          #{ride.id.slice(0, 6)}
                        </div>
                      )}
                    </td>
                    <td style={{ maxWidth: '260px' }}>
                      <div style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', fontSize: '0.85rem' }}>
                        {ride.pickup.address || ride.pickup.name || 'Inconnue'}
                      </div>
                      <div style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', fontSize: '0.78rem', color: 'var(--text-secondary)' }}>
                        → {ride.destination.address || ride.destination.shortName || 'Inconnue'}
                      </div>
                    </td>
                    <td style={{ fontWeight: '600', whiteSpace: 'nowrap', color: isBonus ? '#10b981' : 'inherit' }}>
                      {isBonus ? `+${priceDisplay.toFixed(2)} €` : `${priceDisplay.toFixed(2)} €`}
                    </td>
                    <td>{getStatusBadge(ride.status)}</td>
                    <td style={{ fontSize: '0.82rem' }}>
                      <div>{paymentLabel(ride)}</div>
                      {ride.status === 'completed' && ['review', 'retry_needed'].includes(ride.paymentSettlement?.status || '') && (
                        <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap', marginTop: 4 }}>
                          <button
                            className="btn btn-outline"
                            style={{ padding: '3px 8px', fontSize: '0.75rem' }}
                            disabled={retrying !== null}
                            onClick={(e) => { e.stopPropagation(); void retrySettlement(ride.id); }}
                          >
                            Relancer
                          </button>
                          {!ride.adminNotificationDismissed && (
                            <button
                              className="btn btn-outline"
                              style={{ padding: '3px 8px', fontSize: '0.75rem', borderColor: 'var(--success-color)', color: 'var(--success-color)' }}
                              disabled={actionBusy}
                              onClick={(e) => { e.stopPropagation(); void handleMarkTreated(ride); }}
                            >
                              Traité
                            </button>
                          )}
                        </div>
                      )}
                      {ride.status === 'scheduled' && !ride.acceptedByDriverId && !ride.adminNotificationDismissed && (
                        <button
                          className="btn btn-outline"
                          style={{ marginTop: 4, padding: '3px 8px', fontSize: '0.75rem', borderColor: 'var(--success-color)', color: 'var(--success-color)' }}
                          disabled={actionBusy}
                          onClick={(e) => { e.stopPropagation(); void handleMarkTreated(ride); }}
                        >
                          Traité
                        </button>
                      )}
                      {ride.paymentSettlement?.status === 'cash_commission_due' && (
                        <button
                          className="btn btn-outline"
                          style={{ marginTop: 4, padding: '3px 8px', fontSize: '0.75rem' }}
                          onClick={(e) => { e.stopPropagation(); void recordCash(ride.id, ride.paymentSettlement?.remainingDueCents ?? ride.paymentSettlement?.commission ?? 0); }}
                        >
                          Saisir reçu
                        </button>
                      )}
                    </td>
                    <td onClick={(e) => e.stopPropagation()}>
                      <button
                        className="btn btn-outline"
                        style={{ padding: '4px 8px' }}
                        title="Détails et actions"
                        onClick={() => { setSelectedRide(ride); setAssignDriverId(''); }}
                      >
                        <Eye size={16} />
                      </button>
                    </td>
                  </tr>
                );
              })}
              {filteredRides.length === 0 && (
                <tr>
                  <td colSpan={7} style={{ textAlign: 'center', padding: '24px', color: 'var(--text-secondary)' }}>
                    Aucune course trouvée.
                  </td>
                </tr>
              )}
            </tbody>
          </table>
        )}
      </div>

      {selectedRide && (
        <div style={{ position: 'fixed', inset: 0, backgroundColor: 'rgba(0,0,0,0.75)', zIndex: 120, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '16px' }}>
          <div className="glass-panel animate-fade-in" style={{ width: '100%', maxWidth: '720px', maxHeight: '90vh', display: 'flex', flexDirection: 'column' }}>
            <div style={{ padding: '20px 24px', borderBottom: '1px solid var(--border-color)', display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <div>
                <h2 style={{ fontSize: '1.15rem', display: 'flex', alignItems: 'center', gap: '10px', flexWrap: 'wrap' }}>
                  Détails de la course {getStatusBadge(selectedRide.status)}
                </h2>
                <p style={{ color: 'var(--text-secondary)', fontSize: '0.8rem', fontFamily: 'monospace', marginTop: 4 }}>
                  ID : {selectedRide.id} {selectedRide.source === 'scheduled_rides' ? '(ancienne collection)' : ''}
                </p>
              </div>
              <button onClick={() => setSelectedRide(null)} style={{ background: 'none', border: 'none', color: 'var(--text-primary)', cursor: 'pointer' }}>
                <X size={24} />
              </button>
            </div>

            <div style={{ padding: '24px', overflowY: 'auto', flex: 1, display: 'flex', flexDirection: 'column', gap: '16px' }}>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: '12px' }}>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '12px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Départ</div>
                  <div style={{ fontSize: '0.9rem' }}>{selectedRide.pickup.address || selectedRide.pickup.name || '—'}</div>
                </div>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '12px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Arrivée</div>
                  <div style={{ fontSize: '0.9rem' }}>{selectedRide.destination.address || selectedRide.destination.shortName || '—'}</div>
                </div>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '12px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Client</div>
                  <div style={{ fontSize: '0.9rem' }}>{resolveClientName(selectedRide)}</div>
                  {selectedRide.clientId && (
                    <div style={{ fontSize: '0.68rem', color: 'var(--text-secondary)', opacity: 0.65, fontFamily: 'monospace', marginTop: 2 }}>
                      ID : {selectedRide.clientId}
                    </div>
                  )}
                </div>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '12px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Chauffeur</div>
                  <div style={{ fontSize: '0.9rem' }}>{resolveDriverName(selectedRide) || 'Non assigné'}</div>
                  {(selectedRide.driverId || selectedRide.acceptedByDriverId) && (
                    <div style={{ fontSize: '0.68rem', color: 'var(--text-secondary)', opacity: 0.65, fontFamily: 'monospace', marginTop: 2 }}>
                      ID : {selectedRide.driverId || selectedRide.acceptedByDriverId}
                    </div>
                  )}
                </div>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '12px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Catégorie / Paiement</div>
                  <div style={{ fontSize: '0.9rem' }}>{selectedRide.vehicleType || '—'} · {selectedRide.paymentMethod || '—'}</div>
                </div>
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '12px', borderRadius: '8px' }}>
                  <div style={{ fontSize: '0.75rem', color: 'var(--text-secondary)' }}>Tarification</div>
                  <div style={{ fontSize: '0.9rem' }}>
                    Base : {selectedRide.price.toFixed(2)} €
                    {selectedRide.finalPrice !== undefined ? ` · Final : ${selectedRide.finalPrice.toFixed(2)} €` : ''}
                    {selectedRide.tipAmount ? ` · Pourboire : ${selectedRide.tipAmount.toFixed(2)} €` : ''}
                  </div>
                  {(selectedRide.commissionAmount !== undefined || selectedRide.driverPayout !== undefined) && (
                    <div style={{ fontSize: '0.8rem', color: 'var(--text-secondary)', marginTop: 4 }}>
                      Commission : {selectedRide.commissionAmount?.toFixed(2) ?? '—'} € · Net chauffeur : {selectedRide.driverPayout?.toFixed(2) ?? '—'} €
                    </div>
                  )}
                </div>
              </div>

              {(selectedRide.paymentIntentId || selectedRide.stripeTransferId || selectedRide.refundId) && (
                <div style={{ background: 'rgba(0,0,0,0.2)', padding: '12px', borderRadius: '8px', fontSize: '0.82rem', fontFamily: 'monospace' }}>
                  {selectedRide.paymentIntentId && <div>Paiement Stripe : {selectedRide.paymentIntentId}</div>}
                  {selectedRide.stripeTransferId && <div>Transfert : {selectedRide.stripeTransferId}</div>}
                  {selectedRide.refundId && <div>Remboursement : {selectedRide.refundId} ({getRefundStatusLabel(selectedRide.refundStatus)})</div>}
                </div>
              )}

              {selectedRide.cancelReason && (
                <div style={{ background: 'rgba(239, 68, 68, 0.12)', border: '1px solid rgba(239, 68, 68, 0.3)', padding: '12px', borderRadius: '8px', fontSize: '0.88rem' }}>
                  <strong>Motif d’annulation ({getCancelledByLabel(selectedRide.cancelledBy)}) :</strong> {selectedRide.cancelReason}
                </div>
              )}

              {(selectedRide.safetyCheckRequired || selectedRide.paymentReviewStatus === 'pending_admin_review') && (
                <div style={{ background: 'rgba(245, 158, 11, 0.12)', border: '1px solid rgba(245, 158, 11, 0.4)', padding: '14px', borderRadius: '10px', display: 'flex', flexDirection: 'column', gap: '10px' }}>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '8px' }}>
                    <strong style={{ display: 'flex', alignItems: 'center', gap: '6px', color: '#f59e0b' }}>
                      <AlertTriangle size={16} /> Vérification de sécurité / paiement
                    </strong>
                    <span style={{ fontSize: '0.8rem', opacity: 0.85 }}>
                      Statut : {selectedRide.paymentReviewStatus || selectedRide.safetyCheckStatus || 'pending_admin_review'}
                    </span>
                  </div>
                  <div style={{ fontSize: '0.84rem', display: 'grid', gap: '4px' }}>
                    <div>
                      Raison : {selectedRide.safetyCheckReason === 'both'
                        ? 'Fin rapide + hors zone (±200 m)'
                        : selectedRide.safetyCheckReason === 'early_completion'
                          ? 'Course terminée très rapidement'
                          : 'Fin de course hors zone (±200 m)'}
                      {selectedRide.dropoffDistanceMeters !== undefined ? ` (${selectedRide.dropoffDistanceMeters} m)` : ''}
                    </div>
                    <div>
                      Chauffeur : {selectedRide.safetyCheckDriverResponse?.status === 'ok'
                        ? 'Ça va, merci'
                        : selectedRide.safetyCheckDriverResponse?.status === 'incident'
                          ? `Incident — ${selectedRide.safetyCheckDriverResponse.incidentType || 'Autre'}${selectedRide.safetyCheckDriverResponse.note ? ` (${selectedRide.safetyCheckDriverResponse.note})` : ''}`
                          : 'En attente de réponse'}
                    </div>
                    <div>
                      Client : {selectedRide.safetyCheckClientResponse?.status === 'ok'
                        ? 'Ça va, merci'
                        : selectedRide.safetyCheckClientResponse?.status === 'incident'
                          ? `Incident — ${selectedRide.safetyCheckClientResponse.incidentType || 'Autre'}${selectedRide.safetyCheckClientResponse.note ? ` (${selectedRide.safetyCheckClientResponse.note})` : ''}`
                          : 'En attente de réponse'}
                    </div>
                  </div>
                  <div style={{ display: 'flex', gap: '8px', flexWrap: 'wrap', marginTop: '4px' }}>
                    <button
                      className="btn btn-primary"
                      style={{ background: '#10b981', borderColor: '#10b981', padding: '7px 12px', fontSize: '0.82rem' }}
                      disabled={actionBusy}
                      onClick={() => void handleResolvePaymentReview(selectedRide.id, 'full')}
                    >
                      Paiement intégral (100 %)
                    </button>
                    <button
                      className="btn btn-outline"
                      style={{ borderColor: '#f59e0b', color: '#f59e0b', padding: '7px 12px', fontSize: '0.82rem' }}
                      disabled={actionBusy}
                      onClick={() => void handleResolvePaymentReview(selectedRide.id, 'half')}
                    >
                      Paiement à 50 %
                    </button>
                    <button
                      className="btn btn-outline"
                      style={{ borderColor: '#ef4444', color: '#ef4444', padding: '7px 12px', fontSize: '0.82rem' }}
                      disabled={actionBusy}
                      onClick={() => void handleResolvePaymentReview(selectedRide.id, 'none')}
                    >
                      Pas de paiement (0 %)
                    </button>
                  </div>
                </div>
              )}

              {(selectedRide.clientRating || selectedRide.driverRating) && (
                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '12px' }}>
                  {selectedRide.clientRating && (
                    <div style={{ background: 'rgba(0,0,0,0.2)', padding: '12px', borderRadius: '8px', fontSize: '0.85rem' }}>
                      <div style={{ color: 'var(--text-secondary)', fontSize: '0.75rem' }}>Note client → chauffeur</div>
                      <div>{selectedRide.clientRating} / 5 {selectedRide.clientFeedback ? `— « ${selectedRide.clientFeedback} »` : ''}</div>
                    </div>
                  )}
                  {selectedRide.driverRating && (
                    <div style={{ background: 'rgba(0,0,0,0.2)', padding: '12px', borderRadius: '8px', fontSize: '0.85rem' }}>
                      <div style={{ color: 'var(--text-secondary)', fontSize: '0.75rem' }}>Note chauffeur → client</div>
                      <div>{selectedRide.driverRating} / 5 {selectedRide.driverFeedback ? `— « ${selectedRide.driverFeedback} »` : ''}</div>
                    </div>
                  )}
                </div>
              )}

              {['pending', 'scheduled', 'accepted'].includes(selectedRide.status) && (
                <div style={{ background: 'rgba(59, 130, 246, 0.08)', border: '1px solid rgba(59, 130, 246, 0.25)', padding: '14px', borderRadius: '10px' }}>
                  <h4 style={{ fontSize: '0.9rem', marginBottom: '10px', display: 'flex', alignItems: 'center', gap: '6px' }}>
                    <UserCheck size={16} /> Dispatch / Réaffecter un chauffeur
                  </h4>
                  <div style={{ display: 'flex', gap: '10px', flexWrap: 'wrap' }}>
                    <select
                      className="input-field"
                      style={{ flex: '1 1 220px' }}
                      value={assignDriverId}
                      onChange={(e) => setAssignDriverId(e.target.value)}
                    >
                      <option value="">Sélectionner un chauffeur validé...</option>
                      {approvedDrivers.map((d) => {
                        const compatible = !selectedRide.vehicleType || d.vehicleCategories.includes(selectedRide.vehicleType);
                        return (
                          <option key={d.id} value={d.id} disabled={!compatible}>
                            {d.name} {d.vehicleCategories.length ? `(${d.vehicleCategories.join(', ')})` : '(Aucune catégorie)'}{!compatible ? ' — incompatible' : ''}
                          </option>
                        );
                      })}
                    </select>
                    <button
                      className="btn btn-primary"
                      disabled={!assignDriverId || actionBusy}
                      onClick={() => void handleAssignDriver(selectedRide)}
                    >
                      Assigner
                    </button>
                  </div>
                </div>
              )}
            </div>

            <div style={{ padding: '16px 24px', borderTop: '1px solid var(--border-color)', background: 'rgba(0,0,0,0.2)', display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '10px' }}>
              <div style={{ display: 'flex', gap: '10px', flexWrap: 'wrap' }}>
                {!['completed', 'cancelled'].includes(selectedRide.status) && (
                  <button
                    className="btn btn-outline"
                    style={{ borderColor: 'var(--error-color)', color: 'var(--error-color)' }}
                    disabled={actionBusy}
                    onClick={() => void handleCancelRide(selectedRide)}
                  >
                    <Ban size={16} /> Annuler la course
                  </button>
                )}
                {selectedRide.paymentIntentId && !selectedRide.refundId && (
                  <button
                    className="btn btn-outline"
                    style={{ borderColor: '#f59e0b', color: '#fbbf24' }}
                    disabled={refunding === selectedRide.id}
                    onClick={() => void handleRefund(selectedRide)}
                  >
                    <RotateCcw size={16} /> {refunding === selectedRide.id ? 'Remboursement...' : 'Rembourser Stripe'}
                  </button>
                )}
              </div>
              <button className="btn btn-primary" onClick={() => setSelectedRide(null)}>Fermer</button>
            </div>
          </div>
        </div>
      )}

      {createOpen && (
        <div style={{ position: 'fixed', inset: 0, background: 'rgba(0,0,0,0.72)', zIndex: 1100, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '20px' }}>
          <div className="glass-panel" style={{ width: '100%', maxWidth: '560px', maxHeight: '90vh', overflowY: 'auto', padding: '24px' }}>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '16px' }}>
              <h3 style={{ fontSize: '1.15rem', margin: 0 }}>Nouvelle course manuelle</h3>
              <button className="btn btn-outline" style={{ padding: '4px 8px' }} onClick={() => setCreateOpen(false)}><X size={16} /></button>
            </div>
            <form onSubmit={handleCreateManualRide} style={{ display: 'flex', flexDirection: 'column', gap: '12px' }}>
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '10px' }}>
                <div>
                  <label style={{ display: 'block', fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: 4 }}>Client existant (optionnel)</label>
                  <select className="input-field" value={newRide.clientId} onChange={(e) => setNewRide({ ...newRide, clientId: e.target.value })}>
                    <option value="">— Client téléphone —</option>
                    {clientsList.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
                  </select>
                </div>
                <div>
                  <label style={{ display: 'block', fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: 4 }}>Nom affiché client</label>
                  <input className="input-field" placeholder="Ex: M. Dupont" value={newRide.clientName} onChange={(e) => setNewRide({ ...newRide, clientName: e.target.value })} />
                </div>
              </div>
              <div>
                <label style={{ display: 'block', fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: 4 }}>Adresse de départ *</label>
                <input className="input-field" required placeholder="Ex: 19 Place de la Gare, 35000 Rennes" value={newRide.pickupAddress} onChange={(e) => setNewRide({ ...newRide, pickupAddress: e.target.value })} />
              </div>
              <div>
                <label style={{ display: 'block', fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: 4 }}>Destination *</label>
                <input className="input-field" required placeholder="Ex: Rue de la Buhotière, 35136 Saint-Jacques-de-la-Lande" value={newRide.destinationAddress} onChange={(e) => setNewRide({ ...newRide, destinationAddress: e.target.value })} />
              </div>
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: '10px' }}>
                <div>
                  <label style={{ display: 'block', fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: 4 }}>Catégorie</label>
                  <select
                    className="input-field"
                    value={newRide.vehicleType}
                    onChange={(e) => setNewRide({
                      ...newRide,
                      vehicleType: e.target.value,
                      paymentMethod: e.target.value === 'Groupe' ? 'Espèces' : newRide.paymentMethod,
                    })}
                  >
                    <option value="Éco">Éco</option>
                    <option value="Élec">Élec</option>
                    <option value="Confort">Confort</option>
                    <option value="Premium">Premium</option>
                    <option value="Van">Van</option>
                    <option value="Groupe">Groupe (espèces)</option>
                  </select>
                </div>
                <div>
                  <label style={{ display: 'block', fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: 4 }}>Prix (€) *</label>
                  <input type="number" step="0.5" min="0" required className="input-field" value={newRide.price} onChange={(e) => setNewRide({ ...newRide, price: e.target.value })} />
                </div>
                <div>
                  <label style={{ display: 'block', fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: 4 }}>Paiement</label>
                  <select
                    className="input-field"
                    disabled={newRide.vehicleType === 'Groupe'}
                    value={newRide.vehicleType === 'Groupe' ? 'Espèces' : newRide.paymentMethod}
                    onChange={(e) => setNewRide({ ...newRide, paymentMethod: e.target.value })}
                  >
                    <option value="Espèces">Espèces</option>
                    <option value="Carte Bancaire">Carte Bancaire</option>
                  </select>
                </div>
              </div>
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: '10px' }}>
                <div>
                  <label style={{ display: 'block', fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: 4 }}>Programmée pour (optionnel)</label>
                  <input type="datetime-local" className="input-field" value={newRide.scheduledFor} onChange={(e) => setNewRide({ ...newRide, scheduledFor: e.target.value })} />
                </div>
                <div>
                  <label style={{ display: 'block', fontSize: '0.78rem', color: 'var(--text-secondary)', marginBottom: 4 }}>Assigner à un chauffeur</label>
                  <select className="input-field" value={newRide.driverId} onChange={(e) => setNewRide({ ...newRide, driverId: e.target.value })}>
                    <option value="">— Laisser en attente —</option>
                    {approvedDrivers.map((d) => {
                      const compatible = d.vehicleCategories.includes(newRide.vehicleType);
                      return (
                        <option key={d.id} value={d.id} disabled={!compatible}>
                          {d.name} {d.vehicleCategories.length ? `(${d.vehicleCategories.join(', ')})` : '(Aucune catégorie)'}{!compatible ? ' — incompatible' : ''}
                        </option>
                      );
                    })}
                  </select>
                </div>
              </div>
              <div style={{ display: 'flex', justifyContent: 'flex-end', gap: '10px', marginTop: '8px' }}>
                <button type="button" className="btn btn-outline" onClick={() => setCreateOpen(false)}>Annuler</button>
                <button type="submit" className="btn btn-primary" disabled={creating}>
                  {creating ? 'Création...' : 'Créer la course'}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
};
