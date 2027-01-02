'use strict';

/**
 * Système de points, statuts trimestriels (tous les 3 mois, Europe/Paris),
 * commissions chauffeurs dégressives et remises clients.
 *
 * Offre de lancement :
 *  - Chauffeur : 15 jours à 15 % de commission
 *  - Client    : 3 premières courses à -50 % (plafond 10 € / course)
 *
 * Après l'offre de lancement (sur le trimestre en cours) :
 *  - Chauffeur :
 *      Bronze  (0 - 99 pts)   -> 20 %
 *      Argent  (100 - 299 pts)-> 17 %
 *      Or      (300 - 599 pts)-> 15 %
 *      Platine (600+ pts)     -> 12 %
 *  - Client (basé sur le nombre de courses du trimestre) :
 *      Bronze  (< 15 courses)  ->  0 %
 *      Argent  (15+ courses)   -> 10 %
 *      Or      (50+ courses)   -> 15 %
 *      Platine (100+ courses)  -> 25 %
 */

const DRIVER_LAUNCH_OFFER_DAYS = 15;
const DRIVER_LAUNCH_COMMISSION_RATE = 0.15;

const DRIVER_TIERS = [
  { id: 'platine', label: 'Platine', minPoints: 600, commissionRate: 0.12 },
  { id: 'or', label: 'Or', minPoints: 300, commissionRate: 0.15 },
  { id: 'argent', label: 'Argent', minPoints: 100, commissionRate: 0.17 },
  { id: 'bronze', label: 'Bronze', minPoints: 0, commissionRate: 0.20 },
];

const CLIENT_TIERS = [
  { id: 'platine', label: 'Platine', minRides: 100, discountPercent: 25, code: 'FIDELITE25' },
  { id: 'or', label: 'Or', minRides: 50, discountPercent: 15, code: 'FIDELITE15' },
  { id: 'argent', label: 'Argent', minRides: 15, discountPercent: 10, code: 'FIDELITE10' },
  { id: 'bronze', label: 'Bronze', minRides: 0, discountPercent: 0, code: null },
];

/**
 * Retourne la clé de trimestre Europe/Paris : ex. "2027-Q1", "2027-Q2"...
 */
function getQuarterKey(date = new Date()) {
  const parts = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Europe/Paris',
    year: 'numeric',
    month: '2-digit',
  }).formatToParts(date);
  const year = Number(parts.find((p) => p.type === 'year')?.value || date.getUTCFullYear());
  const month = Number(parts.find((p) => p.type === 'month')?.value || (date.getUTCMonth() + 1));
  const quarter = Math.floor((month - 1) / 3) + 1;
  return `${year}-Q${quarter}`;
}

function tierForPoints(points, role = 'client') {
  const pts = Math.max(0, Math.floor(Number(points) || 0));
  if (role === 'driver') {
    const tier = DRIVER_TIERS.find((t) => pts >= t.minPoints) || DRIVER_TIERS[DRIVER_TIERS.length - 1];
    const nextIdx = DRIVER_TIERS.indexOf(tier) - 1;
    const nextTier = nextIdx >= 0 ? DRIVER_TIERS[nextIdx] : null;
    return {
      id: tier.id,
      label: tier.label,
      points: pts,
      commissionRate: tier.commissionRate,
      nextTierLabel: nextTier?.label || null,
      pointsToNextTier: nextTier ? Math.max(0, nextTier.minPoints - pts) : 0,
    };
  }
  return clientTierForRides(pts);
}

function clientTierForRides(ridesCount) {
  const rides = Math.max(0, Math.floor(Number(ridesCount) || 0));
  const tier = CLIENT_TIERS.find((t) => rides >= t.minRides) || CLIENT_TIERS[CLIENT_TIERS.length - 1];
  const nextIdx = CLIENT_TIERS.indexOf(tier) - 1;
  const nextTier = nextIdx >= 0 ? CLIENT_TIERS[nextIdx] : null;
  return {
    id: tier.id,
    label: tier.label,
    ridesCount: rides,
    discountPercent: tier.discountPercent,
    code: tier.code,
    nextTierLabel: nextTier?.label || null,
    ridesToNextTier: nextTier ? Math.max(0, nextTier.minRides - rides) : 0,
  };
}

function toMillis(ts) {
  if (!ts) return null;
  if (typeof ts.toMillis === 'function') return ts.toMillis();
  if (ts instanceof Date) return ts.getTime();
  if (typeof ts === 'number' && Number.isFinite(ts)) return ts;
  const parsed = Date.parse(String(ts));
  return Number.isFinite(parsed) ? parsed : null;
}

/**
 * Calcule la commission effective d'un chauffeur :
 * - Pendant les 15 premiers jours (offre de lancement) : 15 %
 * - Ensuite selon son statut trimestriel : 20 % / 17 % / 15 % / 12 %
 */
