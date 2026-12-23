import { useState, useEffect } from 'react';
import { collection, query, where, onSnapshot, doc, getDoc, Timestamp } from 'firebase/firestore';
import { db } from '../firebase';
import { getParisDayKey, getParisHour, parseMoney, toDateSafe, type TimestampLike } from '../utils/firestoreDate';

export interface RideData {
  id: string;
  status: string;
  finalPrice?: number;
  price?: number;
  tipAmount?: number;
  driverId?: string;
  driverName?: string;
  clientId?: string;
  vehicleType?: string;
  pickupAddress?: string;
  destinationAddress?: string;
  pickup?: { address?: string; name?: string };
  destination?: { address?: string; shortName?: string };
  dropoff?: { address?: string; shortName?: string };
  createdAt?: TimestampLike | null;
  completedAt?: TimestampLike | null;
  commissionRate?: number;
  commissionAmount?: number;
  driverPayout?: number;
  paymentMethod?: string;
  paymentSettlement?: { status?: string; commission?: number };
  waitTimeSeconds?: number;
  distanceKm?: number;
  durationMins?: number;
}

export interface DriverRevenueEntry {
  revenue: number;
  commission: number;
  payout: number;
  rides: number;
  questBonuses: number;
  cashCommissionDue: number;
  name: string;
}

export interface FinancialStats {
  totalRevenue: number;
  totalCommission: number;
  totalDriverPayout: number;
  totalQuestBonuses: number;
  commissionRate: number;
  rideCount: number;
  cancelledCount: number;
  activeRides: number;
  averageRideValue: number;
  cancelRate: number;
  revenueByVehicle: Record<string, number>;
  revenueByDriver: Record<string, DriverRevenueEntry>;
  revenueByDay: Record<string, number>;
  commissionByDay: Record<string, number>;
  payoutByDay: Record<string, number>;
  revenueByHour: number[];
  rides: RideData[];
  lastUpdated: Date;
}

type Period = 'today' | 'week' | 'month' | 'year' | 'all';

function getStartDate(period: Period): Date | null {
  const now = new Date();
  switch (period) {
    case 'today':
      return new Date(now.getFullYear(), now.getMonth(), now.getDate());
    case 'week': {
      const d = new Date(now);
      const day = d.getDay();
      const diff = d.getDate() - day + (day === 0 ? -6 : 1);
      return new Date(d.getFullYear(), d.getMonth(), diff);
    }
    case 'month':
      return new Date(now.getFullYear(), now.getMonth(), 1);
    case 'year':
      return new Date(now.getFullYear(), 0, 1);
    case 'all':
      return null;
  }
}

