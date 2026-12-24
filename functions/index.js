const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentCreated, onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { setGlobalOptions } = require("firebase-functions/v2");
const { defineSecret } = require("firebase-functions/params");
const { createRideQuote: buildQuote, requireQuote, routeGeometry } = require("./quotes");
const { releaseCheckout } = require("./webCheckoutRelease");
const admin = require("firebase-admin");
const nodemailer = require("nodemailer");
const stripeSecretKey = defineSecret("STRIPE_SECRET_KEY");
const contactEmail = 'contact@gmhvtc.fr';
const hostingerEmailPassword = defineSecret("HOSTINGER_EMAIL_PASSWORD");
const createContactMailer = () => nodemailer.createTransport({
  host: 'smtp.hostinger.com',
  port: 465,
  secure: true,
  auth: { user: contactEmail, pass: hostingerEmailPassword.value() },
});
const getStripe = () => require("stripe")(stripeSecretKey.value());

async function getOrCreateStripeCustomer(stripe, uid, email) {
  const db = admin.firestore();
  const userRef = db.collection('users').doc(uid);
  const userSnapshot = await userRef.get();
  const storedId = userSnapshot.data()?.stripeCustomerId;
  if (storedId) {
    const stored = await stripe.customers.retrieve(storedId);
    if (!stored.deleted && stored.metadata?.firebaseUID === uid) return stored;
  }
  const existing = await stripe.customers.search({
    query: `metadata['firebaseUID']:'${uid}'`, limit: 1,
  });
  const customer = existing.data[0] || await stripe.customers.create({
    email: email || undefined,
    metadata: { firebaseUID: uid },
  }, { idempotencyKey: `firebase-customer-${uid}` });
  await userRef.set({ stripeCustomerId: customer.id }, { merge: true });
  return customer;
}

// Déploiement en europe-west1 pour la proximité
setGlobalOptions({ region: "europe-west1" });

admin.initializeApp();

const isRecentLocation = (location) =>
  typeof location.updatedAt?.toMillis === "function" &&
  Date.now() - location.updatedAt.toMillis() <= 90000;

const INVALID_FCM_CODES = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);

async function sendFcmNotification({ tokenEntries, title, body, data = {} }) {
  const uniqueMap = new Map();
  for (const entry of tokenEntries) {
    if (entry?.token && typeof entry.token === "string") {
      const clean = entry.token.trim();
      if (clean && !uniqueMap.has(clean)) {
        uniqueMap.set(clean, entry);
      }
    }
  }
  const tokens = [...uniqueMap.keys()];
  if (tokens.length === 0) return { sent: 0, failed: 0 };

  const stringData = {};
  for (const [k, v] of Object.entries(data)) {
    if (v !== undefined && v !== null) stringData[k] = String(v);
  }
  if (!stringData.click_action) {
    stringData.click_action = "FLUTTER_NOTIFICATION_CLICK";
  }

  let sent = 0;
  let failed = 0;
  const stale = [];

  for (let i = 0; i < tokens.length; i += 500) {
    const chunk = tokens.slice(i, i + 500);
    try {
      const response = await admin.messaging().sendEachForMulticast({
        tokens: chunk,
        notification: { title, body },
        data: stringData,
        android: {
          priority: "high",
          notification: {
            channelId: "high_importance_channel",
            sound: "default",
          },
        },
        apns: {
          payload: {
            aps: {
              sound: "default",
              badge: 1,
            },
          },
        },
      });
      sent += response.successCount;
      failed += response.failureCount;
      response.responses.forEach((resp, idx) => {
        if (!resp.success && INVALID_FCM_CODES.has(resp.error?.code)) {
          const entry = uniqueMap.get(chunk[idx]);
          if (entry?.collection && entry?.docId) {
            stale.push(entry);
          }
        }
      });
    } catch (error) {
      console.error("Error sending FCM multicast:", error);
      failed += chunk.length;
    }
  }

  if (stale.length > 0) {
    const db = admin.firestore();
    const batch = db.batch();
    for (const item of stale.slice(0, 400)) {
      batch.set(
        db.collection(item.collection).doc(item.docId),
        { fcmToken: admin.firestore.FieldValue.delete() },
        { merge: true },
      );
    }
    await batch.commit().catch((err) => console.error("Stale token cleanup error:", err));
  }

  return { sent, failed };
}

async function notifyPendingRide(rideId, ride) {
  if (!ride || ride.status !== "pending") return null;

  const tokenEntries = [];
  const isCompatible = (profile) => profile.status === "approved"
    && Array.isArray(profile.vehicleCategories)
    && profile.vehicleCategories.includes(ride.vehicleType);

  const db = admin.firestore();
  if (ride.targetDriverId) {
    const driverDoc = await db.collection("drivers").doc(ride.targetDriverId).get();
    if (driverDoc.exists && isCompatible(driverDoc.data()) && driverDoc.data().fcmToken) {
      tokenEntries.push({
        collection: "drivers",
        docId: driverDoc.id,
        token: driverDoc.data().fcmToken,
      });
    }
  } else {
    const onlineDrivers = await db.collection("driver_locations").get();
    for (const locDoc of onlineDrivers.docs) {
      if (!isRecentLocation(locDoc.data())) continue;
      const driverId = locDoc.data().driverId || locDoc.id;
      const driverDoc = await db.collection("drivers").doc(driverId).get();
      if (driverDoc.exists && isCompatible(driverDoc.data()) && driverDoc.data().fcmToken) {
        tokenEntries.push({
          collection: "drivers",
          docId: driverDoc.id,
          token: driverDoc.data().fcmToken,
        });
      }
    }
  }

  if (tokenEntries.length === 0) {
    console.log("No valid FCM tokens found for ride", rideId);
    return null;
  }

  const pickup = ride.pickup?.address || ride.pickupAddress || "Départ";
  const dest = ride.destination?.address || ride.dropoff?.address || ride.destinationAddress || "Arrivée";
  const priceText = Number.isFinite(Number(ride.price)) ? ` · ${Number(ride.price).toFixed(2)} €` : "";

  await sendFcmNotification({
    tokenEntries,
    title: "Nouvelle course disponible !",
    body: `${pickup} ➔ ${dest}${priceText}`,
    data: { type: "new_ride", rideId },
  });

  return null;
}

// Keep the existing creation trigger when updating the deployed function.
exports.sendRideNotification = onDocumentCreated("rides/{rideId}", async (event) => {
  return notifyPendingRide(event.params.rideId, event.data?.data());
});

exports.sendRideNotificationOnActivation = onDocumentUpdated("rides/{rideId}", async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!after || before?.status === "pending" || after.status !== "pending") return null;
  return notifyPendingRide(event.params.rideId, after);
});

