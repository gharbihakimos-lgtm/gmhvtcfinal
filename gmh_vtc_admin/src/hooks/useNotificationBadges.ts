import { useState, useEffect } from 'react';
import { collection, collectionGroup, onSnapshot, query, where } from 'firebase/firestore';
import { db } from '../firebase';

export interface NotificationBadges {
  supportOpen: number;
  pendingDrivers: number;
  pendingVehicles: number;
  ridesAttention: number;
  cashCommissionsDue: number;
}

export function useNotificationBadges(): NotificationBadges {
  const [badges, setBadges] = useState<NotificationBadges>({
    supportOpen: 0,
    pendingDrivers: 0,
    pendingVehicles: 0,
    ridesAttention: 0,
    cashCommissionsDue: 0,
  });

  useEffect(() => {
    let openSupport = 0;
    let openRideTickets = 0;

    const updateSupportCount = () => {
      setBadges((prev) => ({ ...prev, supportOpen: openSupport + openRideTickets }));
    };

    const supportQ = query(collection(db, 'support'), where('status', '==', 'open'));
    const unsubSupport = onSnapshot(
      supportQ,
      (snap) => {
        openSupport = snap.size;
        updateSupportCount();
      },
      () => {
        openSupport = 0;
        updateSupportCount();
      }
    );

    const ticketsQ = query(collection(db, 'support_tickets'), where('status', '==', 'open'));
    const unsubTickets = onSnapshot(
      ticketsQ,
      (snap) => {
        openRideTickets = snap.size;
        updateSupportCount();
      },
      () => {
        openRideTickets = 0;
        updateSupportCount();
      }
    );

    const driversUnsub = onSnapshot(
      collection(db, 'drivers'),
      (snap) => {
        let pending = 0;
        snap.docs.forEach((docSnap) => {
          const s = docSnap.data().status;
          if (s === 'pending' || s === 'pending_approval') pending++;
        });
        setBadges((prev) => ({ ...prev, pendingDrivers: pending }));
      },
      () => {
        setBadges((prev) => ({ ...prev, pendingDrivers: 0 }));
      }
    );

    const ridesScheduledQ = query(collection(db, 'rides'), where('status', '==', 'scheduled'));
    const ridesReviewQ = query(
      collection(db, 'rides'),
      where('paymentSettlement.status', 'in', ['review', 'retry_needed'])
    );
    const cashDueQ = query(
      collection(db, 'rides'),
      where('paymentSettlement.status', '==', 'cash_commission_due')
    );
    let unassignedScheduled = 0;
    let settlementIssues = 0;
    let cashDueCount = 0;
    const updateRidesAttention = () => {
      setBadges((prev) => ({
        ...prev,
        ridesAttention: unassignedScheduled + settlementIssues,
        cashCommissionsDue: cashDueCount,
      }));
    };

    const unsubScheduled = onSnapshot(
      ridesScheduledQ,
      (snap) => {
        unassignedScheduled = snap.docs.filter((d) => {
          const data = d.data();
          return !data.acceptedByDriverId && data.adminNotificationDismissed !== true;
        }).length;
        updateRidesAttention();
      },
      () => {
        unassignedScheduled = 0;
        updateRidesAttention();
      }
    );

    const unsubReview = onSnapshot(
      ridesReviewQ,
      (snap) => {
        settlementIssues = snap.docs.filter((d) => {
          const data = d.data();
          return (
            data.status !== 'cancelled' &&
            data.vehicleType !== 'Bonus Quête' &&
            data.adminNotificationDismissed !== true
          );
        }).length;
        updateRidesAttention();
      },
      () => {
        settlementIssues = 0;
        updateRidesAttention();
      }
    );

    const unsubCashDue = onSnapshot(
      cashDueQ,
      (snap) => {
        cashDueCount = snap.docs.filter((d) => d.data().status === 'completed').length;
        updateRidesAttention();
      },
      () => {
        cashDueCount = 0;
        updateRidesAttention();
      }
    );

    const vehiclesPendingQ = query(collectionGroup(db, 'vehicles'), where('status', '==', 'pending'));
    const unsubVehicles = onSnapshot(
      vehiclesPendingQ,
      (snap) => {
        setBadges((prev) => ({ ...prev, pendingVehicles: snap.size }));
      },
      () => {
        setBadges((prev) => ({ ...prev, pendingVehicles: 0 }));
      }
    );

    return () => {
      unsubSupport();
      unsubTickets();
      driversUnsub();
      unsubScheduled();
      unsubReview();
      unsubCashDue();
      unsubVehicles();
    };
  }, []);

  return badges;
}
