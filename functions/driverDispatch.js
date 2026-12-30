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

module.exports = { canReceiveRideOffer, getRideAcceptanceMode };