exports.notifyRideStatusChange = onDocumentUpdated("rides/{rideId}", async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after) return null;

  const db = admin.firestore();
  const rideId = event.params.rideId;

  // Notify client when a scheduled ride is accepted by a driver.
  if (before.acceptedByDriverId !== after.acceptedByDriverId && after.acceptedByDriverId && after.clientId && after.status === "scheduled") {
    const clientSnap = await db.collection("users").doc(after.clientId).get();
    if (clientSnap.exists && clientSnap.data()?.fcmToken) {
      await sendFcmNotification({
        tokenEntries: [{ collection: "users", docId: after.clientId, token: clientSnap.data().fcmToken }],
        title: "Chauffeur confirmé !",
        body: `${after.acceptedByDriverName || "Votre chauffeur"} a confirmé votre réservation.`,
        data: { type: "scheduled_accepted", rideId },
      });
    }
    return null;
  }

  if (before.status === after.status || !after.clientId) return null;

  let title = "";
  let body = "";
  let type = "";

  if (after.status === "accepted" && before.status !== "accepted") {
    title = "Chauffeur trouvé !";
    body = `${after.driverName || "Votre chauffeur"} est en route vers votre point de départ.`;
    type = "ride_accepted";
  } else if (after.status === "arrived") {
    title = "Votre chauffeur est arrivé";
    body = `${after.driverName || "Votre chauffeur"} vous attend au point de prise en charge.`;
    type = "driver_arrived";
  } else if (after.status === "completed") {
    const price = Number(after.finalPrice ?? after.price);
    const amountStr = Number.isFinite(price) ? ` (${price.toFixed(2)} €)` : "";
    title = "Course terminée";
    body = `Merci d'avoir voyagé avec GMH VTC${amountStr}. N'oubliez pas de noter votre chauffeur !`;
    type = "ride_completed";
  } else if (after.status === "cancelled" && after.cancelledBy !== "client") {
    title = "Course annulée";
    body = after.cancelReason
      ? `Votre course a été annulée : ${after.cancelReason}`
      : "Votre course a été annulée. Vous pouvez en commander une nouvelle.";
    type = "ride_cancelled";
  } else {
    return null;
  }

  const clientSnap = await db.collection("users").doc(after.clientId).get();
  if (!clientSnap.exists) return null;

  if (clientSnap.data()?.fcmToken) {
    await sendFcmNotification({
      tokenEntries: [{ collection: "users", docId: after.clientId, token: clientSnap.data().fcmToken }],
      title,
      body,
      data: { type, rideId },
    });
  }
  return null;
});

exports.notifyDriverStatusChange = onDocumentUpdated("drivers/{driverId}", async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after || before.status === after.status) return null;
  if (!after.fcmToken) return null;

  let title = "";
  let body = "";
  if (after.status === "approved") {
    title = "Compte chauffeur validé !";
    body = "Félicitations ! Votre dossier GMH VTC est approuvé. Vous pouvez passer en ligne.";
  } else if (after.status === "suspended") {
    title = "Compte chauffeur suspendu";
    body = "Votre compte a été suspendu. Contactez le support GMH VTC pour plus d'informations.";
  } else {
    return null;
  }

  await sendFcmNotification({
    tokenEntries: [{ collection: "drivers", docId: event.params.driverId, token: after.fcmToken }],
    title,
    body,
    data: { type: "driver_status", status: after.status },
  });
  return null;
});

exports.notifyRideChatMessage = onDocumentCreated("rides/{rideId}/messages/{messageId}", async (event) => {
  const msg = event.data?.data();
  if (!msg || !msg.text) return null;
  const rideId = event.params.rideId;
  const db = admin.firestore();
  const rideSnap = await db.collection("rides").doc(rideId).get();
  if (!rideSnap.exists) return null;
  const ride = rideSnap.data();

  const isFromClient = msg.senderRole === "client";
  const recipientCollection = isFromClient ? "drivers" : "users";
  const recipientId = isFromClient ? (ride.driverId || ride.acceptedByDriverId) : ride.clientId;
  if (!recipientId) return null;

  const recipientSnap = await db.collection(recipientCollection).doc(recipientId).get();
  if (!recipientSnap.exists || !recipientSnap.data()?.fcmToken) return null;

  const preview = String(msg.text).trim().slice(0, 140);
  await sendFcmNotification({
    tokenEntries: [{ collection: recipientCollection, docId: recipientId, token: recipientSnap.data().fcmToken }],
    title: msg.senderName ? `Message de ${msg.senderName}` : "Nouveau message GMH VTC",
    body: preview,
    data: { type: "chat_message", rideId },
  });
  return null;
});

// --- STRIPE FUNCTIONS ---

// --- DEVIS COTE SERVEUR ---
// Le client envoie uniquement coordonnées + véhicule (+ promo). Le serveur calcule
// l'itinéraire, le prix et la promo, puis écrit rideQuotes/{id}. Le montant Stripe
// et le prix stockés proviennent de ce devis : un client ne peut plus inventer un prix.
exports.getRideRoute = onCall({}, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Connexion requise.');
  try {
    return await routeGeometry(request.data?.points);
  } catch (error) {
    throw new HttpsError(error.code === 'invalid-argument' || error.code === 'invalid_argument'
      ? 'invalid-argument' : 'failed-precondition', error.message);
  }
});

exports.createRideQuote = onCall({}, async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }
  try {
    return await buildQuote({ db: admin.firestore(), uid: request.auth.uid, input: request.data || {} });
  } catch (error) {
    const map = {
      invalid_argument: 'invalid-argument',
      route_unavailable: 'failed-precondition',
      not_found: 'not-found',
      'permission-denied': 'permission-denied',
      permission_denied: 'permission-denied',
      failed_precondition: 'failed-precondition',
    };
    const code = map[error.code];
    if (code) throw new HttpsError(code, error.message);
    console.error('createRideQuote:', error);
    throw new HttpsError('internal', 'Impossible de calculer le devis.');
  }
});

exports.createPaymentIntent = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  const data = request.data;
  const auth = request.auth;

  if (!auth) {
    throw new HttpsError(
      'unauthenticated',
      'The function must be called while authenticated.'
    );
  }

  let quote;
  try {
    quote = await requireQuote(admin.firestore(), data.quoteId, auth.uid);
  } catch (error) {
    const code = {
      'invalid-argument': 'invalid-argument',
      'not-found': 'not-found',
      'permission-denied': 'permission-denied',
      'failed-precondition': 'failed-precondition',
    }[error.code];
    if (code) throw new HttpsError(code, error.message);
    throw error;
  }

  if (quote.vehicleId === 'group') {
    throw new HttpsError('failed-precondition', 'Les courses Groupe sont disponibles uniquement en espèces.');
  }
  const amount = quote.priceCents;
  const currency = 'eur';
  const customerId = auth.uid;

  try {
    const stripe = getStripe();
    const customer = await getOrCreateStripeCustomer(stripe, auth.uid, auth.token.email);
    const paymentIntent = await stripe.paymentIntents.create({
      customer: customer.id,
      amount: amount,
      currency: currency,
      capture_method: 'manual',
      automatic_payment_methods: { enabled: true },
      metadata: { userId: customerId },
    });
    const ephemeralKey = await stripe.ephemeralKeys.create(
      { customer: customer.id }, { api_version: '2023-10-16' },
    );

    return {
      clientSecret: paymentIntent.client_secret,
      paymentIntentId: paymentIntent.id,
      customer: customer.id,
      ephemeralKey: ephemeralKey.secret,
      amount,
      quoteId: quote.quoteId,
    };
  } catch (error) {
    console.error("Stripe error:", error);
    throw new HttpsError('internal', error.message);
  }
});

const ALLOWED_WEB_RETURN_BASES = [
  'https://gmh-vtc-498613.web.app/client/',
  'https://gmh-vtc-498613.firebaseapp.com/client/',
];

function resolveWebReturnBase(rawUrl) {
  if (typeof rawUrl === 'string') {
    const clean = rawUrl.split('?')[0].split('#')[0];
    if (ALLOWED_WEB_RETURN_BASES.some((prefix) => clean.startsWith(prefix))) {
      return clean.endsWith('/') ? clean : `${clean}/`;
    }
    if (clean.startsWith('http://localhost:') && clean.includes('/client/')) {
      return clean.endsWith('/') ? clean : `${clean}/`;
    }
  }
  return 'https://gmh-vtc-498613.web.app/client/';
}

