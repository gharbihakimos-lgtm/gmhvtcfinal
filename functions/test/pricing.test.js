const test = require('node:test');
const assert = require('node:assert/strict');

const {
  VEHICLES,
  resolveVehicles,
  calculateQuote,
  fleetForPassengers,
  allocate,
} = require('../pricing');

const config = {};
const vehicles = resolveVehicles(config);

const at = (h, m = 0) => new Date(2026, 11, 23, h, m); // 23 déc. 2026, mercredi

test('barèmes par défaut disponibles', () => {
  assert.deepEqual(fleetForPassengers(1), ['eco']);
  assert.deepEqual(fleetForPassengers(4), ['eco']);
  assert.deepEqual(fleetForPassengers(5), ['van']);
  assert.deepEqual(fleetForPassengers(7), ['van', 'eco']);
  assert.deepEqual(fleetForPassengers(16), ['van', 'van', 'eco']);
  assert.equal(VEHICLES.eco.name, 'Éco');
});

test('Éco course courte : minimum légal ARPE appliqué (≥ 9 € net chauffeur)', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 2, durationMinutes: 5, passengers: 1, now: at(10),
  });
  // 2 + 3 + 1.25 = 6.25 -> plancher Éco / ARPE 10.60 € (>= 9 / 0.85 = 10.59 €)
  assert.equal(q.basePriceCents, 1060);
  assert.equal(q.priceCents, 1060);
});

test('Éco course standard : base + km + min', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 20, durationMinutes: 20, passengers: 1, now: at(10),
  });
  // 2 + 30 + 5 = 37
  assert.equal(q.basePriceCents, 3700);
  assert.equal(q.priceCents, 3700);
  assert.equal(q.surge, 1);
});

test('pointe nocturne (22h-6h) x1.2', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 20, durationMinutes: 20, passengers: 1, now: at(23),
  });
  assert.equal(q.surge, 1.2);
  assert.equal(q.basePriceCents, 4440); // 37 * 1.2
});

test('pointe week-end, max des deux pointe', () => {
  const sunday = new Date(2026, 11, 27, 23, 0); // dimanche 23h
  const q = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 20, durationMinutes: 20, passengers: 1, now: sunday,
  });
  assert.equal(q.surge, 1.2);
});

test('config/pricing surcharge et barèmes personnalisés', () => {
  const custom = resolveVehicles({
    clientBaseFare: 5,
    perKmRate: 2,
    nightSurge: 1.5,
    categories: {
      'Éco': { baseFare: 4, perKmRate: 3, perMinRate: 0.5 },
    },
  });
  const eco = custom.find((v) => v.id === 'eco');
  assert.equal(eco.baseFare, 4);
  assert.equal(eco.perKm, 3);
  assert.equal(eco.perMin, 0.5);
  assert.equal(eco.minimum, 5);

  const q = calculateQuote({
    vehicles: custom, vehicleId: 'eco', distanceKm: 10, durationMinutes: 10, passengers: 1, now: at(23),
  });
  // (4 + 30 + 5) * 1.5 = 58.5
  assert.equal(q.basePriceCents, 5850);
});

test('promo en pourcentage', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 20, durationMinutes: 20, passengers: 1,
    promo: { discountPercent: 20, discountFixed: 0 }, now: at(10),
  });
  assert.equal(q.basePriceCents, 3700);
  assert.equal(q.promoDiscountCents, 740);
  assert.equal(q.priceCents, 2960);
});

test('offre de lancement -50 % plafonnée à 10 €', () => {
  const shortRide = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 5, durationMinutes: 8, passengers: 1,
    promo: { discountPercent: 50, discountFixed: 0, maxDiscount: 10 }, now: at(10),
  });
  assert.equal(shortRide.promoDiscountCents, Math.round(shortRide.basePriceCents * 0.5));
  assert.ok(shortRide.promoDiscountCents < 1000);

  const longRide = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 20, durationMinutes: 20, passengers: 1,
    promo: { discountPercent: 50, discountFixed: 0, maxDiscount: 10 }, now: at(10),
  });
  assert.equal(longRide.basePriceCents, 3700);
  assert.equal(longRide.promoDiscountCents, 1000);
  assert.equal(longRide.priceCents, 2700);
});

