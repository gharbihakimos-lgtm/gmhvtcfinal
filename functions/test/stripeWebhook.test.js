'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { processStripeWebhookRequest } = require('../stripeWebhook');

function createFakeDb(seed = {}) {
  const store = new Map();
  for (const [path, data] of Object.entries(seed)) {
    store.set(path, { ...data });
  }

  const makeDocRef = (path) => ({
    id: path.split('/').pop(),
    path,
    async get() {
      return {
        id: path.split('/').pop(),
        exists: store.has(path),
        data: () => (store.has(path) ? { ...store.get(path) } : undefined),
      };
    },
    async set(data, options) {
      if (options?.merge && store.has(path)) {
        store.set(path, { ...store.get(path), ...data });
      } else {
        store.set(path, { ...data });
      }
    },
  });

  const db = {
    collection(colName) {
      return {
        doc(id) {
          return makeDocRef(`${colName}/${id}`);
        },
        where(field, _op, value) {
          return {
            limit() {
              return {
                async get() {
                  const docs = [];
                  for (const [path, data] of store.entries()) {
                    if (path.startsWith(`${colName}/`) && data[field] === value) {
                      docs.push({
                        id: path.split('/').pop(),
                        ref: makeDocRef(path),
                        data: () => ({ ...data }),
                      });
                      break;
                    }
                  }
                  return { empty: docs.length === 0, docs };
                },
              };
            },
          };
        },
      };
    },
    _store: store,
  };
  return db;
}

