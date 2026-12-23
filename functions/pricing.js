/**
 * Tarification autoritative côté serveur.
 *
 * Référence pour le calcul des prix : le montant envoyé à Stripe et stocké dans
 * Firestore provient d'ici, pas du client. Les barèmes par défaut reproduisent
 * PricingService (client) pour que l'estimation affichée et le prix final ne
 * divergent pas en régie normale ; les surcharges passent par config/pricing.
 */

'use strict';

const VEHICLES = {
  eco: {
    id: 'eco', name: 'Éco',
    baseFare: 2.0, perKm: 1.5, perMin: 0.25, minimum: 7.0,
  },
  confort: {
    id: 'confort', name: 'Confort',
    baseFare: 3.5, perKm: 1.9, perMin: 0.35, minimum: 10.0,
  },
  premium: {
    id: 'premium', name: 'Premium',
    baseFare: 6.0, perKm: 2.8, perMin: 0.5, minimum: 15.0,
  },
  van: {
    id: 'van', name: 'Van',
    baseFare: 5.0, perKm: 2.2, perMin: 0.4, minimum: 12.0,
  },
  group: {
    id: 'group', name: 'Groupe',
    baseFare: 6.0, perKm: 2.0, perMin: 0.4, minimum: 15.0,
  },
};

const VEHICLE_IDS = Object.keys(VEHICLES);

function toPositiveNumber(value) {
  const n = typeof value === 'string' ? Number(value.replace(',', '.')) : value;
  return typeof n === 'number' && Number.isFinite(n) && n >= 0 ? n : null;
}

/**
 * Reproduit PricingService.applyConfigMap : config/pricing écrase les barèmes
 * par nom de véhicule, avec les valeurs globales de secours pour 'Éco'.
 */
function resolveVehicles(config) {
  const cfg = config || {};
  const globalMin = toPositiveNumber(cfg.clientBaseFare);
  const globalPerKm = toPositiveNumber(cfg.perKmRate);
  // Defaults applicatifs (PricingService._nightSurge = 1.20, week-end 1.00).
  const night = toPositiveNumber(cfg.nightSurge);
  const weekend = toPositiveNumber(cfg.weekendSurge);
  const nightSurge = night != null && night >= 1 ? night : 1.2;
  const weekendSurge = weekend != null && weekend >= 1 ? weekend : 1;
  const categories = cfg.categories && typeof cfg.categories === 'object' ? cfg.categories : {};

  return Object.values(VEHICLES).map((def) => {
    const cat = categories[def.name] || {};
    return {
      ...def,
      baseFare: toPositiveNumber(cat.baseFare) ?? def.baseFare,
      perKm: toPositiveNumber(cat.perKmRate)
        ?? (def.id === 'eco' && globalPerKm != null ? globalPerKm : def.perKm),
      perMin: toPositiveNumber(cat.perMinRate) ?? def.perMin,
      minimum: def.id === 'eco' && globalMin != null ? globalMin : def.minimum,
      nightSurge: night != null && night >= 1 ? night : 1.2,
      weekendSurge: weekend != null && weekend >= 1 ? weekend : 1,
    };
  });
}

/** Heures 22-6 et week-end ; le plus élevé des deux s'applique. */
function surgeMultiplier(date, vehicles) {
  if (!vehicles || vehicles.length === 0) return 1;
  const hour = date.getHours();
  const isNight = hour >= 22 || hour < 6;
  const isWeekend = date.getDay() === 0 || date.getDay() === 6;
  let multiplier = 1;
  if (isNight) multiplier = Math.max(multiplier, vehicles[0].nightSurge);
  if (isWeekend) multiplier = Math.max(multiplier, vehicles[0].weekendSurge);
  return multiplier;
}

/** 6 places pour un Van, 4 pour un Éco (même logique que le client). */
function fleetForPassengers(passengers) {
  const fleet = [];
  let remaining = Math.max(1, Math.floor(passengers));
  while (remaining > 0) {
    if (remaining > 4) {
      fleet.push('van');
      remaining -= 6;
    } else {
      fleet.push('eco');
      remaining -= 4;
    }
  }
  return fleet;
}

function toCents(euros) {
  return Math.round(euros * 100);
}

/**
 * Répartit un total en centimes selon des poids, en garantissant que la somme
 * exacte des parts égale le total (le reste va à la dernière part).
 */
function allocate(totalCents, weights) {
  const rawSum = weights.reduce((sum, w) => sum + w, 0);
  if (rawSum <= 0) {
    const even = weights.map(() => Math.floor(totalCents / weights.length));
    let rest = totalCents - even.reduce((sum, n) => sum + n, 0);
    for (let i = 0; i < even.length && rest > 0; i += 1) { even[i] += 1; rest -= 1; }
    return even;
  }
  let allocated = 0;
  return weights.map((w, i) => {
    const value = i === weights.length - 1
      ? totalCents - allocated
      : Math.round((totalCents * w) / rawSum);
    allocated += value;
    return value;
  });
}