exports.createWebCheckoutSession = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }

  let quote;
  try {
    quote = await requireQuote(admin.firestore(), request.data?.quoteId, auth.uid);
  } catch (error) {
    const code = {
      'invalid-argument': 'invalid-argument',
      'not-found': 'not-found',
      'permission-denied': 'permission-denied',
      'failed-precondition': 'failed-precondition',
    }[error.code];
    if (code) throw new HttpsError(code, error.message);
    throw error;
  }

  if (quote.vehicleId === 'group') {
    throw new HttpsError('failed-precondition', 'Les courses Groupe sont disponibles uniquement en espèces.');
  }
  const amount = quote.priceCents;
  const currency = 'eur';
  const description = `Course GMH VTC — ${quote.vehicleName}`;

  try {
    const stripe = getStripe();
    const customer = await getOrCreateStripeCustomer(stripe, auth.uid, auth.token.email);
    const returnBase = resolveWebReturnBase(request.data?.returnUrl);

    // 1. Enregistrer la tentative AVANT de remettre le lien au client.
    const attemptRef = admin.firestore().collection('checkoutAttempts').doc();
    await attemptRef.set({
      userId: auth.uid,
      quoteId: quote.quoteId,
      amountCents: amount,
      status: 'pending',
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      sessionId: null,
      paymentIntentId: null,
    }, { merge: true });

    let session;
    try {
      session = await stripe.checkout.sessions.create({
      mode: 'payment',
      customer: customer.id,
      line_items: [
        {
          price_data: {
            currency,
            unit_amount: amount,
            product_data: {
              name: 'Course GMH VTC',
              description,
            },
          },
          quantity: 1,
        },
      ],
      payment_intent_data: {
        capture_method: 'manual',
        metadata: { userId: auth.uid, quoteId: quote.quoteId, source: 'web_checkout' },
      },
      metadata: { userId: auth.uid, quoteId: quote.quoteId, source: 'web_checkout' },
      success_url: `${returnBase}?checkout=success&session_id={CHECKOUT_SESSION_ID}`,
      cancel_url: `${returnBase}?checkout=cancel`,
    });
    } catch (error) {
      await attemptRef.update({
        status: 'aborted',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }).catch(() => {});
      throw error;
    }

    // 2. Ratifier la tentative avec les ids fournis par Stripe.
    await attemptRef.set({
      sessionId: session.id,
      paymentIntentId: typeof session.payment_intent === 'string'
        ? session.payment_intent
        : session.payment_intent?.id || null,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });

    return {
      url: session.url,
      sessionId: session.id,
    };
  } catch (error) {
    console.error('Stripe Checkout error:', error);
    throw new HttpsError('internal', error.message);
  }
});

exports.releaseWebCheckoutPayment = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }
  return releaseCheckout({
    db: admin.firestore(),
    stripe: getStripe(),
    sessionId: request.data?.sessionId,
    userId: request.auth.uid,
  });
});

