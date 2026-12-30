import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { MapContainer, TileLayer, Marker, Popup, Polyline, useMap } from 'react-leaflet';
import { collection, onSnapshot, query, doc, getDoc, where } from 'firebase/firestore';
import { db } from '../firebase';
import L from 'leaflet';
import { Car, Moon, Sun } from 'lucide-react';
import { getRideStatusLabel } from '../utils/rideStatus';
import { formatAddress } from '../utils/formatAddress';

const carSvg = encodeURIComponent(`
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#f59e0b" stroke="#ffffff" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">
  <path d="M19 17h2c.6 0 1-.4 1-1v-3c0-.9-.7-1.7-1.5-1.9C18.7 10.6 16 10 16 10s-1.3-1.4-2.2-2.3c-.5-.4-1.1-.7-1.8-.7H5c-.6 0-1.1.4-1.4.9l-1.4 2.9A3.7 3.7 0 0 0 2 12v4c0 .6.4 1 1 1h2"/>
  <circle cx="7" cy="17" r="2" fill="#333" stroke="#f59e0b" stroke-width="2"/>
  <path d="M9 17h6"/>
  <circle cx="17" cy="17" r="2" fill="#333" stroke="#f59e0b" stroke-width="2"/>
</svg>
`);

// Custom marker icon for drivers
const driverIcon = new L.Icon({
  iconUrl: `data:image/svg+xml;utf8,${carSvg}`,
  iconSize: [36, 36],
  iconAnchor: [18, 18],
  popupAnchor: [0, -18],
});

interface ActiveDriver {
  id: string;
  lat: number;
  lng: number;
  isOnline: boolean;
  name?: string;
  vehicleType?: string;
  lastSeen: number;
}

interface ActiveRide {
  id: string;
  status: string;
  pickup?: [number, number];
  destination?: [number, number];
  driver?: [number, number];
  pickupAddress?: string;
  destinationAddress?: string;
}

const pointIcon = (color: string) => L.divIcon({
  className: '',
  html: `<div style="width:18px;height:18px;border:3px solid white;border-radius:50%;background:${color};box-shadow:0 1px 5px #333"></div>`,
  iconSize: [18, 18], iconAnchor: [9, 9],
});
const pickupIcon = pointIcon('#16a34a');
const destinationIcon = pointIcon('#dc2626');
const pendingIcon = pointIcon('#f59e0b');

function coordinates(lat: unknown, lng: unknown): [number, number] | undefined {
  return typeof lat === 'number' && typeof lng === 'number' &&
    Number.isFinite(lat) && Number.isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180
    ? [lat, lng] : undefined;
}

function FitInitialPositions({ points }: { points: [number, number][] }) {
  const map = useMap();
  const fitted = React.useRef(false);
  useEffect(() => {
    const observer = new ResizeObserver(() => map.invalidateSize());
    observer.observe(map.getContainer());
    map.invalidateSize();
    return () => observer.disconnect();
  }, [map]);
  useEffect(() => {
    if (!fitted.current && points.length) {
      map.fitBounds(L.latLngBounds(points), { padding: [40, 40], maxZoom: 15 });
      fitted.current = true;
    }
  }, [map, points]);
  return null;
}

