/**
 * Devis de course calculés côté serveur.
 *
 * Le client fournit des coordonnées et un véhicule ; le serveur calcule
 * l'itinéraire (OSRM), le prix (pricing.js) et la promo valide, puis écrit un
 * document `rideQuotes` qui fera référence à la création de la course et au
 * montant Stripe. Le client ne peut pas inventer un montant.
 */

'use strict';

const { Timestamp } = require('firebase-admin/firestore');
const { calculateQuote, resolveVehicles } = require('./pricing');
const { getClientLoyaltyDiscountPromo } = require('./loyaltyPoints');

const OSRM_BASE_URL = process.env.OSRM_BASE_URL || 'https://router.project-osrm.org';
const QUOTE_TTL_MS = 20 * 60 * 1000;
const ROUTE_TIMEOUT_MS = 8000;
const MAX_ADDRESS_LENGTH = 240;

const FRANCE = { latMin: 41.3, latMax: 51.2, lngMin: -5.6, lngMax: 9.6 };

function fail(code, message) {
  const error = new Error(message);
  error.code = code;
  return error;
}

function isFiniteNumber(value) {
  return typeof value === 'number' && Number.isFinite(value);
}

function assertPoint(point, name) {
  if (!point || !isFiniteNumber(point.lat) || !isFiniteNumber(point.lng)) {
    throw fail('invalid-argument', `Coordonnées invalides pour ${name}.`);
  }
  if (point.lat < -90 || point.lat > 90 || point.lng < -180 || point.lng > 180) {
    throw fail('invalid-argument', `Coordonnées hors limites pour ${name}.`);
  }
  if (point.lat < FRANCE.latMin || point.lat > FRANCE.latMax
      || point.lng < FRANCE.lngMin || point.lng > FRANCE.lngMax) {
    throw fail('invalid-argument', `Point ${name} hors zone desservie.`);
  }
}

function haversineKm(a, b) {
  const R = 6371;
  const toRad = (deg) => (deg * Math.PI) / 180;
  const dLat = toRad(b.lat - a.lat);
  const dLng = toRad(b.lng - a.lng);
  const lat1 = toRad(a.lat);
  const lat2 = toRad(b.lat);
  const h = Math.sin(dLat / 2) ** 2
    + Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(h));
}

/**
 * Itinéraire OSRM. Renvoie { distanceKm, durationMinutes }.
 * Lève une erreur avec code 'route_unavailable' si le service ne répond pas.
 */
async function routePoint(start, end) {
  const coords = `${start.lng},${start.lat};${end.lng},${end.lat}`;
  const url = `${OSRM_BASE_URL}/route/v1/driving/${coords}?overview=false`;
  try {
    const response = await fetch(url, { signal: AbortSignal.timeout(ROUTE_TIMEOUT_MS) });
    if (!response.ok) throw new Error(`OSRM ${response.status}`);
    const data = await response.json();
    const route = data && data.routes && data.routes[0];
    if (!route || !Number.isFinite(route.distance) || !Number.isFinite(route.duration)) {
      throw new Error('OSRM no route');
    }
    return {
      distanceKm: route.distance / 1000,
      durationMinutes: route.duration / 60,
    };
  } catch (error) {
    throw fail('route_unavailable', 'Service de calcul d’itinéraire indisponible.');
  }
}

// Route geometry for browsers that cannot reach the routing service directly.
async function routeGeometry(points) {
  if (!Array.isArray(points) || points.length < 2 || points.length > 10) {
    throw fail('invalid-argument', 'Nombre de points invalide.');
  }
  points.forEach((point) => assertPoint(point, 'itinéraire'));
  const coords = points.map((point) => `${point.lng},${point.lat}`).join(';');
  try {
    const response = await fetch(`${OSRM_BASE_URL}/route/v1/driving/${coords}?overview=full&geometries=geojson`, {
      signal: AbortSignal.timeout(ROUTE_TIMEOUT_MS),
    });
    if (!response.ok) throw new Error('Routing unavailable');
    const route = (await response.json()).routes?.[0];
    if (!route?.geometry?.coordinates?.length || !Number.isFinite(route.distance) || !Number.isFinite(route.duration)) {
      throw new Error('Route unavailable');
    }
    return {
      points: route.geometry.coordinates.map(([lng, lat]) => ({ lat, lng })),
      distanceKm: route.distance / 1000,
      durationMinutes: route.duration / 60,
    };
  } catch (_) {
    throw fail('route_unavailable', 'Service de calcul d’itinéraire indisponible.');
  }
}

