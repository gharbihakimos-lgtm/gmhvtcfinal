const test = require('node:test');
const assert = require('node:assert/strict');
const {
  canReceiveRideOffer,
  getRideAcceptanceMode,
} = require('../driverDispatch');

test('un chauffeur sans course active reçoit une course normalement', () => {
  assert.equal(getRideAcceptanceMode({ dispatch: {}, driverId: 'driver' }), 'normal');
  assert.equal(canReceiveRideOffer({}), true);
});

test('une course acceptée mais pas démarrée bloque la course suivante', () => {
  const dispatch = {
    activeRideId: 'ride-1',
    availabilityStatus: 'busy_to_pickup',
  };
  const activeRide = { status: 'accepted', driverId: 'driver' };
  assert.equal(
    getRideAcceptanceMode({ dispatch, activeRide, driverId: 'driver' }),
    'blocked',
  );
  assert.equal(canReceiveRideOffer(dispatch, activeRide), false);
});

test('après le démarrage, une seule course suivante peut être réservée', () => {
  const dispatch = {
    activeRideId: 'ride-1',
    availabilityStatus: 'ready_for_next_ride',
  };
  const activeRide = { status: 'in_progress', driverId: 'driver' };
  assert.equal(
    getRideAcceptanceMode({ dispatch, activeRide, driverId: 'driver' }),
    'queued',
  );
  assert.equal(canReceiveRideOffer(dispatch, activeRide), true);
  assert.equal(
    getRideAcceptanceMode({
      dispatch: { ...dispatch, queuedRideId: 'ride-2' },
      activeRide,
      driverId: 'driver',
    }),
    'blocked',
  );
  assert.equal(
    canReceiveRideOffer({ ...dispatch, queuedRideId: 'ride-2' }, activeRide),
    false,
  );
});

test('une course déjà terminée libère le chauffeur pour une autre course', () => {
  const dispatch = {
    activeRideId: 'ride-1',
    availabilityStatus: 'online',
  };
  const activeRide = { status: 'completed', driverId: 'driver' };
  assert.equal(
    getRideAcceptanceMode({ dispatch, activeRide, driverId: 'driver' }),
    'normal',
  );
});
