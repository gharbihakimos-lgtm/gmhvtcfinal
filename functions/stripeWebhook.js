'use strict';

/**
 * Pure/injectable Stripe webhook handler logic for GMH VTC.
 * Keeps signature verification fail-closed and event processing idempotent.
 */

const SUPPORTED_EVENTS = new Set([
  'account.updated',
  'payment_intent.succeeded',
  'payment_intent.payment_failed',
  'charge.dispute.created',
  'charge.refunded',
  'payout.failed',
]);

async function findFirstDoc(collectionRef, field, value) {
  if (!value || typeof value !== 'string') return null;
  const snap = await collectionRef.where(field, '==', value).limit(1).get();
  if (!snap || snap.empty || !Array.isArray(snap.docs) || snap.docs.length === 0) {
    return null;
  }
  return snap.docs[0];
}

async function findRideByPaymentIntent(db, paymentIntentId) {
  if (!paymentIntentId) return null;
  const rides = db.collection('rides');
  const direct = await findFirstDoc(rides, 'paymentIntentId', paymentIntentId);
  if (direct) return direct;
  const balance = await findFirstDoc(rides, 'balancePaymentIntentId', paymentIntentId);
  if (balance) return balance;
  return null;
}

async function handleStripeEvent({ db, event, timestamp, summarizeStripeAccount }) {
  const obj = event?.data?.object || {};
  const notifications = db.collection('notifications');

  switch (event.type) {
    case 'account.updated': {
      const accountId = obj.id;
      const driverDoc = await findFirstDoc(db.collection('drivers'), 'stripeAccountId', accountId);
      if (!driverDoc) return { handled: false, reason: 'driver_not_found' };

      const summary = summarizeStripeAccount(obj);
      await driverDoc.ref.set({
        stripeBankSetupComplete: summary.setupComplete,
        stripeDetailsSubmitted: summary.detailsSubmitted,
        stripeHasBankAccount: summary.hasBankAccount,
        stripePayoutsEnabled: summary.payoutsEnabled,
        stripeChargesEnabled: obj.charges_enabled === true,
        stripeRequirementsDueCount: summary.requirementsDueCount,
        stripeRequirementsDue: summary.requirementsDue,
        stripeUpdatedAt: timestamp(),
      }, { merge: true });

      if (summary.requirementsDueCount > 0) {
        await notifications.doc(`stripe_req_${accountId}`).set({
          category: 'stripe',
          driverId: driverDoc.id,
          stripeAccountId: accountId,
          title: 'Compte Stripe chauffeur à compléter',
          message: `${summary.requirementsDueCount} élément(s) requis par Stripe pour ${accountId}.`,
          target: 'drivers',
          status: 'new',
          timestamp: timestamp(),
        }, { merge: true });
      }
      return { handled: true, driverId: driverDoc.id, setupComplete: summary.setupComplete };
    }

    case 'payment_intent.succeeded': {
      const rideDoc = await findRideByPaymentIntent(db, obj.id);
      if (!rideDoc) return { handled: false, reason: 'ride_not_found' };
      await rideDoc.ref.set({
        stripePaymentStatus: 'succeeded',
        stripeLastEventId: event.id,
        stripeUpdatedAt: timestamp(),
      }, { merge: true });
      return { handled: true, rideId: rideDoc.id };
    }

    case 'payment_intent.payment_failed': {
      const rideDoc = await findRideByPaymentIntent(db, obj.id);
      const errMsg = String(obj.last_payment_error?.message || 'Paiement refusé').slice(0, 200);
      if (rideDoc) {
        await rideDoc.ref.set({
          stripePaymentStatus: 'failed',
          stripeLastPaymentError: errMsg,
          stripeLastEventId: event.id,
          stripeUpdatedAt: timestamp(),
        }, { merge: true });
      }
      await notifications.doc(`stripe_pi_failed_${event.id}`).set({
        category: 'stripe',
        rideId: rideDoc?.id || null,
        paymentIntentId: obj.id || null,
        title: 'Échec de paiement Stripe',
        message: errMsg,
        target: 'all',
        status: 'new',
        timestamp: timestamp(),
      }, { merge: true });
      return { handled: true, rideId: rideDoc?.id || null };
    }

    case 'charge.dispute.created': {
      const paymentIntentId = typeof obj.payment_intent === 'string'
        ? obj.payment_intent
        : obj.payment_intent?.id || null;
      const rideDoc = await findRideByPaymentIntent(db, paymentIntentId);
      const amountEur = Number.isFinite(Number(obj.amount))
        ? `${(Number(obj.amount) / 100).toFixed(2)} €`
        : '';
      if (rideDoc) {
        await rideDoc.ref.set({
          hasDispute: true,
          disputeId: obj.id || null,
          disputeStatus: obj.status || 'needs_response',
          disputeReason: obj.reason || 'unknown',
          disputeAmountCents: Number(obj.amount || 0),
          stripeLastEventId: event.id,
          stripeUpdatedAt: timestamp(),
        }, { merge: true });
      }
      await notifications.doc(`stripe_dispute_${obj.id || event.id}`).set({
        category: 'stripe_dispute',
        rideId: rideDoc?.id || null,
        paymentIntentId,
        disputeId: obj.id || null,
        title: 'Litige Stripe ouvert (rétrofacturation)',
        message: `Contestation ${amountEur ? `de ${amountEur} ` : ''}(motif : ${obj.reason || 'inconnu'}).`,
        target: 'all',
        status: 'new',
        timestamp: timestamp(),
      }, { merge: true });
      return { handled: true, rideId: rideDoc?.id || null, disputeId: obj.id || null };
    }

    case 'charge.refunded': {
      const paymentIntentId = typeof obj.payment_intent === 'string'
        ? obj.payment_intent
        : obj.payment_intent?.id || null;
      const rideDoc = await findRideByPaymentIntent(db, paymentIntentId);
      if (!rideDoc) return { handled: false, reason: 'ride_not_found' };
      const refundedCents = Number(obj.amount_refunded || 0);
      const fullyRefunded = obj.refunded === true || (Number(obj.amount || 0) > 0 && refundedCents >= Number(obj.amount));
      await rideDoc.ref.set({
        stripeRefundedAmountCents: refundedCents,
        stripeFullyRefunded: fullyRefunded,
        stripeLastEventId: event.id,
        stripeUpdatedAt: timestamp(),
      }, { merge: true });
      return { handled: true, rideId: rideDoc.id, fullyRefunded };
    }

    case 'payout.failed': {
      const accountId = event.account || obj.destination || null;
      const driverDoc = accountId
        ? await findFirstDoc(db.collection('drivers'), 'stripeAccountId', accountId)
        : null;
      const failureMsg = String(obj.failure_message || obj.failure_code || 'Virement refusé').slice(0, 200);
      if (driverDoc) {
        await driverDoc.ref.set({
          stripeLastPayoutError: failureMsg,
          stripeLastPayoutFailureCode: obj.failure_code || null,
          stripeUpdatedAt: timestamp(),
        }, { merge: true });
      }
      await notifications.doc(`stripe_payout_failed_${obj.id || event.id}`).set({
        category: 'stripe',
        driverId: driverDoc?.id || null,
        stripeAccountId: accountId,
        title: 'Échec de virement Stripe',
        message: `${driverDoc ? 'Chauffeur' : 'Plateforme'} : ${failureMsg}`,
        target: driverDoc ? 'drivers' : 'all',
        status: 'new',
        timestamp: timestamp(),
      }, { merge: true });
      return { handled: true, driverId: driverDoc?.id || null };
    }

    default:
      return { handled: false, reason: 'ignored_event' };
  }
}