// Filet de sécurité : libère les paiements dont la course n'a jamais été
// créée (app fermée, erreur réseau, échec d'écriture).
exports.releaseOrphanCheckoutAttempts = onSchedule('every 10 minutes', async () => {
  const db = admin.firestore();
  const cutoff = new Date(Date.now() - 30 * 60 * 1000);
  const snap = await db.collection('checkoutAttempts')
    .where('status', '==', 'pending')
    .where('updatedAt', '<', cutoff)
    .limit(100).get();
  if (snap.empty) return;

  const stripe = getStripe();
  for (const doc of snap.docs) {
    const attempt = doc.data();
    try {
      if (!attempt.sessionId) {
        await doc.ref.update({
          status: 'review',
          lastError: 'missing_session_id',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        continue;
      }

      const linkedByPi = attempt.paymentIntentId
        ? await db.collection('rides')
            .where('paymentIntentId', '==', attempt.paymentIntentId)
            .limit(1).get()
        : null;
      if (linkedByPi && !linkedByPi.empty) {
        await doc.ref.update({
          status: 'linked',
          rideId: linkedByPi.docs[0].id,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        continue;
      }

      const linkedByQuote = attempt.quoteId
        ? await db.collection('rides')
            .where('quoteId', '==', attempt.quoteId)
            .where('status', '!=', 'cancelled')
            .limit(1).get()
        : null;
      if (linkedByQuote && !linkedByQuote.empty) {
        await doc.ref.update({
          status: 'linked',
          rideId: linkedByQuote.docs[0].id,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        continue;
      }

      const result = await releaseCheckout({
        db, stripe,
        sessionId: attempt.sessionId,
        userId: attempt.userId,
        quoteId: attempt.quoteId || null,
      });

      if (result.action === 'none') {
        // État ambigu (processing, en attente...) : on ne libère pas,
        // on remet pour revue et on réessaiera au prochain tour.
        await doc.ref.update({
          status: 'review',
          lastError: result.status || 'nothing_to_release',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        continue;
      }

      await doc.ref.update({
        status: 'released',
        release: result,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    } catch (error) {
      const attempts = (attempt.attempts || 0) + 1;
      const extra = { attempts, lastError: String(error?.message || error) };
      if (attempts > 5) {
        await doc.ref.update({
          status: 'review',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          ...extra,
        }).catch(() => {});
      } else {
        // On garde en pending pour reprendre au prochain passage (10 min).
        await doc.ref.update({
          status: 'pending',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          ...extra,
        }).catch(() => {});
      }
    }
  }
});

exports.verifyWebCheckoutSession = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }
  const sessionId = request.data?.sessionId;
  if (typeof sessionId !== 'string' || !sessionId.startsWith('cs_')) {
    throw new HttpsError('invalid-argument', 'A valid Checkout sessionId is required.');
  }

  try {
    const stripe = getStripe();
    const session = await stripe.checkout.sessions.retrieve(sessionId, {
      expand: ['payment_intent'],
    });
    if (session.metadata?.userId !== auth.uid) {
      throw new HttpsError('permission-denied', 'This checkout session belongs to another account.');
    }

    const intent = session.payment_intent;
    const paymentIntentId = typeof intent === 'string' ? intent : intent?.id;
    const intentStatus = typeof intent === 'object' && intent ? intent.status : null;
    if (!paymentIntentId || !['requires_capture', 'succeeded'].includes(intentStatus)) {
      return { verified: false, status: intentStatus || session.payment_status };
    }

    const existing = await admin.firestore().collection('rides')
      .where('paymentIntentId', '==', paymentIntentId)
      .limit(1)
      .get();

    return {
      verified: true,
      alreadyUsed: !existing.empty,
      existingRideId: existing.empty ? null : existing.docs[0].id,
      paymentIntentId,
      amount: session.amount_total,
      status: intentStatus,
    };
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error('Verify Checkout error:', error);
    throw new HttpsError('internal', error.message);
  }
});

exports.createSetupIntent = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Authenticated only');
  }
  
  try {
    const stripe = getStripe();
    const customer = await getOrCreateStripeCustomer(stripe, auth.uid, auth.token.email);

    const setupIntent = await stripe.setupIntents.create({
      customer: customer.id,
      payment_method_types: ['card'],
    });

    const ephemeralKey = await stripe.ephemeralKeys.create(
      { customer: customer.id },
      { api_version: '2023-10-16' }
    );

    return {
      setupIntent: setupIntent.client_secret,
      ephemeralKey: ephemeralKey.secret,
      customer: customer.id,
    };
  } catch (error) {
    throw new HttpsError('internal', error.message);
  }
});

exports.createStripeConnectAccount = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Authenticated only');
  }

  try {
    const driverId = auth.uid;
    const driverDoc = await admin.firestore().collection('drivers').doc(driverId).get();
    
    if (!driverDoc.exists) {
      throw new HttpsError('not-found', 'Driver not found');
    }
    
    const driverData = driverDoc.data();
    if (driverData.status !== 'approved') {
      throw new HttpsError('permission-denied', 'Only approved drivers can configure payouts.');
    }
    let accountId = driverData.stripeAccountId;

    if (!accountId) {
      const account = await getStripe().accounts.create({
        type: 'express',
        country: 'FR',
        email: driverData.email,
        capabilities: {
          card_payments: { requested: true },
          transfers: { requested: true },
        },
        business_type: 'individual',
      });
      accountId = account.id;

      await admin.firestore().collection('drivers').doc(driverId).update({
        stripeAccountId: accountId
      });
    }

    const accountLink = await getStripe().accountLinks.create({
      account: accountId,
      refresh_url: 'https://gmh-vtc-498613.web.app/reauth',
      return_url: 'https://gmh-vtc-498613.web.app/return',
      type: 'account_onboarding',
    });

    return {
      url: accountLink.url
    };
  } catch (error) {
    console.error("Stripe Connect error:", error);
    throw new HttpsError('internal', error.message);
  }
});

const escapeHtml = (value) =>
  String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

exports.sendWelcomeEmail = onDocumentCreated({
    document: "users/{userId}",
    secrets: [hostingerEmailPassword],
}, async (event) => {
    const snapshot = event.data;
    if (!snapshot) {
        return;
    }
    const userData = snapshot.data();
    if (userData.role === 'driver' || userData.userType === 'driver' || userData.accountType === 'driver') return;
    const driverSnap = await admin.firestore().collection("drivers").doc(event.params.userId).get();
    if (driverSnap.exists) return;
    const email = userData.email;
    const rawName = String(userData.firstName || userData.name || "Client").trim().slice(0, 100);
    const safeName = escapeHtml(rawName || "Client");
    
    if (!email) {
        console.log("No email found for user", event.params.userId);
        return;
    }

    const mailOptions = {
        from: { name: 'GMH VTC', address: contactEmail },
        replyTo: contactEmail,
        to: email,
        subject: `Bienvenue chez GMH VTC, ${rawName || "Client"} ! 🎉`,
        html: `
            <div style="font-family: Arial, sans-serif; max-width: 600px; margin: auto; padding: 20px; border: 1px solid #e0e0e0; border-radius: 10px;">
                <h2 style="color: #F59E0B; text-align: center;">Bienvenue chez GMH VTC !</h2>
                <p>Bonjour <strong>${safeName}</strong>,</p>
                <p>Nous sommes ravis de vous compter parmi nos passagers. Votre compte a été créé avec succès.</p>
                <p>Avec l'application GMH VTC, profitez d'une expérience de transport haut de gamme, sécurisée et confortable.</p>
                <div style="text-align: center; margin: 30px 0;">
                    <span style="background-color: #F59E0B; color: #fff; padding: 12px 25px; text-decoration: none; border-radius: 5px; font-weight: bold; display: inline-block;">Ouvrez l'appli pour commander</span>
                </div>
                <p>Si vous avez la moindre question, notre équipe est à votre disposition.</p>
                <p>À très bientôt à bord !</p>
                <p><em>L'équipe GMH VTC</em></p>
            </div>
        `
    };

    try {
        const transporter = createContactMailer();
        await transporter.sendMail(mailOptions);
        console.log("Welcome email sent to:", email);
    } catch (error) {
        console.error("Error sending welcome email:", error);
    }
});

async function notifyAdminsOfRegistration(event, accountType) {
  const snap = event.data;
  if (!snap) return;
  const data = snap.data() || {};
  const db = admin.firestore();
  const name = [data.firstName, data.lastName].filter(Boolean).join(' ').trim() || 'Nom non renseigné';
  const email = String(data.email || '').trim();
  const title = accountType === 'driver' ? 'Nouvelle inscription chauffeur' : 'Nouvelle inscription client';
  const message = `${name}${email ? ` (${email})` : ''} vient de créer un compte.`;
  await db.collection('notifications').doc(`registration_${accountType}_${snap.id}`).set({
    category: 'registration', accountType, userId: snap.id, title, message,
    target: accountType === 'driver' ? 'drivers' : 'clients', status: 'new',
    timestamp: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
  try {
    const transporter = createContactMailer();
    await transporter.sendMail({
      from: { name: 'GMH VTC', address: contactEmail },
      to: contactEmail,
      replyTo: contactEmail,
      subject: title,
      text: `${message}\nID du compte : ${snap.id}`,
    });
  } catch (error) {
    console.error(`Admin registration email failed (${accountType}/${snap.id}):`, error);
  }
}

exports.notifyAdminNewDriver = onDocumentCreated({
  document: 'drivers/{driverId}', secrets: [hostingerEmailPassword],
}, (event) => notifyAdminsOfRegistration(event, 'driver'));

exports.notifyAdminNewClient = onDocumentCreated({
  document: 'users/{userId}', secrets: [hostingerEmailPassword],
}, async (event) => {
  if (!event.data) return;
  const driver = await admin.firestore().collection('drivers').doc(event.params.userId).get();
  if (driver.exists) return;
  return notifyAdminsOfRegistration(event, 'client');
});

async function getSupportContact(userId, role) {
  if (typeof userId !== 'string' || !userId || userId.includes('/')) return {};
  const [authResult, profileResult] = await Promise.allSettled([
    admin.auth().getUser(userId),
    admin.firestore().collection(role === 'Chauffeur' ? 'drivers' : 'users').doc(userId).get(),
  ]);
  const authUser = authResult.status === 'fulfilled' ? authResult.value : null;
  const profile = profileResult.status === 'fulfilled' ? profileResult.value.data() || {} : {};
  const name = [profile.firstName, profile.lastName].filter(Boolean).join(' ').trim()
    || authUser?.displayName || profile.name || '';
  const candidateEmail = String(authUser?.email || profile.email || '').trim();
  const email = /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(candidateEmail) ? candidateEmail : '';
  return { name, email };
}

async function notifyContactOfSupportRequest(event, source, replyMessage) {
  const snap = event.data;
  if (!snap) return;
  const data = snap.data() || {};
  const role = (data.userType || data.userRole) === 'driver' ? 'Chauffeur' : 'Client';
  const contact = await getSupportContact(data.userId, role);
  const name = contact.name || data.userName || 'Non renseigné';
  const email = contact.email || 'Non renseigné';
  const subject = String(data.subject || data.category || 'Signalement de course')
    .replace(/[\r\n]+/g, ' ').slice(0, 150);
  const message = String(replyMessage || data.message || data.description || '').slice(0, 10000);
  const details = [
    `Type : ${role}`,
    `Nom : ${name}`,
    `E-mail : ${email}`,
    `Demande : ${snap.id}`,
    data.userId ? `Compte : ${data.userId}` : '',
    data.rideId ? `Course : ${data.rideId}` : '',
    '',
    message,
  ].filter((line) => line !== undefined);
  const transporter = createContactMailer();
  await transporter.sendMail({
    from: { name: 'GMH VTC', address: contactEmail },
    to: contactEmail,
    replyTo: contact.email || contactEmail,
    subject: `[GMH VTC] ${role} — ${subject}`,
    text: [...details, '', `Source : ${source}`].join('\n'),
  });
}

exports.notifyContactNewSupport = onDocumentCreated({
  document: 'support/{ticketId}', secrets: [hostingerEmailPassword],
}, (event) => notifyContactOfSupportRequest(event, 'support'));

exports.notifyContactRideReport = onDocumentCreated({
  document: 'support_tickets/{ticketId}', secrets: [hostingerEmailPassword],
}, (event) => notifyContactOfSupportRequest(event, 'support_tickets'));

async function notifyContactOfSupportReply(event, source) {
  const before = event.data?.before.data()?.replies;
  const after = event.data?.after.data()?.replies;
  if (!Array.isArray(after)) return;
  const added = after.slice(Array.isArray(before) ? before.length : 0)
    .filter((reply) => reply?.sender === 'user' && reply.message);
  if (!added.length) return;
  await notifyContactOfSupportRequest(
    { data: event.data.after }, source, added.map((reply) => reply.message).join('\n\n'),
  );
}

exports.notifyContactSupportReply = onDocumentUpdated({
  document: 'support/{ticketId}', secrets: [hostingerEmailPassword],
}, (event) => notifyContactOfSupportReply(event, 'support'));

exports.notifyContactRideReportReply = onDocumentUpdated({
  document: 'support_tickets/{ticketId}', secrets: [hostingerEmailPassword],
}, (event) => notifyContactOfSupportReply(event, 'support_tickets'));

async function sendSupportAcknowledgement(event) {
  const snap = event.data;
  if (!snap) return;
  const data = snap.data() || {};
  const role = (data.userType || data.userRole) === 'driver' ? 'Chauffeur' : 'Client';
  const contact = await getSupportContact(data.userId, role);
  if (!contact.email) {
    console.warn('Accusé impossible sans adresse e-mail', snap.id);
    return;
  }

  const db = admin.firestore();
  const claimed = await db.runTransaction(async (transaction) => {
    const current = await transaction.get(snap.ref);
    if (!current.exists) return false;
    const state = current.data() || {};
    if (state.ackEmailStatus === 'sent') return false;
    const started = state.ackEmailStartedAt?.toMillis?.() || 0;
    if (state.ackEmailStatus === 'sending' && Date.now() - started < 300000) {
      throw new Error('Accusé déjà en cours d’envoi');
    }
    transaction.update(snap.ref, {
      ackEmailStatus: 'sending',
      ackEmailStartedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return true;
  });
  if (!claimed) return;

  try {
    await createContactMailer().sendMail({
      from: { name: 'GMH VTC', address: contactEmail },
      to: contact.email,
      replyTo: contactEmail,
      subject: `GMH VTC — Demande reçue · ${snap.id}`,
      text: [
        'Bonjour,',
        '',
        'Nous avons bien reçu votre demande. Notre équipe va l’examiner et vous répondra dans les plus brefs délais.',
        '',
        `Référence de votre demande : ${snap.id}`,
        '',
        'Merci de votre confiance.',
        'L’équipe GMH VTC',
      ].join('\n'),
    });
  } catch (error) {
    await snap.ref.update({ ackEmailStatus: 'failed' });
    throw error;
  }
  await snap.ref.update({
    ackEmailStatus: 'sent',
    ackEmailSentAt: admin.firestore.FieldValue.serverTimestamp(),
  });
}

exports.sendSupportAcknowledgement = onDocumentCreated({
  document: 'support/{ticketId}', secrets: [hostingerEmailPassword],
}, sendSupportAcknowledgement);

exports.sendRideReportAcknowledgement = onDocumentCreated({
  document: 'support_tickets/{ticketId}', secrets: [hostingerEmailPassword],
}, sendSupportAcknowledgement);

const ALLOWED_ADMIN_EMAILS = [
  'admin@gmhvtc.com',
  'admin@gmhvtc.fr',
  'hakim@gmhvtc.com',
  'admin@gmhmotors.fr',
  'admin@gmh.fr',
  'contact@gmhmotors.fr',
];

async function isAuthorizedAdmin(auth, db) {
  if (!auth) return false;
  const email = typeof auth.token?.email === 'string' ? auth.token.email.toLowerCase() : '';
  if (auth.token?.email_verified === true && ALLOWED_ADMIN_EMAILS.includes(email)) {
    return true;
  }
  const adminDoc = await db.collection('admins').doc(auth.uid).get();
  return adminDoc.exists && adminDoc.data()?.role === 'admin';
}

// --- REFUND PAYMENT (pour annulation de course) ---
exports.refundPaymentIntent = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Must be authenticated.');
  }
  if (!(await isAuthorizedAdmin(request.auth, admin.firestore()))) {
    throw new HttpsError('permission-denied', 'Only an administrator can issue refunds.');
  }

  const paymentIntentId = request.data.paymentIntentId;
  if (!paymentIntentId) {
    throw new HttpsError('invalid-argument', 'paymentIntentId is required.');
  }

  try {
    const refund = await getStripe().refunds.create({
      payment_intent: paymentIntentId,
    });
    console.log("Refund created:", refund.id, "for PI:", paymentIntentId);
    return { refundId: refund.id, status: refund.status };
  } catch (error) {
    console.error("Refund error:", error);
    throw new HttpsError('internal', error.message);
  }
});

exports.cancelUnattachedPaymentIntent = onCall({ secrets: [stripeSecretKey] }, async request => {
  const paymentIntentId = request.data?.paymentIntentId;
  if (!request.auth || typeof paymentIntentId !== 'string' || !paymentIntentId) {
    throw new HttpsError('invalid-argument', 'A signed-in user and paymentIntentId are required.');
  }
  const stripe = getStripe();
  const intent = await stripe.paymentIntents.retrieve(paymentIntentId);
  if (intent.metadata?.userId !== request.auth.uid) {
    throw new HttpsError('permission-denied', 'This payment does not belong to this account.');
  }
  if (['requires_payment_method', 'requires_confirmation', 'requires_capture'].includes(intent.status)) {
    await stripe.paymentIntents.cancel(intent.id, {}, {
      idempotencyKey: `cancel-unattached-${intent.id}`,
    });
  }
  return { status: 'cancelled' };
});

// Payment settlement is shared by the completion event and the retry action.
const { settleRide, paymentDetails } = require('./settleRide');
const settlementOptions = rideId => ({
  db: admin.firestore(), stripe: getStripe(), rideId,
  timestamp: () => admin.firestore.FieldValue.serverTimestamp(),
});

exports.settleCompletedRide = onDocumentUpdated({
  document: 'rides/{rideId}', secrets: [stripeSecretKey], retry: true,
}, async event => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!after || after.status !== 'completed') return;
  const completed = before?.status !== 'completed';
  const confirmed = after.balancePaymentConfirmedAt?.toMillis?.() !==
    before?.balancePaymentConfirmedAt?.toMillis?.();
  if (!completed && !confirmed) return;
  try {
    await settleRide(settlementOptions(event.params.rideId));
  } catch (error) {
    console.error('Ride settlement failed', event.params.rideId, error);
    await event.data.after.ref.update({
      paymentSettlement: { status: 'retry_needed', updatedAt: admin.firestore.FieldValue.serverTimestamp() },
    });
    throw error;
  }
});

