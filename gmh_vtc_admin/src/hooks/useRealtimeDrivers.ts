import { useState, useEffect } from 'react';
import { collection, onSnapshot } from 'firebase/firestore';
import { db } from '../firebase';

const ONLINE_TTL_MS = 90_000;

export interface DriverInfo {
  id: string;
  firstName?: string;
  lastName?: string;
  email?: string;
  phone?: string;
  approved?: boolean;
  rating?: number;
  vehicleType?: string;
  isOnline?: boolean;
}

export interface DriversStats {
  totalDrivers: number;
  approvedDrivers: number;
  pendingDrivers: number;
  activeDrivers: number;
  staleLocations: number;
  drivers: DriverInfo[];
  lastUpdated: Date;
}

export function useRealtimeDrivers() {
  const [stats, setStats] = useState<DriversStats>({
    totalDrivers: 0,
    approvedDrivers: 0,
    pendingDrivers: 0,
    activeDrivers: 0,
    staleLocations: 0,
    drivers: [],
    lastUpdated: new Date(),
  });
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let locationTimestamps: number[] = [];

    const recomputeOnline = () => {
      const now = Date.now();
      let activeCount = 0;
      for (const ts of locationTimestamps) {
        if (ts > 0 && now - ts <= ONLINE_TTL_MS) activeCount++;
      }
      setStats((prev) => ({
        ...prev,
        activeDrivers: activeCount,
        staleLocations: Math.max(0, locationTimestamps.length - activeCount),
        lastUpdated: new Date(),
      }));
    };

    const unsubDrivers = onSnapshot(collection(db, 'drivers'), (snapshot) => {
      const drivers: DriverInfo[] = [];
      let approvedCount = 0;
      let pendingCount = 0;

      snapshot.docs.forEach((docSnap) => {
        const data = docSnap.data();
        drivers.push({
          id: docSnap.id,
          firstName: data.firstName,
          lastName: data.lastName,
          email: data.email,
          phone: data.phone,
          approved: data.status === 'approved',
          rating: data.rating,
          vehicleType: data.vehicle,
        });
        if (data.status === 'approved') approvedCount++;
        if (data.status === 'pending' || data.status === 'pending_approval') pendingCount++;
      });

      setStats((prev) => ({
        ...prev,
        totalDrivers: drivers.length,
        approvedDrivers: approvedCount,
        pendingDrivers: pendingCount,
        drivers,
        lastUpdated: new Date(),
      }));
      setLoading(false);
    });

    const unsubLocations = onSnapshot(collection(db, 'driver_locations'), (snapshot) => {
      locationTimestamps = snapshot.docs.map((docSnap) => {
        const updatedAt = docSnap.data().updatedAt;
        return typeof updatedAt?.toMillis === 'function' ? updatedAt.toMillis() : 0;
      });
      recomputeOnline();
    });

    const timer = window.setInterval(recomputeOnline, 15_000);

    return () => {
      window.clearInterval(timer);
      unsubDrivers();
      unsubLocations();
    };
  }, []);

  return { stats, loading };
}

export function useRealtimeClients() {
  const [totalClients, setTotalClients] = useState(0);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    const unsub = onSnapshot(collection(db, 'users'), (snapshot) => {
      setTotalClients(snapshot.size);
      setLoading(false);
    });
    return () => unsub();
  }, []);

  return { totalClients, loading };
}