export function useRealtimeRides(period: Period = 'month') {
  const [stats, setStats] = useState<FinancialStats>({
    totalRevenue: 0,
    totalCommission: 0,
    totalDriverPayout: 0,
    totalQuestBonuses: 0,
    commissionRate: 0.20,
    rideCount: 0,
    cancelledCount: 0,
    activeRides: 0,
    averageRideValue: 0,
    cancelRate: 0,
    revenueByVehicle: {},
    revenueByDriver: {},
    revenueByDay: {},
    commissionByDay: {},
    payoutByDay: {},
    revenueByHour: Array(24).fill(0),
    rides: [],
    lastUpdated: new Date(),
  });
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let defaultCommissionRate = 0.20;
    let active = true;
    let activeCount = 0;

    const fetchConfig = async () => {
      try {
        const configDoc = await getDoc(doc(db, 'config', 'pricing'));
        if (configDoc.exists()) {
          const data = configDoc.data();
          const parsed = Number(data.commission ?? 20) / 100;
          if (Number.isFinite(parsed) && parsed >= 0 && parsed <= 1) {
            defaultCommissionRate = parsed;
          }
        }
      } catch (e) {
        console.error('Error fetching commission config:', e);
      }
    };

    const startDate = getStartDate(period);
    // Single-field createdAt filter avoids reading full history and needs no extra composite index.
    const ridesQuery = startDate
      ? query(collection(db, 'rides'), where('createdAt', '>=', Timestamp.fromDate(startDate)))
      : query(collection(db, 'rides'));

    const activeQuery = query(
      collection(db, 'rides'),
      where('status', 'in', ['accepted', 'arrived', 'in_progress'])
    );

    const unsubActive = onSnapshot(
      activeQuery,
      (snap) => {
        activeCount = snap.size;
        setStats((prev) => ({ ...prev, activeRides: activeCount }));
      },
      () => {}
    );

    let unsubscribe: (() => void) | undefined;

    fetchConfig().then(() => {
      if (!active) return;
      unsubscribe = onSnapshot(ridesQuery, (snapshot) => {
        const allRides: RideData[] = [];
        let totalRevenue = 0;
        let totalCommission = 0;
        let totalDriverPayout = 0;
        let totalQuestBonuses = 0;
        let rideCount = 0;
        let cancelledCount = 0;
        const revenueByVehicle: Record<string, number> = {};
        const revenueByDriver: Record<string, DriverRevenueEntry> = {};
        const revenueByDay: Record<string, number> = {};
        const commissionByDay: Record<string, number> = {};
        const payoutByDay: Record<string, number> = {};
        const revenueByHour: number[] = Array(24).fill(0);

        snapshot.docs.forEach((docSnap) => {
          const data = docSnap.data();
          const ride: RideData = {
            id: docSnap.id,
            ...data,
            pickupAddress: data.pickupAddress || data.pickup?.address || data.pickup?.name || '',
            destinationAddress:
              data.destinationAddress ||
              data.destination?.address ||
              data.destination?.shortName ||
              data.dropoff?.address ||
              data.dropoffAddress ||
              '',
          } as RideData;

          const refDate = toDateSafe(data.completedAt) || toDateSafe(data.createdAt);
          if (startDate && refDate && refDate < startDate) return;

          allRides.push(ride);

          if (data.status === 'cancelled') {
            cancelledCount++;
            return;
          }

          if (data.status === 'completed') {
            const driverId = data.driverId;
            if (data.vehicleType === 'Bonus Quête') {
              const bonus = parseMoney(data.tipAmount);
              totalQuestBonuses += bonus;
              if (driverId) {
                if (!revenueByDriver[driverId]) {
                  revenueByDriver[driverId] = {
                    revenue: 0,
                    commission: 0,
                    payout: 0,
                    rides: 0,
                    questBonuses: 0,
                    cashCommissionDue: 0,
                    name: data.driverName || 'Inconnu',
                  };
                }
                revenueByDriver[driverId].questBonuses += bonus;
              }
              return;
            }

            const amount = parseMoney(data.finalPrice ?? data.price);
            const rideRate = typeof data.commissionRate === 'number'
              ? data.commissionRate
              : defaultCommissionRate;
            const commission = typeof data.commissionAmount === 'number'
              ? data.commissionAmount
              : amount * rideRate;
            const payout = typeof data.driverPayout === 'number'
              ? data.driverPayout
              : amount - commission;

            totalRevenue += amount;
            totalCommission += commission;
            totalDriverPayout += payout;
            rideCount++;

            const vType = data.vehicleType || 'Inconnu';
            revenueByVehicle[vType] = (revenueByVehicle[vType] || 0) + amount;

            if (driverId) {
              if (!revenueByDriver[driverId]) {
                revenueByDriver[driverId] = {
                  revenue: 0,
                  commission: 0,
                  payout: 0,
                  rides: 0,
                  questBonuses: 0,
                  cashCommissionDue: 0,
                  name: data.driverName || 'Inconnu',
                };
              }
              revenueByDriver[driverId].revenue += amount;
              revenueByDriver[driverId].commission += commission;
              revenueByDriver[driverId].payout += payout;
              revenueByDriver[driverId].rides++;
              if (data.paymentSettlement?.status === 'cash_commission_due') {
                const dueCents = Number(data.paymentSettlement?.commission ?? Math.round(commission * 100));
                revenueByDriver[driverId].cashCommissionDue += dueCents / 100;
              }
            }

            if (refDate) {
              const dayKey = getParisDayKey(refDate);
              revenueByDay[dayKey] = (revenueByDay[dayKey] || 0) + amount;
              commissionByDay[dayKey] = (commissionByDay[dayKey] || 0) + commission;
              payoutByDay[dayKey] = (payoutByDay[dayKey] || 0) + payout;
              revenueByHour[getParisHour(refDate)] += amount;
            }
          }
        });

        const effectiveRate = totalRevenue > 0 ? totalCommission / totalRevenue : defaultCommissionRate;
        const averageRideValue = rideCount > 0 ? totalRevenue / rideCount : 0;
        const totalRequested = rideCount + cancelledCount;
        const cancelRate = totalRequested > 0 ? (cancelledCount / totalRequested) * 100 : 0;

        setStats({
          totalRevenue,
          totalCommission,
          totalDriverPayout,
          totalQuestBonuses,
          commissionRate: effectiveRate,
          rideCount,
          cancelledCount,
          activeRides: activeCount,
          averageRideValue,
          cancelRate,
          revenueByVehicle,
          revenueByDriver,
          revenueByDay,
          commissionByDay,
          payoutByDay,
          revenueByHour,
          rides: allRides,
          lastUpdated: new Date(),
        });
        setLoading(false);
      });
    });

    return () => {
      active = false;
      unsubActive();
      if (unsubscribe) unsubscribe();
    };
  }, [period]);

  return { stats, loading };
}