exports.cancelRidePayment = onDocumentUpdated({
  document: 'rides/{rideId}', secrets: [stripeSecretKey], retry: true,
}, async event => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!after || after.status !== 'cancelled' || before?.status === 'cancelled' ||
      !after.paymentIntentId || after.paymentMethod === 'Espèces') return;
  const stripe = getStripe();
  const intent = await stripe.paymentIntents.retrieve(after.paymentIntentId);
  if (intent.metadata?.userId && intent.metadata.userId !== after.clientId) {
    throw new HttpsError('failed-precondition', 'Payment owner does not match the ride client.');
  }

  const feeEuros = Number(after.cancellationFee ?? 0);
  const shouldChargeFee = after.cancelledBy === 'driver' && Number.isFinite(feeEuros) && feeEuros > 0;
  const feeCents = shouldChargeFee ? Math.round(feeEuros * 100) : 0;

  if (shouldChargeFee && feeCents > 0) {
    if (intent.status === 'requires_capture') {
      const amountToCapture = Math.min(intent.amount_capturable, feeCents);
      if (amountToCapture > 0) {
        await stripe.paymentIntents.capture(intent.id, { amount_to_capture: amountToCapture }, {
          idempotencyKey: `cancel-fee-capture-${event.params.rideId}-${amountToCapture}`,
        });
        await event.data.after.ref.update({
          paymentSettlement: {
            status: 'cancellation_fee_captured',
            feeCents: amountToCapture,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
        });
        return;
      }
    } else if (intent.status === 'succeeded') {
      const refundAmount = Math.max(0, intent.amount_received - feeCents);
      if (refundAmount > 0) {
        await stripe.refunds.create({ payment_intent: intent.id, amount: refundAmount }, {
          idempotencyKey: `cancel-fee-refund-${event.params.rideId}-${refundAmount}`,
        });
      }
      await event.data.after.ref.update({
        paymentSettlement: {
          status: 'cancellation_fee_captured',
          feeCents: Math.min(intent.amount_received, feeCents),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
      });
      return;
    }
  }

  if (intent.status === 'requires_capture' || intent.status === 'requires_confirmation') {
    await stripe.paymentIntents.cancel(intent.id, {}, {
      idempotencyKey: `cancel-ride-${event.params.rideId}`,
    });
  } else if (intent.status === 'succeeded') {
    await stripe.refunds.create({ payment_intent: intent.id }, {
      idempotencyKey: `refund-cancelled-ride-${event.params.rideId}`,
    });
  }
  await event.data.after.ref.update({
    paymentSettlement: {
      status: 'cancelled',
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
  });
});

// Retry an outstanding transfer through the same settlement path.
exports.transferToDriver = onCall({ secrets: [stripeSecretKey] }, async request => {
  const rideId = request.data?.rideId;
  if (!request.auth || typeof rideId !== 'string' || !rideId) {
    throw new HttpsError('invalid-argument', 'A signed-in driver and rideId are required.');
  }
  const ride = await admin.firestore().collection('rides').doc(rideId).get();
  if (!ride.exists || ride.data().driverId !== request.auth.uid) {
    throw new HttpsError('not-found', 'Ride not found.');
  }
  return settleRide(settlementOptions(rideId));
});

exports.createRideBalancePayment = onCall({ secrets: [stripeSecretKey] }, async request => {
  const rideId = request.data?.rideId;
  if (!request.auth || typeof rideId !== 'string' || !rideId) {
    throw new HttpsError('invalid-argument', 'A signed-in client and rideId are required.');
  }
  const ref = admin.firestore().collection('rides').doc(rideId);
  const snapshot = await ref.get();
  const ride = snapshot.data();
  if (!ride || ride.clientId !== request.auth.uid || ride.status !== 'completed' ||
      !ride.paymentIntentId || ride.groupId || ride.paymentMethod === 'Espèces') {
    throw new HttpsError('failed-precondition', 'This ride cannot be paid here.');
  }
  const stripe = getStripe();
  const base = await paymentDetails(stripe, ride.paymentIntentId);
  if (base.status !== 'succeeded' || base.currency !== 'eur') {
    throw new HttpsError('failed-precondition', 'The initial payment needs review.');
  }
  const remaining = Math.round(Number(ride.finalPrice) * 100) - base.amount;
  if (!Number.isSafeInteger(remaining) || remaining < 1) return { remaining: 0 };
  let intent;
  if (ride.balancePaymentIntentId) {
    intent = await stripe.paymentIntents.retrieve(ride.balancePaymentIntentId);
  } else {
    intent = await stripe.paymentIntents.create({
      amount: remaining, currency: 'eur', automatic_payment_methods: { enabled: true },
      metadata: { rideId, userId: request.auth.uid, purpose: 'ride_balance' },
    }, { idempotencyKey: `ride-balance-${rideId}` });
    await ref.update({ balancePaymentIntentId: intent.id });
  }
  if (intent.amount !== remaining) throw new HttpsError('failed-precondition', 'Balance needs review.');
  return { remaining, clientSecret: intent.status === 'succeeded' ? null : intent.client_secret };
});

exports.confirmRideBalancePayment = onCall({ secrets: [stripeSecretKey] }, async request => {
  const rideId = request.data?.rideId;
  if (!request.auth || typeof rideId !== 'string' || !rideId) {
    throw new HttpsError('invalid-argument', 'A signed-in client and rideId are required.');
  }
  const ref = admin.firestore().collection('rides').doc(rideId);
  const ride = (await ref.get()).data();
  if (!ride || ride.clientId !== request.auth.uid || !ride.balancePaymentIntentId) {
    throw new HttpsError('failed-precondition', 'Balance payment not found.');
  }
  const payment = await paymentDetails(getStripe(), ride.balancePaymentIntentId);
  if (payment.status !== 'succeeded') {
    throw new HttpsError('failed-precondition', 'Payment is not confirmed.');
  }
  await ref.update({ balancePaymentConfirmedAt: admin.firestore.FieldValue.serverTimestamp() });
  return { status: 'confirmed' };
});

// Platform balance and bank payouts are separate from individual ride transfers.
exports.getPlatformPayouts = onCall({ secrets: [stripeSecretKey] }, async request => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign-in required.');
  if (!(await isAuthorizedAdmin(request.auth, admin.firestore()))) {
    throw new HttpsError('permission-denied', 'Administrator access required.');
  }
  try {
    const rawKey = (stripeSecretKey.value() || '').trim();
    if (!rawKey) {
      throw new HttpsError('failed-precondition', 'STRIPE_SECRET_KEY est vide dans Secret Manager.');
    }
    const stripe = require('stripe')(rawKey);
    const balance = await stripe.balance.retrieve();
    let payoutsList = [];
    try {
      const payouts = await stripe.payouts.list({ limit: 10 });
      payoutsList = payouts.data;
    } catch (payoutErr) {
      console.warn('Stripe payouts.list warning:', payoutErr?.type, payoutErr?.code, payoutErr?.message);
    }
    return {
      live: balance.livemode === true,
      available: balance.available.map(({ amount, currency }) => ({ amount, currency })),
      pending: balance.pending.map(({ amount, currency }) => ({ amount, currency })),
      payouts: payoutsList.map(({ id, amount, currency, status, arrival_date }) => ({
        id, amount, currency, status, arrivalDate: arrival_date,
      })),
    };
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error('getPlatformPayouts error:', error?.type, error?.code, error?.message);
    const detail = error?.type === 'StripeAuthenticationError'
      ? 'Clé Stripe invalide ou expirée (vérifiez STRIPE_SECRET_KEY).'
      : error?.type === 'StripePermissionError'
        ? 'Clé Stripe sans permission de lecture du solde.'
        : (error?.message || 'Erreur lors de la communication avec Stripe.');
    throw new HttpsError('failed-precondition', detail);
  }
});

