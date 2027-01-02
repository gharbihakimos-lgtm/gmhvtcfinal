/**
 * Tarification autoritative côté serveur.
 *
 * Référence pour le calcul des prix : le montant envoyé à Stripe et stocké dans
 * Firestore provient d'ici, pas du client. Les barèmes par défaut reproduisent
 * PricingService (client) pour que l'estimation affichée et le prix final ne
 * divergent pas en régie normale ; les surcharges passent par config/pricing.
 *
 * Intègre les planchers légaux ARPE France :
 *  - 9,00 € net minimum par course chauffeur (après commission)
 *  - 1,00 € net minimum par kilomètre
 */

'use strict';

const ARPE_DEFAULTS = {
  minNetPerRide: 9.0,
  minNetPerKm: 1.0,
  defaultCommissionRate: 0.15, // 15 %
};

const VEHICLES = {
  eco: {
    id: 'eco', name: 'Éco',
    baseFare: 2.0, perKm: 1.5, perMin: 0.25, minimum: 10.6,
  },
  elec: {
    id: 'elec', name: 'Élec',
    baseFare: 2.5, perKm: 1.65, perMin: 0.3, minimum: 11.0,
  },
  confort: {
    id: 'confort', name: 'Confort',
    baseFare: 3.5, perKm: 1.9, perMin: 0.35, minimum: 12.0,
  },
  premium: {
    id: 'premium', name: 'Premium',
    baseFare: 6.0, perKm: 2.8, perMin: 0.5, minimum: 16.0,
  },
  van: {
    id: 'van', name: 'Van',
    baseFare: 5.0, perKm: 2.2, perMin: 0.4, minimum: 14.0,
  },
  group: {
    id: 'group', name: 'Groupe',
    baseFare: 6.0, perKm: 2.0, perMin: 0.4, minimum: 16.0,
  },
};

const VEHICLE_IDS = Object.keys(VEHICLES);

function toPositiveNumber(value) {
  const n = typeof value === 'string' ? Number(value.replace(',', '.')) : value;
  return typeof n === 'number' && Number.isFinite(n) && n >= 0 ? n : null;
}

/**
 * Plancher brut (avant code promo) garantissant les minima nets ARPE au chauffeur
 * après prélèvement de la commission plateforme.
 */
function arpeMinGrossEuros(distanceKm, _durationMinutes, commissionRate = ARPE_DEFAULTS.defaultCommissionRate) {
  const rate = (typeof commissionRate === 'number' && Number.isFinite(commissionRate) && commissionRate >= 0 && commissionRate < 0.95)
    ? commissionRate
    : ARPE_DEFAULTS.defaultCommissionRate;
  const minNet = Math.max(
    ARPE_DEFAULTS.minNetPerRide,
    Math.max(0, distanceKm) * ARPE_DEFAULTS.minNetPerKm,
  );
  // Arrondi au centime supérieur pour ne jamais descendre sous 9,00 € net.
  return Math.ceil((minNet / (1 - rate)) * 100) / 100;
}

/**
 * Reproduit PricingService.applyConfigMap : config/pricing écrase les barèmes
 * par nom de véhicule, avec les valeurs globales de secours pour 'Éco'.
 */
function resolveVehicles(config) {
  const cfg = config || {};
  const globalMin = toPositiveNumber(cfg.clientBaseFare);
  const globalPerKm = toPositiveNumber(cfg.perKmRate);
  const rawCommission = toPositiveNumber(cfg.commission);
  const commissionRate = rawCommission != null && rawCommission <= 90
    ? rawCommission / 100
    : ARPE_DEFAULTS.defaultCommissionRate;
  // Defaults applicatifs (PricingService._nightSurge = 1.20, week-end 1.00).
  const night = toPositiveNumber(cfg.nightSurge);
  const weekend = toPositiveNumber(cfg.weekendSurge);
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
      commissionRate,
      nightSurge: night != null && night >= 1 ? night : 1.2,
      weekendSurge: weekend != null && weekend >= 1 ? weekend : 1,
    };
  });
}

