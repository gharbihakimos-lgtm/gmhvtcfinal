'use strict';

/**
 * Système de points et statuts trimestriels (renouvellement tous les 3 mois)
 * pour les chauffeurs ET les clients GMH VTC.
 */

const DRIVER_TIERS = [
  { id: 'platine', label: 'Platine', minPoints: 600 },
  { id: 'or', label: 'Or', minPoints: 300 },
  { id: 'argent', label: 'Argent', minPoints: 100 },
  { id: 'bronze', label: 'Bronze', minPoints: 0 },
];

const CLIENT_TIERS = [
  { id: 'platine', label: 'Platine', minPoints: 300 },
  { id: 'or', label: 'Or', minPoints: 150 },
  { id: 'argent', label: 'Argent', minPoints: 50 },
  { id: 'bronze', label: 'Bronze', minPoints: 0 },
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
  const table = role === 'driver' ? DRIVER_TIERS : CLIENT_TIERS;
  const tier = table.find((t) => pts >= t.minPoints) || table[table.length - 1];
  const nextIdx = table.indexOf(tier) - 1;
  const nextTier = nextIdx >= 0 ? table[nextIdx] : null;
  return {
    id: tier.id,
    label: tier.label,
    points: pts,
    nextTierLabel: nextTier?.label || null,
    pointsToNextTier: nextTier ? Math.max(0, nextTier.minPoints - pts) : 0,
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
 * Si le trimestre a changé, les anciens points sont archivés dans
 * previousQuarterPoints / previousQuarterTier et le compteur repart à 0.
 */
function applyQuarterlyPoints({ currentState = {}, role = 'client', earnedPoints = 0, now = new Date() }) {
  const quarter = getQuarterKey(now);
  const sameQuarter = currentState.quarter === quarter;
  const basePoints = sameQuarter ? Math.max(0, Math.floor(Number(currentState.points) || 0)) : 0;
  const newPoints = basePoints + Math.max(0, Math.floor(Number(earnedPoints) || 0));
  const tier = tierForPoints(newPoints, role);

  return {
    quarter,
    points: newPoints,
    tier: tier.id,
    tierLabel: tier.label,
    nextTierLabel: tier.nextTierLabel,
    pointsToNextTier: tier.pointsToNextTier,
    previousQuarter: sameQuarter
      ? (currentState.previousQuarter || null)
      : (currentState.quarter || null),
    previousQuarterPoints: sameQuarter
      ? (currentState.previousQuarterPoints ?? 0)
      : (Math.max(0, Math.floor(Number(currentState.points) || 0))),
    previousQuarterTier: sameQuarter
      ? (currentState.previousQuarterTier || null)
      : (currentState.tierLabel || currentState.tier || null),
  };
}

module.exports = {
  DRIVER_TIERS,
  CLIENT_TIERS,
  getQuarterKey,
  tierForPoints,
  calculateRidePoints,
  applyQuarterlyPoints,
};