exports.retryRideSettlement = onCall({ secrets: [stripeSecretKey] }, async request => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign-in required.');
  if (!(await isAuthorizedAdmin(request.auth, admin.firestore()))) {
    throw new HttpsError('permission-denied', 'Administrator access required.');
  }
  const rideId = request.data?.rideId;
  if (typeof rideId !== 'string' || !rideId) {
    throw new HttpsError('invalid-argument', 'A rideId is required.');
  }
  return settleRide(settlementOptions(rideId));
});

// Record a cash commission received outside Stripe after manual confirmation.
exports.recordCashCommission = onCall(async request => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign-in required.');
  const db = admin.firestore();
  if (!(await isAuthorizedAdmin(request.auth, db))) {
    throw new HttpsError('permission-denied', 'Administrator access required.');
  }
  const { rideId, reference } = request.data || {};
  if (typeof rideId !== 'string' || !rideId || typeof reference !== 'string' ||
      !reference.trim() || reference.length > 200) {
    throw new HttpsError('invalid-argument', 'A ride and receipt reference are required.');
  }
  return db.runTransaction(async transaction => {
    const ref = db.collection('rides').doc(rideId);
    const snapshot = await transaction.get(ref);
    const ride = snapshot.data();
    if (!ride || ride.paymentMethod !== 'Espèces' || ride.paymentSettlement?.status !== 'cash_commission_due') {
      throw new HttpsError('failed-precondition', 'No cash commission is due.');
    }
    transaction.update(ref, {
      paymentSettlement: {
        ...ride.paymentSettlement, status: 'cash_recorded', reference: reference.trim(),
        receivedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
    });
    return { status: 'cash_recorded' };
  });
});