/** Heures 22-6 et week-end en Europe/Paris ; le plus élevé des deux s'applique. */
function surgeMultiplier(date, vehicles) {
  if (!vehicles || vehicles.length === 0) return 1;
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Paris',
    weekday: 'short',
    hour: '2-digit',
    hour12: false,
  }).formatToParts(date);
  const hourPart = parts.find((p) => p.type === 'hour')?.value ?? '0';
  const hour = Number(hourPart) % 24;
  const weekday = parts.find((p) => p.type === 'weekday')?.value ?? '';
  const isNight = hour >= 22 || hour < 6;
  const isWeekend = weekday === 'Sat' || weekday === 'Sun';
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

/** Remise en centimes (fixe + pourcentage, plafonnée à maxDiscount et au base). */
function promoDiscountCents(promo, baseCents) {
  if (!promo || baseCents <= 0) return 0;
  const percent = Math.min(100, Math.max(0, Number(promo.discountPercent) || 0));
  const fixedCents = Math.round(Math.max(0, Number(promo.discountFixed) || 0) * 100);
  let cents = Math.round(baseCents * percent / 100) + fixedCents;
  const maxDiscount = Number(promo.maxDiscount);
  if (Number.isFinite(maxDiscount) && maxDiscount > 0) {
    cents = Math.min(cents, Math.round(maxDiscount * 100));
  }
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
 * @param {number} [args.surgeOverride] conserve la majoration d'origine si fournie
 * @param {Date} [args.now] date de référence (tests)
 */
function calculateQuote({
  vehicles,
  vehicleId,
  distanceKm,
  durationMinutes,
  passengers,
  promo,
  surgeOverride,
  now = new Date(),
}) {
  if (!vehicles || vehicles.length === 0) throw new Error('no_vehicles_config');
  if (!Number.isFinite(distanceKm) || distanceKm < 0) throw new Error('invalid_distance');
  if (!Number.isFinite(durationMinutes) || durationMinutes < 0) throw new Error('invalid_duration');

  const surge = (typeof surgeOverride === 'number' && Number.isFinite(surgeOverride) && surgeOverride >= 1)
    ? surgeOverride
    : surgeMultiplier(now, vehicles);
  const commissionRate = typeof vehicles[0]?.commissionRate === 'number'
    ? vehicles[0].commissionRate
    : ARPE_DEFAULTS.defaultCommissionRate;

  // Valeurs stockées et comparées par les règles Firestore : mêmes nombres
  // chez le devis et dans le document de course.
  const distanceKmRounded = Math.round(distanceKm * 100) / 100;
  const durationRounded = Math.round(durationMinutes * 10) / 10;
  const arpeFloor = arpeMinGrossEuros(distanceKmRounded, durationRounded, commissionRate);

  if (vehicleId === 'group') {
    const groupDef = vehicles.find((v) => v.id === 'group') || VEHICLES.group;
    const fleetIds = fleetForPassengers(passengers);
    const fleetVehicles = fleetIds.map((id) => vehicles.find((v) => v.id === id) || VEHICLES[id]);

    const groupBase = groupDef.baseFare
      + distanceKmRounded * groupDef.perKm
      + durationRounded * groupDef.perMin;
    const singleGross = Math.max(groupBase * surge, groupDef.minimum, arpeFloor);
    const totalCents = toCents(singleGross * fleetVehicles.length);

    // Poids = prix de chaque véhicule avec son propre barème (pointe incluse).
    const weights = fleetVehicles.map((v) => toCents(Math.max(
      v.baseFare + distanceKmRounded * v.perKm + durationRounded * v.perMin,
      v.minimum,
      arpeFloor,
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
  const baseCents = toCents(Math.max(base * surge, vehicle.minimum, arpeFloor));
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
  ARPE_DEFAULTS,
  VEHICLES,
  VEHICLE_IDS,
  arpeMinGrossEuros,
  resolveVehicles,
  surgeMultiplier,
  fleetForPassengers,
  allocate,
  calculateQuote,
  promoDiscountCents,
  toCents,
};
