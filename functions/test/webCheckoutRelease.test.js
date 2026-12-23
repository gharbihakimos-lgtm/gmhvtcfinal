const test = require('node:test');
const assert = require('node:assert');
const { planRelease, releaseCheckout } = require('../webCheckoutRelease');

const SESSION = 'cs_test_123';

function mockDb(ride = null) {
  return {
    collection: (name) => {
      assert.strictEqual(name, 'rides');
      return {
        where: () => ({
          limit: () => ({
            get: async () => ({
              empty: ride == null,
              docs: ride ? [{ id: 'ride_1', data: () => ride }] : [],
            }),
          }),
        }),
      };
    },
  };
}

function mockStripe(intent, metadata = { userId: 'u1' }) {
  const calls = { cancel: 0, refund: 0 };
  return {
    calls,
    checkout: {
      sessions: {
        retrieve: async () => ({ metadata, payment_intent: intent }),
      },
    },
    paymentIntents: {
      cancel: async () => { calls.cancel += 1; return { id: 'pi_1' }; },
    },
    refunds: {
      create: async () => { calls.refund += 1; return { id: 're_1' }; },
    },
  };
}

const base = { db: mockDb(null), stripe: mockStripe({ id: 'pi_1', status: 'requires_capture' }), sessionId: SESSION, userId: 'u1' };

test('planRelease: aucune action si une course est liée', () => {
  assert.deepStrictEqual(planRelease({ intentStatus: 'requires_capture', hasLinkedRide: true }),
    { action: 'none', reason: 'ride_already_exists' });
});

test('planRelease: annulation si le paiement est seulement autorisé', () => {
  for (const status of ['requires_capture', 'requires_confirmation', 'requires_payment_method']) {
    assert.strictEqual(planRelease({ intentStatus: status, hasLinkedRide: false }).action, 'cancel');
  }
});

test('planRelease: remboursement si la capture a déjà eu lieu', () => {
  assert.strictEqual(planRelease({ intentStatus: 'succeeded', hasLinkedRide: false }).action, 'refund');
});

test('planRelease: rien à faire pour un statut inconnu', () => {
  assert.strictEqual(planRelease({ intentStatus: 'processing', hasLinkedRide: false }).action, 'none');
});

test('releaseCheckout annule le paiement non lié à une course', async () => {
  const stripe = mockStripe({ id: 'pi_1', status: 'requires_capture' });
  const result = await releaseCheckout({ ...base, stripe });
  assert.strictEqual(result.status, 'cancelled');
  assert.strictEqual(stripe.calls.cancel, 1);
  assert.strictEqual(stripe.calls.refund, 0);
});

test('releaseCheckout rembourse un paiement déjà capturé', async () => {
  const stripe = mockStripe({ id: 'pi_1', status: 'succeeded' });
  const result = await releaseCheckout({ ...base, stripe });
  assert.strictEqual(result.status, 'refunded');
  assert.strictEqual(stripe.calls.refund, 1);
  assert.strictEqual(stripe.calls.cancel, 0);
});

test('releaseCheckout ne touche pas une session déjà utilisée par une course', async () => {
  const stripe = mockStripe({ id: 'pi_1', status: 'requires_capture' });
  const result = await releaseCheckout({
    ...base, stripe,
    db: mockDb({ checkoutSessionId: SESSION }),
  });
  assert.strictEqual(result.status, 'already_used');
  assert.strictEqual(stripe.calls.cancel, 0);
  assert.strictEqual(stripe.calls.refund, 0);
});

test('releaseCheckout refuse une session qui n’appartient pas à l’utilisateur', async () => {
  const stripe = mockStripe({ id: 'pi_1', status: 'requires_capture' }, { userId: 'u2' });
  await assert.rejects(
    () => releaseCheckout({ ...base, stripe }),
    /another account/,
  );
  assert.strictEqual(stripe.calls.cancel, 0);
});
