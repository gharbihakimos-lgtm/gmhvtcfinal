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

test('déduit automatiquement une commission espèces due du transfert CB', async () => {
  const cashRide = {
    status: 'completed', driverId: 'driver', paymentMethod: 'Espèces',
    commissionAmount: 5,
    paymentSettlement: { status: 'cash_commission_due', commission: 500, payout: 2000 },
  };
  const cardRide = {
    status: 'completed', driverId: 'driver', paymentMethod: 'Carte',
    paymentIntentId: 'pi_card', finalPrice: 25, commissionAmount: 5, driverPayout: 20,
  };
  const cashRef = {
    id: 'cash_1',
    ref: null,
    data: () => cashRide,
    update: async (values) => Object.assign(cashRide, values),
  };
  cashRef.ref = cashRef;
  const cardRef = {
    get: async () => ({ exists: true, data: () => cardRide }),
    update: async (values) => Object.assign(cardRide, values),
  };
  const db = {
    collection: (name) => name === 'drivers'
      ? { doc: () => ({ get: async () => ({ data: () => ({ stripeAccountId: 'acct' }) }) }) }
      : {
          doc: () => cardRef,
          where: () => ({
            where: () => ({
              where: () => ({
                get: async () => ({ empty: false, docs: [cashRef] }),
              }),
            }),
          }),
        },
  };
  const transfers = [];
  const stripe = {
    paymentIntents: { retrieve: async () => ({
      status: 'succeeded', currency: 'eur', amount_received: 2500, latest_charge: 'ch_card',
    }) },
    charges: { retrieve: async () => ({ amount_refunded: 0 }) },
    transfers: {
      list: async function* () {},
      create: async (data) => {
        const t = { ...data, id: 'tr_net' };
        transfers.push(t);
        return t;
      },
    },
  };
  const result = await settleRide({ db, stripe, rideId: 'card_1', timestamp: () => 'ts' });
  assert.equal(result.status, 'transferred');
  assert.equal(transfers.length, 1);
  assert.equal(transfers[0].amount, 1500);
  assert.equal(result.cashCommissionDeductedCents, 500);
  assert.equal(cashRide.paymentSettlement.status, 'cash_deducted');
  assert.equal(cashRide.paymentSettlement.remainingDueCents, 0);
  assert.equal(cashRide.paymentSettlement.deductedFromRideId, 'card_1');
});

test('bloque capture et transfert tant que paymentReviewStatus est pending_admin_review', async () => {
  const ride = {
    status: 'completed', driverId: 'driver', clientId: 'client', paymentMethod: 'Carte',
    paymentIntentId: 'pi_hold', finalPrice: 25, commissionAmount: 5, driverPayout: 20,
    paymentReviewStatus: 'pending_admin_review',
  };
  const ref = {
    get: async () => ({ exists: true, data: () => ride }),
    update: async (values) => Object.assign(ride, values),
  };
  const db = { collection: () => ({ doc: () => ref }) };
  let stripeCalled = false;
  const stripe = {
    paymentIntents: { retrieve: async () => { stripeCalled = true; return {}; } },
  };
  const result = await settleRide({ db, stripe, rideId: 'hold_1', timestamp: () => 'ts' });
  assert.equal(result.status, 'pending_admin_review');
  assert.equal(stripeCalled, false);
});

test('décision admin 0 % annule le paiement sans transférer au chauffeur', async () => {
  const ride = {
    status: 'completed', driverId: 'driver', clientId: 'client', paymentMethod: 'Carte',
    paymentIntentId: 'pi_zero', finalPrice: 0, commissionAmount: 0, driverPayout: 0,
    paymentReviewStatus: 'rejected_none',
  };
  const ref = {
    get: async () => ({ exists: true, data: () => ride }),
    update: async (values) => Object.assign(ride, values),
  };
  const db = { collection: () => ({ doc: () => ref }) };
  let cancelledId = null;
  const stripe = {
    paymentIntents: {
      retrieve: async () => ({ status: 'requires_capture', amount_capturable: 2500 }),
      cancel: async (id) => { cancelledId = id; },
    },
  };
  const result = await settleRide({ db, stripe, rideId: 'zero_1', timestamp: () => 'ts' });
  assert.equal(result.status, 'cancelled_by_admin');
  assert.equal(cancelledId, 'pi_zero');
});

