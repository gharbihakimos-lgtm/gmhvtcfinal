const test = require('node:test');
const assert = require('node:assert/strict');

const { createRideQuote } = require('../quotes');

const NOW = new Date(2026, 11, 23, 10, 0, 0); // mercredi 10h, pas de pointe

function fakeDb({ config = {}, promo = null } = {}) {
  const written = [];
  const db = {
    collection(name) {
      if (name === 'config') {
        return {
          doc: () => ({
            get: async () => ({ exists: true, data: () => config }),
          }),
        };
      }
      if (name === 'promo_codes') {
        return {
          where: () => ({
            limit: () => ({
              get: async () => (promo ? { empty: false, docs: [{ id: promo.doc.id, data: () => promo.doc }] } : { empty: true }),
            }),
          }),
        };
      }
      if (name === 'rideQuotes') {
        return {
          add: async (data) => {
            written.push(data);
            return { id: 'quote_123' };
          },
        };
      }
      throw new Error(`unexpected collection ${name}`);
    },
  };
  return { db, written };
}

function stubOsm(distanceM, durationS) {
  global.fetch = async () => ({
    ok: true,
    json: async () => ({ routes: [{ distance: distanceM, duration: durationS }] }),
  });
}

test('devis serveur : prix et itinéraire', async () => {
  stubOsm(20000, 1200); // 20 km, 20 min
  const { db, written } = fakeDb();

  const quote = await createRideQuote({
    db,
    uid: 'user_1',
    input: {
      pickup: { lat: 48.8584, lng: 2.2945, address: 'Tour Eiffel' },
      destination: { lat: 48.8606, lng: 2.3376, address: 'Champs-Élysées' },
      vehicleId: 'eco',
      passengers: 1,
    },
    now: NOW,
  });

  assert.equal(quote.quoteId, 'quote_123');
  assert.equal(quote.priceCents, 3700); // 2 + 20*1.5 + 20*0.25
  assert.equal(quote.price, 37);
  assert.equal(quote.basePriceCents, 3700);
  assert.equal(quote.distanceKm, 20);
  assert.equal(quote.durationMins, 20);
  assert.equal(quote.vehicles.length, 1);
  assert.equal(quote.vehicles[0].priceCents, 3700);

  const stored = written[0];
  assert.equal(stored.userId, 'user_1');
  assert.equal(stored.priceCents, 3700);
  assert.equal(stored.distanceKm, 20);
  assert.equal(stored.durationMins, 20);
  assert.equal(stored.vehicleId, 'eco');
  assert.equal(stored.currency, 'eur');
  assert.ok(stored.expiresAt.toMillis() > NOW.getTime());
});

test('devis : promo appliquée par le serveur', async () => {
  stubOsm(20000, 1200);
  const { db, written } = fakeDb({
    promo: {
      doc: {
        id: 'promo_1',
        code: 'BIO10',
        active: true,
        discountPercent: 10,
        discountFixed: 0,
        maxUses: -1,
        usedCount: 0,
        usedBy: [],
        expiresAt: null,
      },
    },
  });

  const quote = await createRideQuote({
    db,
    uid: 'user_1',
    input: {
      pickup: { lat: 48.8584, lng: 2.2945, address: 'A' },
      destination: { lat: 48.8606, lng: 2.3376, address: 'B' },
      vehicleId: 'eco',
      passengers: 1,
      promoCode: 'bio10',
    },
    now: NOW,
  });

  assert.equal(quote.promoDiscountCents, 370);
  assert.equal(quote.priceCents, 3330);
  assert.equal(written[0].promoId, 'promo_1');
  assert.equal(written[0].promoCode, 'BIO10');
});

test('devis : coordonnées identiques rejetées', async () => {
  stubOsm(1000, 60);
  const { db } = fakeDb();
  await assert.rejects(
    createRideQuote({
      db,
      uid: 'user_1',
      input: {
        pickup: { lat: 48.8584, lng: 2.2945, address: 'A' },
        destination: { lat: 48.8584, lng: 2.2945, address: 'B' },
        vehicleId: 'eco',
        passengers: 1,
      },
    }),
    (error) => error.code === 'invalid_argument',
  );
});

test('devis : véhicule inconnu rejeté', async () => {
  stubOsm(1000, 60);
  const { db } = fakeDb();
  await assert.rejects(
    createRideQuote({
      db,
      uid: 'user_1',
      input: {
        pickup: { lat: 48.8584, lng: 2.2945, address: 'A' },
        destination: { lat: 48.8606, lng: 2.3376, address: 'B' },
        vehicleId: 'luxe',
        passengers: 1,
      },
    }),
    (error) => error.code === 'invalid_argument',
  );
});

test('devis : flotte 7 passagers = 2 véhicules qui somment', async () => {
  stubOsm(30000, 2400);
  const { db, written } = fakeDb();

  const quote = await createRideQuote({
    db,
    uid: 'user_1',
    input: {
      pickup: { lat: 48.8584, lng: 2.2945, address: 'A' },
      destination: { lat: 48.87, lng: 2.35, address: 'B' },
      vehicleId: 'group',
      passengers: 7,
    },
    now: NOW,
  });

  assert.equal(quote.vehicles.length, 2);
  assert.equal(
    quote.vehicles.reduce((s, v) => s + v.priceCents, 0),
    quote.priceCents,
  );
  assert.equal(written[0].groupIndex, undefined);
  assert.equal(written[0].vehicles.length, 2);
});

test('devis : date passée rejetée', async () => {
  stubOsm(1000, 60);
  const { db } = fakeDb();
  await assert.rejects(
    createRideQuote({
      db,
      uid: 'user_1',
      input: {
        pickup: { lat: 48.8584, lng: 2.2945, address: 'A' },
        destination: { lat: 48.8606, lng: 2.3376, address: 'B' },
        vehicleId: 'eco',
        passengers: 1,
        scheduledAt: '2020-01-01T10:00:00.000Z',
      },
    }),
    (error) => error.code === 'invalid_argument',
  );
});

test('devis serveur : catégorie Élec acceptée', async () => {
  stubOsm(10000, 600); // 10 km, 10 min => 2.5 + 16.5 + 3.0 = 22.00 €
  const { db, written } = fakeDb();
  const quote = await createRideQuote({
    db,
    uid: 'user_elec',
    input: {
      pickup: { lat: 48.1113, lng: -1.6794, address: 'Rennes' },
      destination: { lat: 48.0689, lng: -1.7301, address: 'Aéroport' },
      vehicleId: 'elec',
      passengers: 2,
    },
    now: NOW,
  });
  assert.equal(quote.vehicleId, 'elec');
  assert.equal(quote.vehicleName, 'Élec');
  assert.equal(quote.priceCents, 2200);
  assert.equal(written[0].vehicleId, 'elec');
});