/** Remise en centimes (fixe + pourcentage, comme le client), plafonnée au base. */
function promoDiscountCents(promo, baseCents) {
  if (!promo || baseCents <= 0) return 0;
  const percent = Math.min(100, Math.max(0, Number(promo.discountPercent) || 0));
  const fixedCents = Math.round(Math.max(0, Number(promo.discountFixed) || 0) * 100);
  const cents = Math.round(baseCents * percent / 100) + fixedCents;
  return Math.min(cents, baseCents);
}

/**
 * @param {object} args
 * @param {Array<object>} args.vehicles véhicules résolus (resolveVehicles)
 * @param {string} args.vehicleId véhicule demandé ('group' = flotte)
 * @param {number} args.distanceKm distance routière (km)
 * @param {number} args.durationMinutes durée (minutes)
 * @param {number} args.passengers passagers (flotte)
 * @param {object|null} args.promo {discountPercent, discountFixed} ou null
 * @param {Date} [args.now] date de référence (tests)
 */
function calculateQuote({
  vehicles,
  vehicleId,
  distanceKm,
  durationMinutes,
  passengers,
  promo,
  now = new Date(),
}) {
  if (!vehicles || vehicles.length === 0) throw new Error('no_vehicles_config');
  if (!Number.isFinite(distanceKm) || distanceKm < 0) throw new Error('invalid_distance');
  if (!Number.isFinite(durationMinutes) || durationMinutes < 0) throw new Error('invalid_duration');

  const surge = surgeMultiplier(now, vehicles);

  // Valeurs stockées et comparées par les règles Firestore : mêmes nombres
  // chez le devis et dans la document de course.
  const distanceKmRounded = Math.round(distanceKm * 100) / 100;
  const durationRounded = Math.round(durationMinutes * 10) / 10;

  if (vehicleId === 'group') {
    const groupDef = vehicles.find((v) => v.id === 'group') || VEHICLES.group;
    const fleetIds = fleetForPassengers(passengers);
    const fleetVehicles = fleetIds.map((id) => vehicles.find((v) => v.id === id) || VEHICLES[id]);

    const groupBase = groupDef.baseFare
      + distanceKmRounded * groupDef.perKm
      + durationRounded * groupDef.perMin;
    const totalCents = toCents(Math.max(groupBase * surge, groupDef.minimum) * fleetVehicles.length);

    // Poids = prix de chaque véhicule avec son propre barème (pointe incluse).
    const weights = fleetVehicles.map((v) => toCents(Math.max(
      v.baseFare + distanceKmRounded * v.perKm + durationRounded * v.perMin,
      v.minimum,
    )));
    const baseParts = allocate(totalCents, weights);
    const discountCents = promoDiscountCents(promo, totalCents);
    const discountParts = allocate(discountCents, weights);
    const priceParts = baseParts.map((b, i) => b - discountParts[i]);

    return {
      vehicleId: 'group',
      vehicleName: groupDef.name,
      distanceKm: distanceKmRounded,
      durationMins: durationRounded,
      surge,
      basePriceCents: totalCents,
      promoDiscountCents: discountCents,
      priceCents: totalCents - discountCents,
      vehicles: fleetVehicles.map((v, i) => ({
        vehicleId: v.id,
        name: v.name,
        basePriceCents: baseParts[i],
        promoDiscountCents: discountParts[i],
        priceCents: priceParts[i],
      })),
    };
  }

  const vehicle = vehicles.find((v) => v.id === vehicleId);
  if (!vehicle) throw new Error('unknown_vehicle');

  const base = vehicle.baseFare
    + distanceKmRounded * vehicle.perKm
    + durationRounded * vehicle.perMin;
  const baseCents = toCents(Math.max(base * surge, vehicle.minimum));
  const discountCents = promoDiscountCents(promo, baseCents);
  const priceCents = baseCents - discountCents;

  return {
    vehicleId: vehicle.id,
    vehicleName: vehicle.name,
    distanceKm: distanceKmRounded,
    durationMins: durationRounded,
    surge,
    basePriceCents: baseCents,
    promoDiscountCents: discountCents,
    priceCents,
    vehicles: [{
      vehicleId: vehicle.id,
      name: vehicle.name,
      basePriceCents: baseCents,
      promoDiscountCents: discountCents,
      priceCents,
    }],
  };
}

module.exports = {
  VEHICLES,
  VEHICLE_IDS,
  resolveVehicles,
  surgeMultiplier,
  fleetForPassengers,
  allocate,
  calculateQuote,
  promoDiscountCents,
  toCents,
};