test('décision admin 50 % capture seulement la moitié et vire 50 % au chauffeur', async () => {
  const ride = {
    status: 'completed', driverId: 'driver', clientId: 'client', paymentMethod: 'Carte',
    paymentIntentId: 'pi_half', originalFinalPrice: 30, finalPrice: 15,
    commissionAmount: 3, driverPayout: 12, paymentReviewStatus: 'approved_half',
  };
  const ref = {
    get: async () => ({ exists: true, data: () => ride }),
    update: async (values) => Object.assign(ride, values),
  };
  const db = {
    collection: (name) => ({
      doc: () => name === 'rides' ? ref : { get: async () => ({ data: () => ({ stripeAccountId: 'acct' }) }) },
    }),
  };
  let capturedAmount = 0;
  let captured = false;
  const transfers = [];
  const stripe = {
    paymentIntents: {
      retrieve: async () => captured
        ? { status: 'succeeded', currency: 'eur', amount_received: capturedAmount, latest_charge: 'ch_h', metadata: { userId: 'client' } }
        : { status: 'requires_capture', currency: 'eur', amount: 3000, amount_capturable: 3000, metadata: { userId: 'client' } },
      capture: async (_id, params) => { capturedAmount = params.amount_to_capture; captured = true; },
    },
    charges: { retrieve: async () => ({ amount_refunded: 0 }) },
    transfers: {
      list: async function* () {},
      create: async (data) => { transfers.push(data); return { ...data, id: 'tr_h' }; },
    },
  };
  const result = await settleRide({ db, stripe, rideId: 'half_1', timestamp: () => 'ts' });
  assert.equal(result.status, 'transferred');
  assert.equal(capturedAmount, 1500);
  assert.equal(transfers[0].amount, 1200);
});

test('changement de destination avec supplément capture les deux PaymentIntents', async () => {
  const ride = {
    status: 'completed', driverId: 'driver', clientId: 'client', paymentMethod: 'Carte',
    paymentIntentId: 'pi_base', extraPaymentIntentIds: ['pi_extra'],
    finalPrice: 35, commissionAmount: 7, driverPayout: 28,
  };
  const ref = {
    get: async () => ({ exists: true, data: () => ride }),
    update: async (values) => Object.assign(ride, values),
  };
  const db = {
    collection: (name) => ({
      doc: () => name === 'rides' ? ref : { get: async () => ({ data: () => ({ stripeAccountId: 'acct' }) }) },
    }),
  };
  const state = {
    pi_base: { captured: false, cap: 2000, received: 0, charge: 'ch_base' },
    pi_extra: { captured: false, cap: 1500, received: 0, charge: 'ch_extra' },
  };
  const transfers = [];
  const stripe = {
    paymentIntents: {
      retrieve: async (id) => {
        const s = state[id];
        return s.captured
          ? { status: 'succeeded', currency: 'eur', amount_received: s.received, latest_charge: s.charge, metadata: { userId: 'client' } }
          : { status: 'requires_capture', currency: 'eur', amount: s.cap, amount_capturable: s.cap, metadata: { userId: 'client' } };
      },
      capture: async (id, params) => {
        state[id].captured = true;
        state[id].received = params.amount_to_capture;
      },
    },
    charges: { retrieve: async () => ({ amount_refunded: 0 }) },
    transfers: {
      list: async function* () {},
      create: async (data) => { transfers.push(data); return { ...data, id: `tr_${transfers.length}` }; },
    },
  };
  const result = await settleRide({ db, stripe, rideId: 'dest_1', timestamp: () => 'ts' });
  assert.equal(result.status, 'transferred');
  assert.equal(state.pi_base.received, 2000);
  assert.equal(state.pi_extra.received, 1500);
  assert.equal(transfers.reduce((sum, t) => sum + t.amount, 0), 2800);
});

test('code promo financé par GMH : transfert client + complément solde plateforme', async () => {
  const ride = {
    status: 'completed', driverId: 'driver', clientId: 'client', paymentMethod: 'Carte',
    paymentIntentId: 'pi_promo', finalPrice: 20, gmhPromoSubsidy: 5,
    commissionAmount: 3.75, driverPayout: 21.25,
  };
  const ref = {
    get: async () => ({ exists: true, data: () => ride }),
    update: async (values) => Object.assign(ride, values),
  };
  const db = {
    collection: (name) => ({
      doc: () => name === 'rides' ? ref : { get: async () => ({ data: () => ({ stripeAccountId: 'acct' }) }) },
    }),
  };
  const transfers = [];
  const stripe = {
    paymentIntents: {
      retrieve: async () => ({
        status: 'succeeded', currency: 'eur', amount_received: 2000,
        latest_charge: 'ch_promo', metadata: { userId: 'client' },
      }),
    },
    charges: { retrieve: async () => ({ amount_refunded: 0 }) },
    transfers: {
      list: async function* () {},
      create: async (data) => {
        const t = { ...data, id: `tr_${transfers.length + 1}` };
        transfers.push(t);
        return t;
      },
    },
  };
  const result = await settleRide({ db, stripe, rideId: 'promo_1', timestamp: () => 'ts' });
  assert.equal(result.status, 'transferred');
  assert.equal(transfers.length, 2);
  assert.equal(transfers[0].amount, 2000);
  assert.equal(transfers[0].source_transaction, 'ch_promo');
  assert.equal(transfers[1].amount, 125);
  assert.equal(transfers[1].source_transaction, undefined);
  assert.equal(result.subsidyTransferredCents, 125);
});