test('promo en montant fixe', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 20, durationMinutes: 20, passengers: 1,
    promo: { discountPercent: 0, discountFixed: 5 }, now: at(10),
  });
  assert.equal(q.basePriceCents, 3700);
  assert.equal(q.promoDiscountCents, 500);
  assert.equal(q.priceCents, 3200);
});

test('promo fixe + pourcentage cumulés', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 20, durationMinutes: 20, passengers: 1,
    promo: { discountPercent: 20, discountFixed: 5 }, now: at(10),
  });
  assert.equal(q.promoDiscountCents, 1240);
  assert.equal(q.priceCents, 2460);
});

test('promo fixe plus grande que le prix : prix zéro, pas négatif', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 2, durationMinutes: 5, passengers: 1,
    promo: { discountPercent: 0, discountFixed: 999 }, now: at(10),
  });
  assert.equal(q.basePriceCents, 1060);
  assert.equal(q.promoDiscountCents, 1060);
  assert.equal(q.priceCents, 0);
});

test('flotte 7 passagers : les parties somment au total', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'group', distanceKm: 30, durationMinutes: 40, passengers: 7, now: at(10),
  });
  assert.equal(q.vehicles.length, 2);
  assert.equal(q.vehicles.reduce((s, v) => s + v.basePriceCents, 0), q.basePriceCents);
  assert.equal(q.vehicles.reduce((s, v) => s + v.promoDiscountCents, 0), q.promoDiscountCents);
  assert.equal(q.vehicles.reduce((s, v) => s + v.priceCents, 0), q.priceCents);
  assert.equal(q.priceCents, q.basePriceCents - q.promoDiscountCents);
  assert.ok(q.priceCents > 0);
});

test('flotte + promo : sommes cohérentes', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'group', distanceKm: 30, durationMinutes: 40, passengers: 9,
    promo: { discountPercent: 10, discountFixed: 0 }, now: at(10),
  });
  assert.equal(q.vehicles.reduce((s, v) => s + v.priceCents, 0), q.priceCents);
  assert.equal(q.vehicles.reduce((s, v) => s + v.basePriceCents, 0), q.basePriceCents);
  assert.equal(q.vehicles.reduce((s, v) => s + v.promoDiscountCents, 0), q.promoDiscountCents);
});

test('allocate: la somme des parts égale le total (reste à la dernière)', () => {
  const parts = allocate(1001, [1, 1, 1]);
  assert.equal(parts.reduce((s, n) => s + n, 0), 1001);
  assert.equal(parts[2], 1001 - parts[0] - parts[1]);
});

test('entrées invalides rejetées', () => {
  assert.throws(() => calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: -1, durationMinutes: 10, passengers: 1, now: at(10),
  }), /invalid_distance/);
  assert.throws(() => calculateQuote({
    vehicles, vehicleId: 'eco', distanceKm: 10, durationMinutes: -1, passengers: 1, now: at(10),
  }), /invalid_duration/);
  assert.throws(() => calculateQuote({
    vehicles, vehicleId: 'inconnu', distanceKm: 10, durationMinutes: 10, passengers: 1, now: at(10),
  }), /unknown_vehicle/);
});

test('devise : centimes cohérents avec le prix en euros', () => {
  const q = calculateQuote({
    vehicles, vehicleId: 'premium', distanceKm: 45.5, durationMinutes: 55, passengers: 1, now: at(10),
  });
  assert.equal(q.priceCents, Math.round((q.priceCents / 100) * 100));
  assert.equal(q.vehicles[0].priceCents, q.priceCents);
});