async function getPricingConfig(db) {
  const snap = await db.collection('config').doc('pricing').get();
  return snap.exists ? snap.data() || {} : {};
}

async function findPromo(db, code, uid) {
  if (!code || !String(code).trim()) return null;
  const snap = await db.collection('promo_codes')
    .where('code', '==', String(code).trim().toUpperCase())
    .limit(1)
    .get();
  if (snap.empty) return null;
  const promo = snap.docs[0];
  const data = promo.data() || {};
  const expiresAt = data.expiresAt?.toDate ? data.expiresAt.toDate() : null;
  const maxUses = Number(data.maxUses ?? -1);
  const usedCount = Number(data.usedCount ?? 0);
  const usedBy = Array.isArray(data.usedBy) ? data.usedBy : [];

  if (data.active !== true) return null;
  if (expiresAt && expiresAt < new Date()) return null;
  if (maxUses > 0 && usedCount >= maxUses) return null;
  if (usedBy.includes(uid)) return null;

  return {
    id: promo.id,
    code: data.code,
    discountPercent: Number(data.discountPercent ?? 0),
    discountFixed: Number(data.discountFixed ?? 0),
  };
}

const LAUNCH_OFFER_MAX_RIDES = 3;
const LAUNCH_OFFER_PROMO = {
  id: 'launch_50_3rides',
  code: 'BIENVENUE50',
  discountPercent: 50,
  discountFixed: 0,
  maxDiscount: 10, // Plafond 10 € par course, financé 100 % par GMH
};

async function findUserLoyaltyPromo(db, uid, now = new Date()) {
  if (!uid) return null;
  try {
    const snap = await db.collection('users').doc(uid).get();
    if (!snap.exists) return null;
    return getClientLoyaltyDiscountPromo(snap.data() || {}, now);
  } catch (_) {
    return null;
  }
}

async function findLaunchOfferPromo(db, uid, config) {
  if (!uid || config?.launchOfferEnabled === false) return null;
  try {
    const snap = await db.collection('rides')
      .where('userId', '==', uid)
      .limit(20)
      .get();
    if (!snap || !Array.isArray(snap.docs)) return null;
    const countedRides = snap.docs.filter((doc) => {
      const status = doc.data()?.status;
      return status && status !== 'cancelled' && status !== 'expired' && status !== 'rejected';
    }).length;
    if (countedRides >= LAUNCH_OFFER_MAX_RIDES) return null;
    const percent = Number(config?.launchOfferPercent ?? LAUNCH_OFFER_PROMO.discountPercent);
    const maxDiscount = Number(config?.launchOfferMaxDiscount ?? LAUNCH_OFFER_PROMO.maxDiscount);
    return {
      ...LAUNCH_OFFER_PROMO,
      discountPercent: Number.isFinite(percent) && percent > 0 ? percent : LAUNCH_OFFER_PROMO.discountPercent,
      maxDiscount: Number.isFinite(maxDiscount) && maxDiscount > 0 ? maxDiscount : LAUNCH_OFFER_PROMO.maxDiscount,
    };
  } catch (_) {
    return null;
  }
}

/**
 * Calcule un devis et l'écrit dans rideQuotes.
 * @param {object} args
 * @param {object} args.db Firestore admin
 * @param {string} args.uid uid client
 * @param {object} args.input pickup/destination/vehicleId/passengers/promoCode/scheduledAt
 * @param {Date} [args.now] pour les tests
 */
