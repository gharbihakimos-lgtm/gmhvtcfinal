const DISPATCH_RADIUS_WAVES_KM = [3, 6, 12, 20, 35];

function canReceiveRideOffer(dispatch = {}, activeRide = null) {
  if (dispatch.queuedRideId) return false;
  if (!dispatch.activeRideId) return true;
  return dispatch.availabilityStatus === 'ready_for_next_ride'
    && activeRide?.status === 'in_progress';
}

function getRideAcceptanceMode({ dispatch = {}, activeRide = null, driverId }) {
  if (dispatch.queuedRideId) return 'blocked';
  if (!dispatch.activeRideId) return 'normal';
  if (!activeRide || ['completed', 'cancelled'].includes(activeRide.status)) {
    return 'normal';
  }
  if (activeRide.status === 'in_progress'
      && activeRide.driverId === driverId
      && dispatch.availabilityStatus === 'ready_for_next_ride') {
    return 'queued';
  }
  return 'blocked';
}

/**
 * Selects eligible drivers using expanding radius waves:
 * 3 km -> 6 km -> 12 km -> 20 km -> 35 km (fallback Radar).
 * Within the same approximate distance band (~1.5 km), balances offers fairly
 * by choosing the driver who received the fewest/oldest offer.
 */
function selectNextDispatchWave(candidates = [], attemptedIds = new Set()) {
  const available = candidates.filter(
    (c) => c && c.id && Number.isFinite(c.distanceKm) && !attemptedIds.has(c.id),
  );
  if (available.length === 0) {
    return { radiusKm: null, driver: null, fallbackToRadar: true };
  }

  for (const radiusKm of DISPATCH_RADIUS_WAVES_KM) {
    const inWave = available.filter((c) => c.distanceKm <= radiusKm);
    if (inWave.length === 0) continue;

    // Group by ~1.5 km approximate distance bucket for fair dispatch
    inWave.sort((a, b) => {
      const bucketA = Math.floor(a.distanceKm / 1.5);
      const bucketB = Math.floor(b.distanceKm / 1.5);
      if (bucketA !== bucketB) return bucketA - bucketB;
      const lastA = Number(a.lastOfferAtMs || 0);
      const lastB = Number(b.lastOfferAtMs || 0);
      if (lastA !== lastB) return lastA - lastB;
      return a.distanceKm - b.distanceKm;
    });

    return { radiusKm, driver: inWave[0], fallbackToRadar: false };
  }

  return { radiusKm: null, driver: null, fallbackToRadar: true };
}

module.exports = {
  DISPATCH_RADIUS_WAVES_KM,
  canReceiveRideOffer,
  getRideAcceptanceMode,
  selectNextDispatchWave,
};