function createFakeRes() {
  return {
    statusCode: 200,
    body: null,
    status(code) {
      this.statusCode = code;
      return this;
    },
    send(payload) {
      this.body = payload;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
  };
}

const summarizeStripeAccount = (account) => ({
  setupComplete: account.details_submitted === true && Boolean(account.external_accounts?.data?.length),
  detailsSubmitted: account.details_submitted === true,
  hasBankAccount: Boolean(account.external_accounts?.data?.length),
  payoutsEnabled: account.payouts_enabled === true,
  requirementsDue: account.requirements?.currently_due || [],
  requirementsDueCount: (account.requirements?.currently_due || []).length,
});

const silentLogger = { error() {}, log() {} };
const ts = () => 'SERVER_TS';

test('fails closed when STRIPE_WEBHOOK_SECRET is missing', async () => {
  const res = createFakeRes();
  await processStripeWebhookRequest({
    req: { method: 'POST', headers: { 'stripe-signature': 'sig' }, rawBody: Buffer.from('{}') },
    res,
    stripe: { webhooks: { constructEvent: () => { throw new Error('should not run'); } } },
    webhookSecret: '',
    db: createFakeDb(),
    timestamp: ts,
    summarizeStripeAccount,
    logger: silentLogger,
  });
  assert.equal(res.statusCode, 500);
});

test('rejects invalid signature with 400', async () => {
  const res = createFakeRes();
  await processStripeWebhookRequest({
    req: { method: 'POST', headers: { 'stripe-signature': 'bad' }, rawBody: Buffer.from('{}') },
    res,
    stripe: { webhooks: { constructEvent: () => { throw new Error('Invalid sig'); } } },
    webhookSecret: 'whsec_test',
    db: createFakeDb(),
    timestamp: ts,
    summarizeStripeAccount,
    logger: silentLogger,
  });
  assert.equal(res.statusCode, 400);
});

test('handles account.updated and deduplicates duplicate deliveries', async () => {
  const db = createFakeDb({
    'drivers/drv_1': { stripeAccountId: 'acct_123', stripeBankSetupComplete: false },
  });
  const event = {
    id: 'evt_acc_1',
    type: 'account.updated',
    data: {
      object: {
        id: 'acct_123',
        details_submitted: true,
        payouts_enabled: true,
        charges_enabled: true,
        external_accounts: { data: [{ object: 'bank_account', last4: '1234' }] },
        requirements: { currently_due: [] },
      },
    },
  };
  const stripe = { webhooks: { constructEvent: () => event } };

  const res1 = createFakeRes();
  await processStripeWebhookRequest({
    req: { method: 'POST', headers: { 'stripe-signature': 'ok' }, rawBody: Buffer.from('{}') },
    res: res1,
    stripe,
    webhookSecret: 'whsec_test',
    db,
    timestamp: ts,
    summarizeStripeAccount,
    logger: silentLogger,
  });
  assert.equal(res1.statusCode, 200);
  assert.equal(res1.body.setupComplete, true);
  assert.equal(db._store.get('drivers/drv_1').stripeBankSetupComplete, true);

  const res2 = createFakeRes();
  await processStripeWebhookRequest({
    req: { method: 'POST', headers: { 'stripe-signature': 'ok' }, rawBody: Buffer.from('{}') },
    res: res2,
    stripe,
    webhookSecret: 'whsec_test',
    db,
    timestamp: ts,
    summarizeStripeAccount,
    logger: silentLogger,
  });
  assert.equal(res2.statusCode, 200);
  assert.equal(res2.body.duplicate, true);
});

test('handles charge.dispute.created and creates admin alert', async () => {
  const db = createFakeDb({
    'rides/ride_1': { paymentIntentId: 'pi_999' },
  });
  const event = {
    id: 'evt_disp_1',
    type: 'charge.dispute.created',
    data: {
      object: {
        id: 'dp_1',
        payment_intent: 'pi_999',
        amount: 2500,
        status: 'needs_response',
        reason: 'fraudulent',
      },
    },
  };
  const res = createFakeRes();
  await processStripeWebhookRequest({
    req: { method: 'POST', headers: { 'stripe-signature': 'ok' }, rawBody: Buffer.from('{}') },
    res,
    stripe: { webhooks: { constructEvent: () => event } },
    webhookSecret: 'whsec_test',
    db,
    timestamp: ts,
    summarizeStripeAccount,
    logger: silentLogger,
  });
  assert.equal(res.statusCode, 200);
  assert.equal(db._store.get('rides/ride_1').hasDispute, true);
  assert.equal(db._store.get('rides/ride_1').disputeId, 'dp_1');
  assert.equal(db._store.get('notifications/stripe_dispute_dp_1').category, 'stripe_dispute');
});

test('handles charge.refunded and payout.failed', async () => {
  const db = createFakeDb({
    'rides/ride_2': { paymentIntentId: 'pi_ref' },
    'drivers/drv_2': { stripeAccountId: 'acct_drv2' },
  });
  const refundRes = createFakeRes();
  await processStripeWebhookRequest({
    req: { method: 'POST', headers: { 'stripe-signature': 'ok' }, rawBody: Buffer.from('{}') },
    res: refundRes,
    stripe: {
      webhooks: {
        constructEvent: () => ({
          id: 'evt_ref_1',
          type: 'charge.refunded',
          data: { object: { payment_intent: 'pi_ref', amount: 1500, amount_refunded: 1500, refunded: true } },
        }),
      },
    },
    webhookSecret: 'whsec_test',
    db,
    timestamp: ts,
    summarizeStripeAccount,
    logger: silentLogger,
  });
  assert.equal(refundRes.statusCode, 200);
  assert.equal(db._store.get('rides/ride_2').stripeFullyRefunded, true);

  const payoutRes = createFakeRes();
  await processStripeWebhookRequest({
    req: { method: 'POST', headers: { 'stripe-signature': 'ok' }, rawBody: Buffer.from('{}') },
    res: payoutRes,
    stripe: {
      webhooks: {
        constructEvent: () => ({
          id: 'evt_pay_1',
          type: 'payout.failed',
          account: 'acct_drv2',
          data: { object: { id: 'po_1', failure_code: 'account_closed', failure_message: 'Compte fermé' } },
        }),
      },
    },
    webhookSecret: 'whsec_test',
    db,
    timestamp: ts,
    summarizeStripeAccount,
    logger: silentLogger,
  });
  assert.equal(payoutRes.statusCode, 200);
  assert.equal(db._store.get('drivers/drv_2').stripeLastPayoutFailureCode, 'account_closed');
  assert.equal(db._store.get('notifications/stripe_payout_failed_po_1').driverId, 'drv_2');
});

test('accepts events signed with the second Connect webhook secret', async () => {
  const db = createFakeDb({
    'drivers/drv_c': { stripeAccountId: 'acct_conn', stripeBankSetupComplete: false },
  });
  const res = createFakeRes();
  await processStripeWebhookRequest({
    req: { method: 'POST', headers: { 'stripe-signature': 'sig_conn' }, rawBody: Buffer.from('{}') },
    res,
    stripe: {
      webhooks: {
        constructEvent: (_raw, _sig, secret) => {
          if (secret !== 'whsec_connect') throw new Error('Wrong secret');
          return {
            id: 'evt_conn_1',
            type: 'account.updated',
            data: {
              object: {
                id: 'acct_conn',
                details_submitted: true,
                payouts_enabled: true,
                charges_enabled: true,
                external_accounts: { data: [{ object: 'bank_account', last4: '4321' }] },
                requirements: { currently_due: [] },
              },
            },
          };
        },
      },
    },
    webhookSecrets: ['whsec_account', 'whsec_connect'],
    db,
    timestamp: ts,
    summarizeStripeAccount,
    logger: silentLogger,
  });
  assert.equal(res.statusCode, 200);
  assert.equal(db._store.get('drivers/drv_c').stripeBankSetupComplete, true);
});
