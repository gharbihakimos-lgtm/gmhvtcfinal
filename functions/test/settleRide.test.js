const test = require('node:test');
const assert = require('node:assert/strict');
const { settleRide } = require('../settleRide');

test('transfert simulé et nouvelle exécution sans doublon', async () => {
  const ride = {
    status: 'completed', driverId: 'driver', paymentMethod: 'Carte',
    paymentIntentId: 'pi', finalPrice: 25, commissionAmount: 5, driverPayout: 20,
  };
  const ref = {
    get: async () => ({ exists: true, data: () => ride }),
    update: async values => Object.assign(ride, values),
  };
  const db = { collection: name => ({ doc: () => name === 'rides' ? ref : {
    get: async () => ({ data: () => ({ stripeAccountId: 'acct' }) }),
  } }) };
  const transfers = [];
  const stripe = {
    paymentIntents: { retrieve: async () => ({
      status: 'succeeded', currency: 'eur', amount_received: 2500, latest_charge: 'ch',
    }) },
    charges: { retrieve: async () => ({ amount_refunded: 0 }) },
    transfers: {
      list: async function* () { yield* transfers; },
      create: async data => {
        const transfer = { ...data, id: 'tr_1' };
        transfers.push(transfer);
        return transfer;
      },
    },
  };
  const options = { db, stripe, rideId: 'ride', timestamp: () => 'timestamp' };
  assert.equal((await settleRide(options)).status, 'transferred');
  assert.equal(transfers[0].amount, 2000);
  assert.equal((await settleRide(options)).status, 'transferred');
  assert.equal(transfers.length, 1);
});

test('capture uniquement le prix final autorisé', async () => {
  const ride = {
    status: 'completed', driverId: 'driver', clientId: 'client', paymentMethod: 'Carte',
    paymentIntentId: 'pi', finalPrice: 25, commissionAmount: 5, driverPayout: 20,
  };
  const ref = {
    get: async () => ({ exists: true, data: () => ride }),
    update: async values => Object.assign(ride, values),
  };
  const db = { collection: name => ({ doc: () => name === 'rides' ? ref : {
    get: async () => ({ data: () => ({ stripeAccountId: 'acct' }) }),
  } }) };
  let capturedAmount = 0;
  let captured = false;
  const stripe = {
    paymentIntents: {
      retrieve: async () => captured
        ? { status: 'succeeded', currency: 'eur', amount_received: capturedAmount,
            latest_charge: 'ch', metadata: { userId: 'client' } }
        : { status: 'requires_capture', currency: 'eur', amount: 3000,
            amount_capturable: 3000, metadata: { userId: 'client' } },
      capture: async (_id, params) => { capturedAmount = params.amount_to_capture; captured = true; },
    },
    charges: { retrieve: async () => ({ amount_refunded: 0 }) },
    transfers: {
      list: async function* () {},
      create: async data => ({ ...data, id: 'tr_1' }),
    },
  };
  const result = await settleRide({ db, stripe, rideId: 'ride', timestamp: () => 'timestamp' });
  assert.equal(result.status, 'transferred');
  assert.equal(capturedAmount, 2500);
});