// Activate due reservations on the server. Client apps must not be able to
// rewrite every scheduled ride in the database.
exports.activateScheduledRides = onSchedule("every 1 minutes", async () => {
  const db = admin.firestore();
  const now = admin.firestore.Timestamp.now();
  const scheduled = await db.collection("rides")
    .where("status", "==", "scheduled")
    .where("scheduledAt", "<=", now)
    .get();

  const onlineSnapshot = await db.collection("driver_locations").get();
  const onlineDrivers = onlineSnapshot.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
  let batch = db.batch();
  let pendingWrites = 0;

  for (const rideDoc of scheduled.docs) {
    const ride = rideDoc.data();
    const acceptedDriverId = ride.acceptedByDriverId || null;
    let targetDriverId = acceptedDriverId;
    let proposedDrivers = acceptedDriverId ? [acceptedDriverId] : [];

    if (!acceptedDriverId && ride.pickup?.lat != null && ride.pickup?.lng != null) {
      const pickupLat = Number(ride.pickup.lat);
      const pickupLng = Number(ride.pickup.lng);
      const eligibleProfiles = await Promise.all(onlineDrivers.map(async (driver) => {
        if (!isRecentLocation(driver)) return { driver, profile: null };
        const driverId = driver.driverId || driver.id;
        const profileDoc = await db.collection("drivers").doc(driverId).get();
        return { driver, profile: profileDoc.exists ? profileDoc.data() : null };
      }));
      const nearby = eligibleProfiles
        .filter(({ driver, profile }) => profile
          && profile.status === "approved"
          && Array.isArray(profile.vehicleCategories)
          && profile.vehicleCategories.includes(ride.vehicleType)
          && Number.isFinite(Number(driver.latitude))
          && Number.isFinite(Number(driver.longitude)))
        .map(({ driver }) => driver)
        .sort((a, b) => {
          const distance = (driver) =>
            (Number(driver.latitude) - pickupLat) ** 2 +
            (Number(driver.longitude) - pickupLng) ** 2;
          return distance(a) - distance(b);
        });
      proposedDrivers = nearby.map((driver) => driver.driverId).filter(Boolean);
      targetDriverId = proposedDrivers[0] || null;
    }

    batch.update(rideDoc.ref, {
      status: "pending",
      createdAt: now,
      activatedAt: now,
      proposedDrivers,
      targetDriverId,
      declinedDrivers: [],
    });
    pendingWrites++;

    if (pendingWrites === 450) {
      await batch.commit();
      batch = db.batch();
      pendingWrites = 0;
    }
  }

  if (pendingWrites > 0) await batch.commit();

  const stalePending = await db.collection("rides")
    .where("status", "==", "pending")
    .where("activatedAt", "<=", admin.firestore.Timestamp.fromDate(
      new Date(Date.now() - 5 * 60 * 1000),
    ))
    .get();

  batch = db.batch();
  pendingWrites = 0;
  for (const rideDoc of stalePending.docs) {
    if (rideDoc.data().driverId == null) {
      batch.update(rideDoc.ref, {
        targetDriverId: admin.firestore.FieldValue.delete(),
        activatedAt: admin.firestore.FieldValue.delete(),
      });
      pendingWrites++;
      if (pendingWrites === 450) {
        await batch.commit();
        batch = db.batch();
        pendingWrites = 0;
      }
    }
  }
  if (pendingWrites > 0) await batch.commit();
});

exports.completeDriverRide = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }

  const { rideId, waitTimeSeconds = 0 } = request.data || {};
  if (typeof rideId !== "string" || !rideId ||
      !Number.isInteger(waitTimeSeconds) || waitTimeSeconds < 0 || waitTimeSeconds > 86400) {
    throw new HttpsError("invalid-argument", "Invalid ride completion data.");
  }

  const db = admin.firestore();
  const rideRef = db.collection("rides").doc(rideId);
  const result = await db.runTransaction(async (transaction) => {
    const rideSnapshot = await transaction.get(rideRef);
    if (!rideSnapshot.exists) {
      throw new HttpsError("not-found", "Ride not found.");
    }

    const ride = rideSnapshot.data();
    if (ride.driverId !== request.auth.uid) {
      throw new HttpsError("permission-denied", "This ride belongs to another driver.");
    }
    if (ride.status === "completed") {
      return {
        finalPrice: ride.finalPrice,
        driverPayout: ride.driverPayout,
        alreadyCompleted: true,
      };
    }
    if (ride.status !== "in_progress") {
      throw new HttpsError("failed-precondition", "Only an active ride can be completed.");
    }

    const basePrice = Number(ride.price);
    if (!Number.isFinite(basePrice) || basePrice < 0 || basePrice > 10000) {
      throw new HttpsError("failed-precondition", "The ride price is invalid.");
    }

    let commissionRate = 0.20;
    let freeWaitMinutes = 2;
    let waitFeePerMinute = 0.50;
    const pricingSnapshot = await transaction.get(db.collection("config").doc("pricing"));
    if (pricingSnapshot.exists) {
      const pricing = pricingSnapshot.data();
      const configuredRate = Number(pricing.commission ?? 20) / 100;
      if (Number.isFinite(configuredRate) && configuredRate >= 0 && configuredRate <= 1) {
        commissionRate = configuredRate;
      }
      const configuredFreeWait = Number(pricing.freeWaitMinutes);
      if (Number.isFinite(configuredFreeWait) && configuredFreeWait >= 0 && configuredFreeWait <= 60) {
        freeWaitMinutes = configuredFreeWait;
      }
      const configuredWaitFee = Number(pricing.waitFeePerMinute);
      if (Number.isFinite(configuredWaitFee) && configuredWaitFee >= 0 && configuredWaitFee <= 20) {
        waitFeePerMinute = configuredWaitFee;
      }
    }

    const waitFee = Math.max(0, waitTimeSeconds - freeWaitMinutes * 60) / 60 * waitFeePerMinute;
    const finalPrice = Math.round((basePrice + waitFee) * 100) / 100;
    const commissionAmount = Math.round(finalPrice * commissionRate * 100) / 100;
    const driverPayout = Math.round((finalPrice - commissionAmount) * 100) / 100;

    transaction.update(rideRef, {
      status: "completed",
      finalPrice,
      waitTimeSeconds,
      commissionRate,
      commissionAmount,
      driverPayout,
      completedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return { finalPrice, driverPayout, alreadyCompleted: false };
  });

  return result;
});

exports.validatePromoCode = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError('unauthenticated', 'Authentication is required.');
  }
  const code = String(request.data?.code || '').trim().toUpperCase();
  if (!code || code.length > 64) {
    throw new HttpsError('invalid-argument', 'A valid promo code is required.');
  }
  const snapshot = await admin.firestore().collection('promo_codes')
    .where('code', '==', code).limit(1).get();
  if (snapshot.empty) return { valid: false };
  const doc = snapshot.docs[0];
  const promo = doc.data();
  const expiresAt = promo.expiresAt?.toDate?.();
  const usedBy = Array.isArray(promo.usedBy) ? promo.usedBy : [];
  const maxUses = Number(promo.maxUses ?? -1);
  const usedCount = Number(promo.usedCount ?? 0);
  if (promo.active !== true || (expiresAt && expiresAt < new Date()) ||
      (maxUses > 0 && usedCount >= maxUses) || usedBy.includes(request.auth.uid)) {
    return { valid: false };
  }
  return {
    valid: true,
    id: doc.id,
    code,
    discountPercent: Number(promo.discountPercent ?? 0),
    discountFixed: Number(promo.discountFixed ?? 0),
    description: String(promo.description ?? ''),
  };
});

