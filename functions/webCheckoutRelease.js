'use strict';

const { HttpsError } = require('firebase-functions/v2/https');

const RELEASABLE = new Set([
  'requires_capture',
  'requires_confirmation',
  'requires_payment_method',
]);

/**
 * Décide ce qu'il faut faire d'un paiement dont la course n'a pas été créée.
 * Pur (testable sans Stripe/Firestore).
 */
function planRelease({ intentStatus, hasLinkedRide }) {
  if (hasLinkedRide) return { action: 'none', reason: 'ride_already_exists' };
  if (intentStatus === 'succeeded') return { action: 'refund', reason: 'captured' };
  if (RELEASABLE.has(intentStatus)) return { action: 'cancel', reason: intentStatus };
  return { action: 'none', reason: `nothing_to_release:${intentStatus || 'unknown'}` };
}

/**
 * Libère un paiement de checkout dont aucune course ne référence le PI.
 * Ne touche jamais une session liée à une course existante.
 */
async function releaseCheckout({ db, stripe, sessionId, userId, quoteId = null }) {
  if (typeof sessionId !== 'string' || !sessionId.startsWith('cs_')) {
    throw new HttpsError('invalid-argument', 'A valid Checkout sessionId is required.');
  }

  const session = await stripe.checkout.sessions.retrieve(sessionId, {
    expand: ['payment_intent'],
  });
  if (session.metadata?.userId !== userId) {
    throw new HttpsError('permission-denied', 'This checkout session belongs to another account.');
  }

  const intent = session.payment_intent;
  const paymentIntentId = typeof intent === 'string' ? intent : intent?.id;
  if (!paymentIntentId) return { status: 'no_payment', action: 'none' };

  const bySession = await db.collection('rides')
    .where('checkoutSessionId', '==', sessionId)
    .limit(1).get();
  if (!bySession.empty) {
    return { status: 'already_used', rideId: bySession.docs[0].id, action: 'none' };
  }
  const byIntent = await db.collection('rides')
    .where('paymentIntentId', '==', paymentIntentId)
    .limit(1).get();
  if (!byIntent.empty) {
    return { status: 'already_used', rideId: byIntent.docs[0].id, action: 'none' };
  }
  if (quoteId) {
    const byQuote = await db.collection('rides')
      .where('quoteId', '==', quoteId)
      .where('status', '!=', 'cancelled')
      .limit(1).get();
    if (!byQuote.empty) {
      return { status: 'already_used', rideId: byQuote.docs[0].id, action: 'none' };
    }
  }

  let intentStatus = intent?.status ?? null;
  if (!intentStatus && typeof intent === 'string') {
    const full = await stripe.paymentIntents.retrieve(paymentIntentId);
    intentStatus = full.status;
  }

  const plan = planRelease({ intentStatus, hasLinkedRide: false });
  if (plan.action === 'none') {
    return { status: intentStatus || 'unknown', action: 'none' };
  }

  if (plan.action === 'cancel') {
    await stripe.paymentIntents.cancel(paymentIntentId, {}, {
      idempotencyKey: `release-web-checkout-${sessionId}`,
    });
    return { status: 'cancelled', action: 'cancel' };
  }

  await stripe.refunds.create({ payment_intent: paymentIntentId }, {
    idempotencyKey: `refund-web-checkout-${sessionId}`,
  });
  return { status: 'refunded', action: 'refund' };
}

module.exports = { planRelease, releaseCheckout };