export const LiveMap: React.FC = () => {
  const [activeDrivers, setActiveDrivers] = useState<ActiveDriver[]>([]);
  const [activeRides, setActiveRides] = useState<ActiveRide[]>([]);
  const [now, setNow] = useState(() => Date.now());
  const [isDarkMode, setIsDarkMode] = useState(false);
  const [tileError, setTileError] = useState(false);
  const [useFallback, setUseFallback] = useState(false);
  const [dataError, setDataError] = useState(false);
  const [tileRevision, setTileRevision] = useState(0);
  const [showDrivers, setShowDrivers] = useState(true);
  const [showActiveRides, setShowActiveRides] = useState(true);
  const [showPendingRides, setShowPendingRides] = useState(true);
  
  // Center on Rennes by default
  const defaultCenter: [number, number] = [48.117266, -1.6777926];
  const cartoKey = import.meta.env.VITE_CARTO_BASEMAP_API_KEY as string | undefined;

  useEffect(() => {
    const timer = window.setInterval(() => setNow(Date.now()), 15000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    // Listen to driver locations
    const names = new Map<string, string>();
    let revision = 0;
    let mounted = true;
    const q = query(collection(db, 'driver_locations'));
    const unsubscribe = onSnapshot(q, async (snapshot) => {
      const currentRevision = ++revision;
      const newDrivers = await Promise.all(snapshot.docs.map(async (docSnap): Promise<ActiveDriver | null> => {
        const data = docSnap.data();
        const point = coordinates(data.latitude, data.longitude);
        if (point) {
          // Fetch driver name asynchronously (optional but good for UX)
          const driverId = data.driverId || docSnap.id;
          let driverName = names.get(driverId) || 'Chauffeur';
          try {
            const driverDoc = names.has(driverId) ? null : await getDoc(doc(db, 'driver_public', driverId));
            if (driverDoc?.exists()) {
              const dData = driverDoc.data();
              driverName = `${dData.firstName || ''} ${dData.lastName || ''}`.trim() || 'Chauffeur';
              names.set(driverId, driverName);
            }
          } catch {
            // ignore
          }

          return {
            id: driverId,
            lat: point[0],
            lng: point[1],
            isOnline: true,
            name: driverName,
            vehicleType: data.vehicleType || '',
            lastSeen: data.updatedAt?.toMillis?.() ?? 0,
          };
        }
        return null;
      }));
      if (mounted && currentRevision === revision) setActiveDrivers(newDrivers.filter((driver): driver is ActiveDriver => driver !== null));
    }, () => setDataError(true));

    return () => { mounted = false; unsubscribe(); };
  }, []);

  useEffect(() => {
    const rides = query(collection(db, 'rides'), where('status', 'in', ['pending', 'accepted', 'arrived', 'in_progress']));
    return onSnapshot(rides, (snapshot) => {
      setActiveRides(snapshot.docs.map((item) => {
        const data = item.data();
        return {
          id: item.id,
          status: data.status,
          pickup: coordinates(data.pickup?.lat ?? data.pickupLat, data.pickup?.lng ?? data.pickupLng),
          destination: coordinates(data.destination?.lat ?? data.destinationLat, data.destination?.lng ?? data.destinationLng),
          driver: coordinates(data.driverLat, data.driverLng),
          pickupAddress: formatAddress(data.pickup?.address ?? data.pickupAddress, ''),
          destinationAddress: formatAddress(
            data.destination?.address ?? data.dropoff?.address ?? data.destinationAddress,
            '',
          ),
        };
      }));
    }, () => setDataError(true));
  }, []);

  const visibleDrivers = activeDrivers.filter((driver) => now - driver.lastSeen <= 90000);
  const pendingRides = activeRides.filter((r) => r.status === 'pending');
  const ongoingRides = activeRides.filter((r) => r.status !== 'pending');
  const mapPoints: [number, number][] = [
    ...(showDrivers ? visibleDrivers.map((driver): [number, number] => [driver.lat, driver.lng]) : []),
    ...activeRides.flatMap((ride) => [ride.pickup, ride.destination, ride.driver].filter((point): point is [number, number] => !!point)),
  ];

  return (
    <div style={{ display: 'flex', flexDirection: 'column', minWidth: 0 }}>
      <div style={{ marginBottom: '16px', display: 'flex', justifyContent: 'space-between', alignItems: 'center', flexWrap: 'wrap', gap: '12px' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: '12px', flexWrap: 'wrap' }}>
          <h3 style={{ fontSize: '1.25rem', fontWeight: '500', margin: 0 }}>Carte en direct</h3>
          <button
            className="btn btn-outline"
            style={{ padding: '6px 12px', display: 'flex', alignItems: 'center', gap: '8px' }}
            onClick={() => { setIsDarkMode(!isDarkMode); setTileError(false); setUseFallback(false); }}
          >
            {isDarkMode ? <Sun size={18} /> : <Moon size={18} />}
            {isDarkMode ? 'Mode clair' : 'Mode sombre'}
          </button>
          <button className={`tab-btn ${showDrivers ? 'active' : ''}`} onClick={() => setShowDrivers((v) => !v)}>
            Chauffeurs ({visibleDrivers.length})
          </button>
          <button className={`tab-btn ${showActiveRides ? 'active' : ''}`} onClick={() => setShowActiveRides((v) => !v)}>
            En cours ({ongoingRides.length})
          </button>
          <button className={`tab-btn ${showPendingRides ? 'active' : ''}`} onClick={() => setShowPendingRides((v) => !v)}>
            En attente ({pendingRides.length})
          </button>
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: '8px', background: 'rgba(30, 41, 59, 0.7)', padding: '8px 16px', borderRadius: '8px' }}>
          <Car size={20} color="var(--primary-color)" />
          <Link to="/rides" style={{ color: 'var(--text-primary)', textDecoration: 'none', fontSize: '0.88rem' }}>
            Gérer les courses →
          </Link>
        </div>
      </div>

      {dataError && <p role="alert">Les positions en direct sont indisponibles pour le moment.</p>}
      {tileError && <p role="status">Fond de carte indisponible. {useFallback && cartoKey ? 'Essai avec OpenStreetMap.' : 'Vérifiez votre connexion.'}
        {' '}<button className="btn btn-outline" onClick={() => { setTileError(false); setUseFallback(false); setTileRevision(value => value + 1); }}>Réessayer</button>
      </p>}
      <div className="glass-panel" style={{ height: 'clamp(440px, 70vh, 900px)', overflow: 'hidden', position: 'relative', borderRadius: '16px', zIndex: 0 }}>
        {/* We use key={isDarkMode} to force map re-render and avoid tile caching issues when switching modes */}
        <MapContainer key={isDarkMode ? 'dark' : 'light'} center={defaultCenter} zoom={13} style={{ height: '100%', width: '100%' }}>
          <FitInitialPositions points={mapPoints} />
          <TileLayer
            key={`${useFallback ? 'osm' : 'primary'}-${tileRevision}`}
            eventHandlers={{ tileerror: () => { setTileError(true); if (cartoKey) setUseFallback(true); } }}
            url={cartoKey && !useFallback
              ? `https://basemaps.cartocdn.com/rastertiles/${isDarkMode ? 'dark_all' : 'light_all'}/{z}/{x}/{y}.png?key=${encodeURIComponent(cartoKey)}`
              : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'}
            attribution={`&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors ${cartoKey && !useFallback ? '&copy; <a href="https://carto.com/attributions">CARTO</a>' : ''}`}
          />
          {showDrivers && visibleDrivers.map(driver => (
            <Marker key={driver.id} position={[driver.lat, driver.lng]} icon={driverIcon}>
              <Popup>
                <div style={{ color: '#000' }}>
                  <strong>{driver.name}</strong><br/>
                  {driver.vehicleType && <span>Véhicule: {driver.vehicleType}<br/></span>}
                  Statut: En ligne
                </div>
              </Popup>
            </Marker>
          ))}
          {showActiveRides && ongoingRides.map((ride) => (
            <React.Fragment key={ride.id}>
              {ride.pickup && ride.destination && (
                <Polyline
                  positions={[ride.pickup, ride.destination]}
                  pathOptions={{ color: '#f59e0b', weight: 3, dashArray: '6 6', opacity: 0.8 }}
                />
              )}
              {ride.pickup && <Marker position={ride.pickup} icon={pickupIcon}><Popup>Départ : {ride.pickupAddress || 'Adresse indisponible'}<br />{getRideStatusLabel(ride.status)}</Popup></Marker>}
              {ride.destination && <Marker position={ride.destination} icon={destinationIcon}><Popup>Destination : {ride.destinationAddress || 'Adresse indisponible'}<br />{getRideStatusLabel(ride.status)}</Popup></Marker>}
              {ride.driver && <Marker position={ride.driver} icon={driverIcon}><Popup>Dernière position de la course {ride.id.slice(0, 8)}<br />{getRideStatusLabel(ride.status)}</Popup></Marker>}
            </React.Fragment>
          ))}
          {showPendingRides && pendingRides.map((ride) => (
            <React.Fragment key={`pending-${ride.id}`}>
              {ride.pickup && <Marker position={ride.pickup} icon={pendingIcon}><Popup><strong>En attente</strong><br />Départ : {ride.pickupAddress || 'Adresse indisponible'}<br />Vers : {ride.destinationAddress || '—'}</Popup></Marker>}
            </React.Fragment>
          ))}
        </MapContainer>
      </div>
    </div>
  );
};