async function createRideQuote({ db, uid, input = {}, now = new Date() }) {
  const pickup = input.pickup;
  const destination = input.destination;
  assertPoint(pickup, 'Le départ');
  assertPoint(destination, 'L’arrivée');

  if (haversineKm(pickup, destination) < 0.3) {
    throw fail('invalid_argument', 'Le départ et l’arrivée sont trop proches.');
  }

  const vehicleId = String(input.vehicleId || '');
  if (vehicleId !== 'group' && !['eco', 'elec', 'confort', 'premium', 'van'].includes(vehicleId)) {
    throw fail('invalid_argument', 'Véhicule inconnu.');
  }

  const passengers = Math.floor(Number(input.passengers ?? 1));
  if (!Number.isFinite(passengers) || passengers < 1 || passengers > 16) {
    throw fail('invalid_argument', 'Nombre de passagers invalide.');
  }
  if (vehicleId !== 'group' && passengers > 6) {
    throw fail('invalid_argument', 'Ce véhicule ne peut pas accueillir ce nombre de passagers.');
  }

  const scheduledAt = input.scheduledAt ? new Date(input.scheduledAt) : null;
  if (scheduledAt && !Number.isFinite(scheduledAt.getTime())) {
    throw fail('invalid_argument', 'Date de départ invalide.');
  }
  if (scheduledAt && scheduledAt.getTime() < now.getTime() + 60_000) {
    throw fail('invalid_argument', 'La date de départ doit être dans le futur.');
  }

  const pickupAddress = String(input.pickupAddress ?? pickup.address ?? '').slice(0, MAX_ADDRESS_LENGTH);
  const destinationAddress = String(input.destinationAddress ?? destination.address ?? '')
    .slice(0, MAX_ADDRESS_LENGTH);

  const route = await routePoint(pickup, destination);
  const config = await getPricingConfig(db);
  const vehicles = resolveVehicles(config);
  const manualPromo = await findPromo(db, input.promoCode, uid);
  const launchPromo = manualPromo ? null : await findLaunchOfferPromo(db, uid, config);
  const loyaltyPromo = (manualPromo || launchPromo) ? null : await findUserLoyaltyPromo(db, uid, now);
  const promo = manualPromo || launchPromo || loyaltyPromo;

  const quote = calculateQuote({
    vehicles,
    vehicleId,
    distanceKm: route.distanceKm,
    durationMinutes: route.durationMinutes,
    passengers,
    promo,
    now,
  });

  const data = {
    userId: uid,
    pickupLat: pickup.lat,
    pickupLng: pickup.lng,
    pickupAddress,
    destinationLat: destination.lat,
    destinationLng: destination.lng,
    destinationAddress,
    vehicleId: quote.vehicleId,
    vehicleName: quote.vehicleName,
    passengers,
    distanceKm: quote.distanceKm,
    durationMins: quote.durationMins,
    surge: quote.surge,
    basePriceCents: quote.basePriceCents,
    promoDiscountCents: quote.promoDiscountCents,
    priceCents: quote.priceCents,
    basePrice: quote.basePriceCents / 100,
    promoDiscount: quote.promoDiscountCents / 100,
    price: quote.priceCents / 100,
    currency: 'eur',
    promoId: promo?.id || null,
    promoCode: promo?.code || null,
    scheduledAt: scheduledAt ? Timestamp.fromDate(scheduledAt) : null,
    expiresAt: Timestamp.fromMillis(now.getTime() + QUOTE_TTL_MS),
    createdAt: Timestamp.fromDate(now),
    vehicles: quote.vehicles.map((v) => ({
      vehicleId: v.vehicleId,
      name: v.name,
      basePriceCents: v.basePriceCents,
      promoDiscountCents: v.promoDiscountCents,
      priceCents: v.priceCents,
      basePrice: v.basePriceCents / 100,
      promoDiscount: v.promoDiscountCents / 100,
      price: v.priceCents / 100,
    })),
  };

  const ref = await db.collection('rideQuotes').add(data);
  return {
    quoteId: ref.id,
    priceCents: quote.priceCents,
    basePriceCents: quote.basePriceCents,
    promoDiscountCents: quote.promoDiscountCents,
    price: quote.priceCents / 100,
    basePrice: quote.basePriceCents / 100,
    promoDiscount: quote.promoDiscountCents / 100,
    distanceKm: quote.distanceKm,
    durationMins: quote.durationMins,
    vehicleId: quote.vehicleId,
    vehicleName: quote.vehicleName,
    vehicles: data.vehicles,
    currency: 'eur',
    expiresAt: data.expiresAt,
  };
}

/** Charge un devis vérifié pour l'utilisateur courant et non expiré. */
async function requireQuote(db, quoteId, uid) {
  if (typeof quoteId !== 'string' || !quoteId) {
    throw fail('invalid_argument', 'Devis manquant.');
  }
  const snap = await db.collection('rideQuotes').doc(quoteId).get();
  if (!snap.exists) throw fail('not_found', 'Devis introuvable.');
  const quote = snap.data();
  if (quote.userId !== uid) throw fail('permission-denied', 'Devis ne correspondant pas à votre compte.');
  if (!quote.expiresAt || quote.expiresAt.toMillis() < Date.now()) {
    throw fail('failed-precondition', 'Devis expiré, merci de recalculer.');
  }
  if (typeof quote.priceCents !== 'number' || quote.priceCents < 50) {
    throw fail('failed-precondition', 'Devis invalide.');
  }
  return { quoteId: snap.id, ...quote };
}

module.exports = {
  OSRM_BASE_URL,
  QUOTE_TTL_MS,
  assertPoint,
  createRideQuote,
  requireQuote,
  routePoint,
  routeGeometry,
  getPricingConfig,
  findPromo,
};
