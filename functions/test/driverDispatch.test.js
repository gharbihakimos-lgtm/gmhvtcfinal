const test = require('node:test');
const assert = require('node:assert/strict');
const {
  canReceiveRideOffer,
  getRideAcceptanceMode,
  selectNextDispatchWave,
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

test('selectNextDispatchWave élargit progressivement le rayon et équilibre la zone', () => {
  const candidates = [
    { id: 'd1', distanceKm: 1.2, lastOfferAtMs: 5000 },
    { id: 'd2', distanceKm: 1.4, lastOfferAtMs: 1000 },
    { id: 'd3', distanceKm: 8.5, lastOfferAtMs: 0 },
  ];
  const wave1 = selectNextDispatchWave(candidates, new Set());
  assert.equal(wave1.radiusKm, 3);
  assert.equal(wave1.driver.id, 'd2');

  const wave2 = selectNextDispatchWave(candidates, new Set(['d1', 'd2']));
  assert.equal(wave2.radiusKm, 12);
  assert.equal(wave2.driver.id, 'd3');

  const wave3 = selectNextDispatchWave(candidates, new Set(['d1', 'd2', 'd3']));
  assert.equal(wave3.fallbackToRadar, true);
  assert.equal(wave3.driver, null);
});