async function processStripeWebhookRequest({
  req,
  res,
  stripe,
  webhookSecret,
  webhookSecrets,
  db,
  timestamp,
  summarizeStripeAccount,
  logger = console,
}) {
  if (req.method !== 'POST') {
    res.status(405).send('Method Not Allowed');
    return;
  }

  const candidateSecrets = [
    ...(Array.isArray(webhookSecrets) ? webhookSecrets : []),
    ...(webhookSecret ? [webhookSecret] : []),
  ]
    .filter((s) => typeof s === 'string' && s.trim().length > 0)
    .map((s) => s.trim());

  // Fail closed when no signing secret is configured
  if (candidateSecrets.length === 0) {
    logger.error('Stripe webhook secret is missing.');
    res.status(500).send('Webhook secret not configured');
    return;
  }

  const signature = req.headers?.['stripe-signature'];
  if (!signature || !req.rawBody) {
    res.status(400).send('Missing Stripe signature or raw body');
    return;
  }

  let event;
  let lastErr;
  for (const secret of candidateSecrets) {
    try {
      event = stripe.webhooks.constructEvent(req.rawBody, signature, secret);
      break;
    } catch (err) {
      lastErr = err;
    }
  }
  if (!event) {
    logger.error('Stripe webhook signature verification failed:', lastErr?.message);
    res.status(400).send(`Webhook Error: ${lastErr?.message || 'Invalid signature'}`);
    return;
  }

  const eventRef = db.collection('stripe_events').doc(event.id);
  const existing = await eventRef.get();
  if (existing.exists && existing.data()?.status === 'processed') {
    res.status(200).json({ received: true, duplicate: true });
    return;
  }

  await eventRef.set({
    type: event.type,
    account: event.account || null,
    status: 'processing',
    receivedAt: timestamp(),
  }, { merge: true });

  try {
    const result = SUPPORTED_EVENTS.has(event.type)
      ? await handleStripeEvent({ db, event, timestamp, summarizeStripeAccount })
      : { handled: false, reason: 'ignored_event' };

    await eventRef.set({
      status: 'processed',
      result,
      processedAt: timestamp(),
    }, { merge: true });

    res.status(200).json({ received: true, ...result });
  } catch (err) {
    logger.error(`Stripe webhook handler error for ${event.id} (${event.type}):`, err);
    await eventRef.set({
      status: 'failed',
      error: String(err?.message || err).slice(0, 500),
      failedAt: timestamp(),
    }, { merge: true });
    res.status(500).json({ received: false, error: 'Handler error' });
  }
}

module.exports = {
  SUPPORTED_EVENTS,
  handleStripeEvent,
  processStripeWebhookRequest,
};