exports.usePromoCode = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const { promoId } = request.data || {};
  if (typeof promoId !== "string" || !promoId) {
    throw new HttpsError("invalid-argument", "A promo code is required.");
  }

  const promoRef = admin.firestore().collection("promo_codes").doc(promoId);
  return admin.firestore().runTransaction(async (transaction) => {
    const snapshot = await transaction.get(promoRef);
    if (!snapshot.exists) {
      throw new HttpsError("not-found", "Promo code not found.");
    }

    const promo = snapshot.data();
    const expiresAt = promo.expiresAt?.toDate?.();
    const usedBy = Array.isArray(promo.usedBy) ? promo.usedBy : [];
    const maxUses = Number(promo.maxUses ?? -1);
    const usedCount = Number(promo.usedCount ?? 0);

    if (promo.active !== true || (expiresAt && expiresAt < new Date())) {
      throw new HttpsError("failed-precondition", "Promo code is inactive or expired.");
    }
    if (maxUses > 0 && usedCount >= maxUses) {
      throw new HttpsError("resource-exhausted", "Promo code usage limit reached.");
    }
    if (usedBy.includes(request.auth.uid)) {
      throw new HttpsError("already-exists", "This account has already used the promo code.");
    }

    transaction.update(promoRef, {
      usedCount: usedCount + 1,
      usedBy: admin.firestore.FieldValue.arrayUnion(request.auth.uid),
    });
    return { used: true };
  });
});

exports.aggregateRideRatings = onDocumentUpdated("rides/{rideId}", async (event) => {
  const before = event.data.before.data();
  const after = event.data.after.data();
  const db = admin.firestore();

  if (after.clientRating != null && before.clientRating !== after.clientRating && after.driverId) {
    const ratedRides = await db.collection("rides")
      .where("driverId", "==", after.driverId)
      .where("status", "==", "completed")
      .get();
    const values = ratedRides.docs
      .map((doc) => Number(doc.data().clientRating))
      .filter((value) => Number.isFinite(value) && value >= 1 && value <= 5);
    const rating = values.length
      ? Math.round(values.reduce((sum, value) => sum + value, 0) / values.length * 100) / 100
      : 5;
    const profileData = { rating, ratingCount: values.length };
    await Promise.all([
      db.collection("drivers").doc(after.driverId).set(profileData, { merge: true }),
      db.collection("driver_public").doc(after.driverId).set(profileData, { merge: true }),
    ]);
  }

  if (after.driverRating != null && before.driverRating !== after.driverRating && after.clientId) {
    const ratedRides = await db.collection("rides")
      .where("clientId", "==", after.clientId)
      .where("status", "==", "completed")
      .get();
    const values = ratedRides.docs
      .map((doc) => Number(doc.data().driverRating))
      .filter((value) => Number.isFinite(value) && value >= 1 && value <= 5);
    const averageRating = values.length
      ? Math.round(values.reduce((sum, value) => sum + value, 0) / values.length * 100) / 100
      : 5;
    await db.collection("users").doc(after.clientId).set({
      averageRating,
      ratingCount: values.length,
    }, { merge: true });
  }
});

function getParisDateKeyAndStart(now = new Date()) {
  const dateFmt = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Europe/Paris",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });
  const todayKey = dateFmt.format(now); // YYYY-MM-DD in Europe/Paris
  const offsetParts = new Intl.DateTimeFormat("en-US", {
    timeZone: "Europe/Paris",
    timeZoneName: "shortOffset",
    hour: "2-digit",
  }).formatToParts(now);
  const tzPart = offsetParts.find((p) => p.type === "timeZoneName")?.value || "GMT+1";
  const match = tzPart.match(/GMT([+-]\d{1,2})(?::(\d{2}))?/);
  const hours = match ? Number(match[1]) : 1;
  const mins = match && match[2] ? Number(match[2]) : 0;
  const totalOffsetMinutes = hours * 60 + (hours < 0 ? -mins : mins);
  const [y, m, d] = todayKey.split("-").map(Number);
  const startUtcMs = Date.UTC(y, m - 1, d, 0, 0, 0) - totalOffsetMinutes * 60 * 1000;
  return { todayKey, startOfDay: new Date(startUtcMs) };
}

exports.claimDailyQuestBonus = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }

  const uid = request.auth.uid;
  const db = admin.firestore();
  const driverRef = db.collection("drivers").doc(uid);
  const driverSnap = await driverRef.get();
  if (!driverSnap.exists) {
    throw new HttpsError("permission-denied", "Driver profile required.");
  }

  const settingsSnap = await db.collection("settings").doc("global").get();
  const settingsData = settingsSnap.exists ? settingsSnap.data() || {} : {};
  let target = Number(settingsData.dailyQuestTarget ?? 5);
  let bonus = Number(settingsData.dailyQuestBonus ?? 20);
  if (Array.isArray(settingsData.quests)) {
    const activeQuest = settingsData.quests.find((q) => q && q.active === true);
    if (activeQuest) {
      target = Number(activeQuest.target ?? target);
      bonus = Number(activeQuest.bonus ?? bonus);
    }
  }

  if (!Number.isFinite(target) || target <= 0 || !Number.isFinite(bonus) || bonus <= 0) {
    return { awarded: false, reason: "no_active_quest", completedCount: 0, target: 0 };
  }

  const { todayKey, startOfDay } = getParisDateKeyAndStart(new Date());
  const ridesSnap = await db.collection("rides")
    .where("driverId", "==", uid)
    .where("status", "==", "completed")
    .get();

  let completedCount = 0;
  for (const doc of ridesSnap.docs) {
    const ride = doc.data();
    if (ride.vehicleType === "Bonus Quête") continue;
    const rawDate = ride.completedAt ?? ride.createdAt;
    const dt = typeof rawDate?.toDate === "function"
      ? rawDate.toDate()
      : (typeof rawDate === "string" ? new Date(rawDate) : null);
    if (dt && !Number.isNaN(dt.getTime()) && dt >= startOfDay) {
      completedCount++;
    }
  }

  if (completedCount < target) {
    return { awarded: false, reason: "target_not_reached", completedCount, target };
  }

  const userDriverRef = db.collection("users_driver").doc(uid);
  const bonusRideRef = db.collection("rides").doc(`quest_${uid}_${todayKey}`);

  const outcome = await db.runTransaction(async (transaction) => {
    const [udSnap, existingBonusSnap] = await Promise.all([
      transaction.get(userDriverRef),
      transaction.get(bonusRideRef),
    ]);
    if (udSnap.exists && udSnap.data()?.lastQuestPaidDate === todayKey) {
      return { awarded: false, reason: "already_paid", completedCount, target };
    }
    if (existingBonusSnap.exists) {
      transaction.set(userDriverRef, { lastQuestPaidDate: todayKey }, { merge: true });
      return { awarded: false, reason: "already_paid", completedCount, target };
    }

    transaction.set(userDriverRef, { lastQuestPaidDate: todayKey }, { merge: true });
    transaction.set(bonusRideRef, {
      id: bonusRideRef.id,
      driverId: uid,
      status: "completed",
      price: 0,
      finalPrice: 0,
      tipAmount: bonus,
      vehicleType: "Bonus Quête",
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      completedAt: admin.firestore.FieldValue.serverTimestamp(),
      pickup: { address: "Bonus Journalier" },
      dropoff: { address: "Quête Atteinte" },
      destination: { address: "Quête Atteinte" },
      paymentMethod: "Bonus",
    });
    return { awarded: true, bonus, completedCount, target };
  });

  return outcome;
});