function getEffectiveDriverCommissionRate({ driver = {}, now = new Date() } = {}) {
  const startMs = toMillis(driver.approvedAt) ?? toMillis(driver.activatedAt) ?? toMillis(driver.createdAt);
  const nowMs = now instanceof Date ? now.getTime() : Number(now);
  if (startMs !== null && Number.isFinite(nowMs)) {
    const elapsedDays = (nowMs - startMs) / (24 * 60 * 60 * 1000);
    if (elapsedDays >= 0 && elapsedDays < DRIVER_LAUNCH_OFFER_DAYS) {
      return DRIVER_LAUNCH_COMMISSION_RATE;
    }
  }

  const currentQuarter = getQuarterKey(now);
  const loyalty = driver.loyalty || {};
  const pts = loyalty.quarter === currentQuarter ? (Number(loyalty.points) || 0) : 0;
  return tierForPoints(pts, 'driver').commissionRate;
}

/**
 * Retourne la promo de fidélité client active selon le nombre de courses
 * réalisées dans le trimestre courant (15 -> 10 %, 50 -> 15 %, 100 -> 25 %).
 */
function getClientLoyaltyDiscountPromo(userData = {}, now = new Date()) {
  const currentQuarter = getQuarterKey(now);
  const loyalty = userData?.loyalty || {};
  const ridesCount = loyalty.quarter === currentQuarter
    ? Math.max(0, Math.floor(Number(loyalty.ridesCount) || 0))
    : 0;
  const tier = clientTierForRides(ridesCount);
  if (!tier.discountPercent || !tier.code) return null;
  return {
    id: `loyalty_${tier.id}_${currentQuarter}`,
    code: tier.code,
    discountPercent: tier.discountPercent,
    discountFixed: 0,
  };
}

function calculateRidePoints({ role, priceEur = 0, isPeak = false }) {
  if (role === 'driver') {
    return 10 + (isPeak ? 5 : 0);
  }
  const fareBonus = Math.floor(Math.max(0, Number(priceEur) || 0) / 5);
  return 10 + fareBonus;
}

/**
 * Calcule le nouvel état fidélité après une course terminée.
 * Si le trimestre a changé, les anciens compteurs sont archivés dans
 * previousQuarter* et le nouveau trimestre repart à 0.
 */
function applyQuarterlyPoints({ currentState = {}, role = 'client', earnedPoints = 0, now = new Date() }) {
  const quarter = getQuarterKey(now);
  const sameQuarter = currentState.quarter === quarter;
  const basePoints = sameQuarter ? Math.max(0, Math.floor(Number(currentState.points) || 0)) : 0;
  const baseRides = sameQuarter ? Math.max(0, Math.floor(Number(currentState.ridesCount) || 0)) : 0;
  const newPoints = basePoints + Math.max(0, Math.floor(Number(earnedPoints) || 0));
  const newRidesCount = baseRides + 1;

  const baseArchive = {
    quarter,
    points: newPoints,
    ridesCount: newRidesCount,
    previousQuarter: sameQuarter
      ? (currentState.previousQuarter || null)
      : (currentState.quarter || null),
    previousQuarterPoints: sameQuarter
      ? (currentState.previousQuarterPoints ?? 0)
      : (Math.max(0, Math.floor(Number(currentState.points) || 0))),
    previousQuarterRidesCount: sameQuarter
      ? (currentState.previousQuarterRidesCount ?? 0)
      : (Math.max(0, Math.floor(Number(currentState.ridesCount) || 0))),
    previousQuarterTier: sameQuarter
      ? (currentState.previousQuarterTier || null)
      : (currentState.tierLabel || currentState.tier || null),
  };

  if (role === 'driver') {
    const tier = tierForPoints(newPoints, 'driver');
    return {
      ...baseArchive,
      tier: tier.id,
      tierLabel: tier.label,
      commissionRate: tier.commissionRate,
      nextTierLabel: tier.nextTierLabel,
      pointsToNextTier: tier.pointsToNextTier,
    };
  }

  const tier = clientTierForRides(newRidesCount);
  return {
    ...baseArchive,
    tier: tier.id,
    tierLabel: tier.label,
    discountPercent: tier.discountPercent,
    nextTierLabel: tier.nextTierLabel,
    ridesToNextTier: tier.ridesToNextTier,
  };
}

module.exports = {
  DRIVER_LAUNCH_OFFER_DAYS,
  DRIVER_LAUNCH_COMMISSION_RATE,
  DRIVER_TIERS,
  CLIENT_TIERS,
  getQuarterKey,
  tierForPoints,
  clientTierForRides,
  getEffectiveDriverCommissionRate,
  getClientLoyaltyDiscountPromo,
  calculateRidePoints,
  applyQuarterlyPoints,
};
