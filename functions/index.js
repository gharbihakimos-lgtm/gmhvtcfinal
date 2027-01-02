const { onCall, onRequest, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentCreated, onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { setGlobalOptions } = require("firebase-functions/v2");
const { defineSecret } = require("firebase-functions/params");
const { createRideQuote: buildQuote, requireQuote, routeGeometry } = require("./quotes");
const { releaseCheckout } = require("./webCheckoutRelease");
const { processStripeWebhookRequest } = require("./stripeWebhook");
const {
  calculateRidePoints,
  applyQuarterlyPoints,
} = require("./loyaltyPoints");
const {
  canReceiveRideOffer: canDispatchReceiveRideOffer,
  getRideAcceptanceMode,
} = require("./driverDispatch");
const admin = require("firebase-admin");
const stripeSecretKey = defineSecret("STRIPE_SECRET_KEY");
const stripeWebhookSecret = defineSecret("STRIPE_WEBHOOK_SECRET");
const stripeConnectWebhookSecret = defineSecret("STRIPE_CONNECT_WEBHOOK_SECRET");
const contactEmail = 'contact@gmhvtc.fr';
const hostingerEmailPassword = defineSecret("HOSTINGER_EMAIL_PASSWORD");
const createContactMailer = () => require("nodemailer").createTransport({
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
    try {
      const stored = await stripe.customers.retrieve(storedId);
      if (!stored.deleted && stored.metadata?.firebaseUID === uid) return stored;
    } catch (err) {
      // Customer may belong to the previous Stripe account; create a new one below.
      if (err?.code !== 'resource_missing') throw err;
    }
  }
  const existing = await stripe.customers.search({
    query: `metadata['firebaseUID']:'${uid}'`, limit: 1,
  });
  const customer = existing.data[0] || await stripe.customers.create({
    email: email || undefined,
    metadata: { firebaseUID: uid },
  }, { idempotencyKey: `firebase-customer-v2-${uid}` });
  await userRef.set({ stripeCustomerId: customer.id }, { merge: true });
  return customer;
}

// Déploiement en europe-west1 pour la proximité
setGlobalOptions({ region: "europe-west1" });

admin.initializeApp();

const isRecentLocation = (location) =>
  typeof location.updatedAt?.toMillis === "function" &&
  Date.now() - location.updatedAt.toMillis() <= 90000;

async function canReceiveRideOffer(db, driverId) {
  const dispatchSnapshot = await db.collection("driver_dispatch").doc(driverId).get();
  if (!dispatchSnapshot.exists) return true;

  const dispatch = dispatchSnapshot.data() || {};
  const activeRideSnapshot = dispatch.activeRideId
    ? await db.collection("rides").doc(dispatch.activeRideId).get()
    : null;
  return canDispatchReceiveRideOffer(
    dispatch,
    activeRideSnapshot?.exists ? activeRideSnapshot.data() : null,
  );
}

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

function formatAddressShort(address, fallback = "") {
  if (!address || typeof address !== "string" || !address.trim()) return fallback;
  const parts = address.split(",").map((p) => p.trim()).filter(Boolean);
  while (parts.length > 0 && parts[parts.length - 1].toLowerCase() === "france") parts.pop();
  if (parts.length === 0) return fallback;
  if (parts.length === 1) return parts[0];
  if (parts.length === 2 && /^\d{5}\s+.+$/.test(parts[1])) return `${parts[0]}, ${parts[1]}`;

  const houseRe = /^\d+[a-zA-Z]?(?:\s*(?:bis|ter|quater))?$/i;
  const streetTypeRe = /^(?:rue|avenue|av\.?|boulevard|bd\.?|place|pl\.?|impasse|all[eé]e|cours|quai|chemin|route|rte\.?|square|sq\.?|passage|mail|voie|ruelle|faubourg|esplanade|promenade|parvis|rond[- ]point|chauss[eé]e|grande[- ]rue|cit[eé]|r[eé]sidence|lotissement|traverse|sentier|villa|cour|venelle|pont|carrefour|rocade|autoroute)\b/i;
  const leadHouseStreetRe = /^\d+[a-zA-Z]?(?:\s*(?:bis|ter|quater))?\s+(?:rue|avenue|av\.?|boulevard|bd\.?|place|pl\.?|impasse|all[eé]e|cours|quai|chemin|route|rte\.?|square|sq\.?|passage|mail|voie|ruelle|faubourg|esplanade|promenade|parvis|rond[- ]point|chauss[eé]e|grande[- ]rue|cit[eé]|r[eé]sidence|lotissement|traverse|sentier|villa|cour|venelle|pont|carrefour|rocade|autoroute)\b/i;

  let zip = "";
  let city = "";
  let zipIndex = -1;
  for (let i = parts.length - 1; i >= 0; i--) {
    if (/^\d{5}$/.test(parts[i])) {
      zip = parts[i];
      zipIndex = i;
      break;
    }
    const embedded = parts[i].match(/^(\d{5})\s+(.+)$/);
    if (embedded) {
      zip = embedded[1];
      city = embedded[2].trim();
      zipIndex = i;
      break;
    }
  }

  let street = parts[0];
  let streetEndIndex = 1;
  if (parts.length >= 2 && houseRe.test(parts[0])) {
    street = `${parts[0]} ${parts[1]}`;
    streetEndIndex = 2;
  } else if (parts.length >= 3 && houseRe.test(parts[1]) && streetTypeRe.test(parts[2])) {
    street = `${parts[1]} ${parts[2]}`;
    streetEndIndex = 3;
  } else if (
    parts.length >= 2 &&
    !streetTypeRe.test(parts[0]) &&
    !leadHouseStreetRe.test(parts[0]) &&
    (streetTypeRe.test(parts[1]) || leadHouseStreetRe.test(parts[1]))
  ) {
    street = parts[1];
    streetEndIndex = 2;
  }

  if (zip && !city) {
    if (zipIndex >= 4 && parts[zipIndex - 1].toLowerCase().includes("france")) {
      city = parts[zipIndex - 4];
      if (city.toLowerCase().includes("arrondissement") && zipIndex >= 3 && parts[zipIndex - 3]) {
        city = parts[zipIndex - 3];
      }
    } else if (zipIndex >= 1 && parts[zipIndex - 1].toLowerCase().includes("france") && zipIndex > streetEndIndex) {
      for (let i = zipIndex - 2; i >= streetEndIndex; i--) {
        if (parts[i]) {
          city = parts[i];
          break;
        }
      }
    } else if (zipIndex > streetEndIndex) {
      city = parts[zipIndex - 1];
    }
  }

  if (city && city.toLowerCase() === street.toLowerCase()) city = "";
  const cityPart = [zip, city].filter(Boolean).join(" ").trim();
  if (cityPart) return `${street}, ${cityPart}`;
  return parts.length <= 2 ? parts.join(", ") : street;
}

async function notifyPendingRide(rideId, ride) {
  if (!ride || ride.status !== "pending") return null;

  const tokenEntries = [];
  const isCompatible = (profile) => profile.status === "approved"
    && Array.isArray(profile.vehicleCategories)
    && profile.vehicleCategories.includes(ride.vehicleType);
  const isProposedTo = (driverId) => !Array.isArray(ride.proposedDrivers)
    || ride.proposedDrivers.length === 0
    || ride.proposedDrivers.includes(driverId)
    || ride.targetDriverId === driverId;
  const hasNotDeclined = (driverId) => !Array.isArray(ride.declinedDrivers)
    || !ride.declinedDrivers.includes(driverId);

  const db = admin.firestore();
  if (ride.targetDriverId) {
    const driverDoc = await db.collection("drivers").doc(ride.targetDriverId).get();
    if (driverDoc.exists && isCompatible(driverDoc.data()) && driverDoc.data().fcmToken
        && isProposedTo(driverDoc.id)
        && hasNotDeclined(driverDoc.id)
        && await canReceiveRideOffer(db, driverDoc.id)) {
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
      if (driverDoc.exists && isCompatible(driverDoc.data()) && driverDoc.data().fcmToken
          && isProposedTo(driverId)
          && hasNotDeclined(driverId)
          && await canReceiveRideOffer(db, driverId)) {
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

  const pickup = formatAddressShort(ride.pickup?.address || ride.pickupAddress, "Départ");
  const dest = formatAddressShort(ride.destination?.address || ride.dropoff?.address || ride.destinationAddress, "Arrivée");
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

  const queuedRideReleased = before.status === "accepted"
    && after.status === "accepted"
    && before.driverIsFinishingRide === true
    && after.driverIsFinishingRide === false;
  if ((before.status === after.status && !queuedRideReleased) || !after.clientId) return null;

  let title = "";
  let body = "";
  let type = "";

  if (queuedRideReleased) {
    title = "Votre chauffeur arrive";
    body = `${after.driverName || "Votre chauffeur"} a terminé sa course et se dirige vers vous.`;
    type = "driver_en_route";
  } else if (after.status === "accepted" && before.status !== "accepted") {
    title = "Chauffeur trouvé !";
    body = after.driverIsFinishingRide === true
      ? `${after.driverName || "Votre chauffeur"} termine sa course en cours avant de venir vous chercher.`
      : `${after.driverName || "Votre chauffeur"} est en route vers votre point de départ.`;
    type = "ride_accepted";
  } else if (after.status === "arrived" && before.status !== "arrived") {
    title = "Votre chauffeur est arrivé";
    body = `${after.driverName || "Votre chauffeur"} vous attend au point de prise en charge.`;
    type = "driver_arrived";
  } else if (after.status === "in_progress" && before.status !== "in_progress") {
    title = "Course démarrée !";
    body = `En route vers votre destination avec ${after.driverName || "votre chauffeur"}. Bon voyage !`;
    type = "ride_started";
  } else if (after.status === "completed" && before.status !== "completed") {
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

exports.cleanupDriverDispatchOnRideCancellation = onDocumentUpdated("rides/{rideId}", async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after || before.status === "cancelled" || after.status !== "cancelled") {
    return null;
  }

  const driverId = after.driverId;
  if (typeof driverId !== "string" || !driverId) return null;

  const db = admin.firestore();
  const rideId = event.params.rideId;
  const dispatchRef = db.collection("driver_dispatch").doc(driverId);
  await db.runTransaction(async (transaction) => {
    const dispatchSnapshot = await transaction.get(dispatchRef);
    if (!dispatchSnapshot.exists) return;
    const dispatch = dispatchSnapshot.data();
    const isActiveRide = dispatch.activeRideId === rideId;
    const isQueuedRide = dispatch.queuedRideId === rideId;
    if (!isActiveRide && !isQueuedRide) return;

    let activeRideSnapshot = null;
    let queuedRideSnapshot = null;
    if (dispatch.activeRideId && dispatch.activeRideId !== rideId) {
      activeRideSnapshot = await transaction.get(
        db.collection("rides").doc(dispatch.activeRideId),
      );
    }
    if (isActiveRide && dispatch.queuedRideId) {
      queuedRideSnapshot = await transaction.get(
        db.collection("rides").doc(dispatch.queuedRideId),
      );
    }

    if (queuedRideSnapshot?.exists) {
      const queuedRide = queuedRideSnapshot.data();
      if (queuedRide.status === "accepted" && queuedRide.driverId === driverId) {
        transaction.update(queuedRideSnapshot.ref, {
          status: "pending",
          driverId: admin.firestore.FieldValue.delete(),
          driverName: admin.firestore.FieldValue.delete(),
          driverRatingDisplay: admin.firestore.FieldValue.delete(),
          requirePinCode: admin.firestore.FieldValue.delete(),
          driverIsFinishingRide: false,
          queuedForRideId: admin.firestore.FieldValue.delete(),
          targetDriverId: null,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
    }

    const activeStatus = activeRideSnapshot?.exists
      ? activeRideSnapshot.data().status
      : null;
    const activeRideIsFinished = !activeStatus ||
      ["completed", "cancelled"].includes(activeStatus);
    transaction.set(dispatchRef, {
      activeRideId: isActiveRide || activeRideIsFinished ? null : dispatch.activeRideId,
      queuedRideId: isActiveRide || isQueuedRide ? null : (dispatch.queuedRideId || null),
      availabilityStatus: isActiveRide || activeRideIsFinished
        ? "online"
        : (activeStatus === "in_progress" ? "ready_for_next_ride" : "busy_to_pickup"),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  });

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

exports.createPaymentIntent = onCall({ secrets: [stripeSecretKey], invoker: 'public' }, async (request) => {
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
      { customer: customer.id }, { apiVersion: '2023-10-16' },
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

exports.createWebCheckoutSession = onCall({ secrets: [stripeSecretKey], invoker: 'public' }, async (request) => {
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

exports.releaseWebCheckoutPayment = onCall({ secrets: [stripeSecretKey], invoker: 'public' }, async (request) => {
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
exports.releaseOrphanCheckoutAttempts = onSchedule({
  schedule: 'every 10 minutes',
  secrets: [stripeSecretKey],
}, async () => {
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

// Automatically cancel abandoned/unanswered pending rides after 15 minutes
// so they never stay stuck in "pending" state.
exports.expireStalePendingRides = onSchedule('every 5 minutes', async () => {
  const db = admin.firestore();
  const cutoffMs = Date.now() - 15 * 60 * 1000;
  const snap = await db.collection('rides')
    .where('status', '==', 'pending')
    .limit(200)
    .get();
  if (snap.empty) return;

  const batch = db.batch();
  let count = 0;
  for (const docSnap of snap.docs) {
    const ride = docSnap.data();
    const refTs = ride.activatedAt || ride.createdAt;
    const refMs = typeof refTs?.toMillis === 'function' ? refTs.toMillis() : null;
    if (refMs !== null && refMs < cutoffMs) {
      batch.update(docSnap.ref, {
        status: 'cancelled',
        cancelledBy: 'system',
        cancelReason: 'Expirée automatiquement (aucun chauffeur / abandonnée)',
        cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      count++;
    }
  }
  if (count > 0) {
    await batch.commit();
    console.log(`expireStalePendingRides: cancelled ${count} stale pending ride(s).`);
  }
});

exports.verifyWebCheckoutSession = onCall({ secrets: [stripeSecretKey], invoker: 'public' }, async (request) => {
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

exports.createSetupIntent = onCall({ secrets: [stripeSecretKey], invoker: 'public' }, async (request) => {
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
      { apiVersion: '2023-10-16' }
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

async function getDriverForStripeSetup(auth) {
  if (!auth) throw new HttpsError('unauthenticated', 'Connexion requise.');
  const ref = admin.firestore().collection('drivers').doc(auth.uid);
  const snapshot = await ref.get();
  const driver = snapshot.data();
  const isPending = driver?.status === 'pending_approval' || driver?.status === 'pending';
  if (!driver || (driver.status !== 'approved' &&
      !(isPending && driver.hasCompletedOnboarding === true))) {
    throw new HttpsError('failed-precondition', 'Terminez votre dossier chauffeur avant de configurer Stripe.');
  }
  return { ref, driver };
}

function summarizeStripeAccount(account) {
  const bank = (account.external_accounts?.data || []).find(item => item.object === 'bank_account') || null;
  const hasBankAccount = Boolean(bank);
  const detailsSubmitted = account.details_submitted === true;
  const requirementsDue = Array.isArray(account.requirements?.currently_due)
    ? account.requirements.currently_due
    : [];
  const payoutScheduleInterval = account.settings?.payouts?.schedule?.interval || 'daily';
  return {
    connected: true,
    accountId: account.id,
    detailsSubmitted,
    hasBankAccount,
    payoutsEnabled: account.payouts_enabled === true,
    setupComplete: detailsSubmitted && hasBankAccount,
    bankName: bank?.bank_name || null,
    bankLast4: bank?.last4 || null,
    payoutScheduleInterval,
    requirementsDue,
    requirementsDueCount: requirementsDue.length,
  };
}

exports.awardQuarterlyLoyaltyPoints = onDocumentUpdated("rides/{rideId}", async (event) => {
  const before = event.data?.before?.data() || {};
  const after = event.data?.after?.data() || {};
  if (before.status === "completed" || after.status !== "completed") return;
  if (after.vehicleType === "Bonus Quête" || after.loyaltyAwarded === true) return;

  const db = admin.firestore();
  const rideRef = event.data.after.ref;
  const priceEur = Number(after.price ?? after.basePrice ?? 0);
  const surge = Number(after.surge ?? 1);
  const isPeak = surge > 1;
  const now = new Date();

  await db.runTransaction(async (tx) => {
    const freshRide = await tx.get(rideRef);
    if (!freshRide.exists || freshRide.data()?.loyaltyAwarded === true) return;

    if (after.driverId) {
      const driverRef = db.collection("drivers").doc(after.driverId);
      const driverSnap = await tx.get(driverRef);
      if (driverSnap.exists) {
        const current = driverSnap.data()?.loyalty || {};
        const earned = calculateRidePoints({ role: "driver", priceEur, isPeak });
        const next = applyQuarterlyPoints({ currentState: current, role: "driver", earnedPoints: earned, now });
        tx.set(driverRef, { loyalty: next }, { merge: true });
      }
    }

    if (after.userId) {
      const userRef = db.collection("users").doc(after.userId);
      const userSnap = await tx.get(userRef);
      if (userSnap.exists) {
        const current = userSnap.data()?.loyalty || {};
        const earned = calculateRidePoints({ role: "client", priceEur, isPeak });
        const next = applyQuarterlyPoints({ currentState: current, role: "client", earnedPoints: earned, now });
        tx.set(userRef, { loyalty: next }, { merge: true });
      }
    }

    tx.set(rideRef, { loyaltyAwarded: true }, { merge: true });
  });
});

exports.stripeWebhook = onRequest(
  { secrets: [stripeSecretKey, stripeWebhookSecret, stripeConnectWebhookSecret], cors: false },
  async (req, res) => {
    await processStripeWebhookRequest({
      req,
      res,
      stripe: getStripe(),
      webhookSecrets: [stripeWebhookSecret.value(), stripeConnectWebhookSecret.value()],
      db: admin.firestore(),
      timestamp: () => admin.firestore.FieldValue.serverTimestamp(),
      summarizeStripeAccount,
    });
  },
);

exports.createStripeConnectAccount = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError('unauthenticated', 'Authenticated only');
  }

  try {
    const driverId = auth.uid;
    const { ref, driver: driverData } = await getDriverForStripeSetup(auth);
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
      }, { idempotencyKey: `driver-connect-v2-${driverId}` });
      accountId = account.id;

      await ref.update({
        stripeAccountId: accountId
      });
    } else {
      const account = await getStripe().accounts.retrieve(accountId);
      const summary = summarizeStripeAccount(account);
      if (summary.setupComplete && summary.requirementsDueCount === 0) {
        const loginLink = await getStripe().accounts.createLoginLink(accountId);
        return { url: loginLink.url };
      }
    }

    const accountLink = await getStripe().accountLinks.create({
      account: accountId,
      refresh_url: 'https://gmh-vtc-498613.web.app/driver/?stripe=refresh',
      return_url: 'https://gmh-vtc-498613.web.app/driver/?stripe=return',
      type: 'account_onboarding',
    });

    return {
      url: accountLink.url
    };
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error("Stripe Connect error:", error);
    throw new HttpsError('internal', error.message);
  }
});

exports.getDriverStripeConnectStatus = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  const { ref, driver } = await getDriverForStripeSetup(request.auth);
  if (!driver.stripeAccountId) {
    if (driver.stripeBankSetupComplete === true) await ref.update({ stripeBankSetupComplete: false });
    return {
      connected: false,
      detailsSubmitted: false,
      hasBankAccount: false,
      payoutsEnabled: false,
      bankName: null,
      bankLast4: null,
      payoutScheduleInterval: null,
      requirementsDueCount: 0,
    };
  }
  const account = await getStripe().accounts.retrieve(driver.stripeAccountId);
  const summary = summarizeStripeAccount(account);
  if (driver.stripeBankSetupComplete !== summary.setupComplete) {
    await ref.update({ stripeBankSetupComplete: summary.setupComplete });
  }
  return {
    connected: true,
    detailsSubmitted: summary.detailsSubmitted,
    hasBankAccount: summary.hasBankAccount,
    payoutsEnabled: summary.payoutsEnabled,
    bankName: summary.bankName,
    bankLast4: summary.bankLast4,
    payoutScheduleInterval: summary.payoutScheduleInterval,
    requirementsDueCount: summary.requirementsDueCount,
  };
});

exports.getDriverStripeAdminStatus = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Connexion requise.');
  if (!(await isAuthorizedAdmin(request.auth, admin.firestore()))) {
    throw new HttpsError('permission-denied', 'Accès administrateur requis.');
  }
  const driverId = String(request.data?.driverId || '').trim();
  if (!driverId) throw new HttpsError('invalid-argument', 'driverId requis.');

  const ref = admin.firestore().collection('drivers').doc(driverId);
  const snap = await ref.get();
  if (!snap.exists) throw new HttpsError('not-found', 'Chauffeur introuvable.');
  const accountId = snap.data()?.stripeAccountId;
  if (!accountId) {
    return {
      connected: false,
      accountId: null,
      detailsSubmitted: false,
      hasBankAccount: false,
      payoutsEnabled: false,
      bankName: null,
      bankLast4: null,
      payoutScheduleInterval: null,
      availableEur: 0,
      pendingEur: 0,
      requirementsDue: [],
    };
  }

  try {
    const stripe = getStripe();
    const [account, balance] = await Promise.all([
      stripe.accounts.retrieve(accountId),
      stripe.balance.retrieve({ stripeAccount: accountId }),
    ]);
    const summary = summarizeStripeAccount(account);
    const availableEur = (balance.available || [])
      .filter(b => b.currency === 'eur')
      .reduce((sum, b) => sum + b.amount, 0) / 100;
    const pendingEur = (balance.pending || [])
      .filter(b => b.currency === 'eur')
      .reduce((sum, b) => sum + b.amount, 0) / 100;

    return {
      ...summary,
      availableEur,
      pendingEur,
    };
  } catch (error) {
    console.error('getDriverStripeAdminStatus error:', error?.message);
    throw new HttpsError('failed-precondition', error?.message || 'Erreur Stripe.');
  }
});

exports.updateDriverPayoutSchedule = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Connexion requise.');
  if (!(await isAuthorizedAdmin(request.auth, admin.firestore()))) {
    throw new HttpsError('permission-denied', 'Accès administrateur requis.');
  }
  const driverId = String(request.data?.driverId || '').trim();
  const interval = String(request.data?.interval || '').trim();
  if (!driverId || !['manual', 'daily'].includes(interval)) {
    throw new HttpsError('invalid-argument', 'driverId et interval (manual ou daily) requis.');
  }
  const snap = await admin.firestore().collection('drivers').doc(driverId).get();
  if (!snap.exists) throw new HttpsError('not-found', 'Chauffeur introuvable.');
  const accountId = snap.data()?.stripeAccountId;
  if (!accountId) {
    throw new HttpsError('failed-precondition', 'Ce chauffeur n’a pas encore de compte Stripe Connect.');
  }

  try {
    const updated = await getStripe().accounts.update(accountId, {
      settings: { payouts: { schedule: { interval } } },
    });
    return {
      interval: updated.settings?.payouts?.schedule?.interval || interval,
    };
  } catch (error) {
    console.error('updateDriverPayoutSchedule error:', error?.message);
    throw new HttpsError('failed-precondition', error?.message || 'Impossible de modifier le mode de versement.');
  }
});

exports.triggerDriverStripePayout = onCall({ secrets: [stripeSecretKey] }, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Connexion requise.');
  if (!(await isAuthorizedAdmin(request.auth, admin.firestore()))) {
    throw new HttpsError('permission-denied', 'Accès administrateur requis.');
  }
  const driverId = String(request.data?.driverId || '').trim();
  const requestedAmount = Number(request.data?.amountEur);
  if (!driverId) throw new HttpsError('invalid-argument', 'driverId requis.');

  const snap = await admin.firestore().collection('drivers').doc(driverId).get();
  if (!snap.exists) throw new HttpsError('not-found', 'Chauffeur introuvable.');
  const accountId = snap.data()?.stripeAccountId;
  if (!accountId) {
    throw new HttpsError('failed-precondition', 'Ce chauffeur n’a pas encore de compte Stripe Connect.');
  }

  try {
    const stripe = getStripe();
    const balance = await stripe.balance.retrieve({ stripeAccount: accountId });
    const availableCents = (balance.available || [])
      .filter(b => b.currency === 'eur')
      .reduce((sum, b) => sum + b.amount, 0);
    if (availableCents <= 0) {
      throw new HttpsError('failed-precondition', 'Aucun solde disponible à virer sur ce compte.');
    }

    const amountCents = Number.isFinite(requestedAmount) && requestedAmount > 0
      ? Math.round(requestedAmount * 100)
      : availableCents;
    if (!Number.isSafeInteger(amountCents) || amountCents < 1 || amountCents > availableCents) {
      throw new HttpsError(
        'invalid-argument',
        `Montant invalide. Maximum disponible : ${(availableCents / 100).toFixed(2)} €.`
      );
    }

    const payout = await stripe.payouts.create(
      {
        amount: amountCents,
        currency: 'eur',
        metadata: {
          driverId,
          triggeredBy: request.auth.token?.email || request.auth.uid,
        },
      },
      {
        stripeAccount: accountId,
        idempotencyKey: `driver-payout-${driverId}-${amountCents}-${Math.floor(Date.now() / 60000)}`,
      }
    );

    return {
      payoutId: payout.id,
      amountEur: payout.amount / 100,
      status: payout.status,
      arrivalDate: payout.arrival_date,
    };
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error('triggerDriverStripePayout error:', error?.message);
    throw new HttpsError('failed-precondition', error?.message || 'Impossible de déclencher le virement Stripe.');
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

exports.notifyAdminNewVehicle = onDocumentCreated({
  document: 'drivers/{driverId}/vehicles/{vehicleId}',
  secrets: [hostingerEmailPassword],
}, async (event) => {
  const snap = event.data;
  if (!snap) return;
  const data = snap.data() || {};
  const db = admin.firestore();
  const driverSnap = await db.collection('drivers').doc(event.params.driverId).get();
  const driverData = driverSnap.exists ? driverSnap.data() || {} : {};
  const driverName = [driverData.firstName, driverData.lastName].filter(Boolean).join(' ').trim()
    || driverData.email || event.params.driverId;
  const vehicleLabel = [data.brand, data.model, data.registration ? `(${data.registration})` : '']
    .filter(Boolean).join(' ').trim() || 'Nouveau véhicule';
  const title = 'Nouveau véhicule à valider';
  const message = `${driverName} a ajouté un véhicule : ${vehicleLabel}.`;

  await db.collection('notifications').doc(`vehicle_${event.params.driverId}_${event.params.vehicleId}`).set({
    category: 'vehicle',
    driverId: event.params.driverId,
    vehicleId: event.params.vehicleId,
    title,
    message,
    target: 'drivers',
    status: 'new',
    timestamp: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });

  try {
    await createContactMailer().sendMail({
      from: { name: 'GMH VTC', address: contactEmail },
      to: contactEmail,
      replyTo: contactEmail,
      subject: `[GMH VTC] ${title}`,
      text: `${message}\nChauffeur ID : ${event.params.driverId}\nVéhicule ID : ${event.params.vehicleId}`,
    });
  } catch (error) {
    console.error('Admin vehicle email failed:', error);
  }
});

exports.notifyAdminNewSelfieCheck = onDocumentCreated({
  document: 'drivers/{driverId}/selfie_checks/{checkId}',
}, async (event) => {
  const snap = event.data;
  if (!snap) return;
  const db = admin.firestore();
  const driverSnap = await db.collection('drivers').doc(event.params.driverId).get();
  const driverData = driverSnap.exists ? driverSnap.data() || {} : {};
  const driverName = [driverData.firstName, driverData.lastName].filter(Boolean).join(' ').trim()
    || driverData.email || event.params.driverId;
  const title = 'Nouveau selfie à vérifier';
  const message = `${driverName} a envoyé un selfie de contrôle d'identité.`;

  await db.collection('notifications').doc(`selfie_${event.params.driverId}_${event.params.checkId}`).set({
    category: 'selfie_check',
    driverId: event.params.driverId,
    checkId: event.params.checkId,
    title,
    message,
    target: 'drivers',
    status: 'new',
    timestamp: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
});

exports.notifyAdminNewRide = onDocumentCreated('rides/{rideId}', async (event) => {
  const snap = event.data;
  if (!snap) return;
  const ride = snap.data() || {};
  if (ride.vehicleType === 'Bonus Quête' || ride.createdBy === 'admin') return;
  const db = admin.firestore();
  const isScheduled = ride.status === 'scheduled';
  const title = isScheduled ? 'Nouvelle réservation programmée' : 'Nouvelle course commandée';
  const pickup = formatAddressShort(ride.pickup?.address || ride.pickupAddress, 'Départ');
  const dest = formatAddressShort(ride.destination?.address || ride.destinationAddress, 'Arrivée');
  const priceText = Number.isFinite(Number(ride.price)) ? ` · ${Number(ride.price).toFixed(2)} €` : '';
  await db.collection('notifications').doc(`ride_${event.params.rideId}`).set({
    category: 'ride',
    rideId: event.params.rideId,
    title,
    message: `${pickup} ➔ ${dest}${priceText} (${ride.vehicleType || 'VTC'})`,
    target: 'all',
    status: 'new',
    timestamp: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
});

async function recordAdminSupportNotification(event, source) {
  const snap = event.data;
  if (!snap) return;
  const data = snap.data() || {};
  const role = (data.userType || data.userRole) === 'driver' ? 'Chauffeur' : 'Client';
  const subject = String(data.subject || data.category || 'Signalement').slice(0, 120);
  await admin.firestore().collection('notifications').doc(`support_${source}_${snap.id}`).set({
    category: 'support',
    ticketId: snap.id,
    source,
    title: `Nouveau ticket support (${role})`,
    message: subject,
    target: 'all',
    status: 'new',
    timestamp: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });
}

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
}, async (event) => {
  await recordAdminSupportNotification(event, 'support');
  return notifyContactOfSupportRequest(event, 'support');
});

exports.notifyContactRideReport = onDocumentCreated({
  document: 'support_tickets/{ticketId}', secrets: [hostingerEmailPassword],
}, async (event) => {
  await recordAdminSupportNotification(event, 'support_tickets');
  return notifyContactOfSupportRequest(event, 'support_tickets');
});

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

exports.cancelUnattachedPaymentIntent = onCall({ secrets: [stripeSecretKey], invoker: 'public' }, async request => {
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
  const reviewResolved = before?.paymentReviewStatus === 'pending_admin_review' &&
    ['approved_full', 'approved_half', 'rejected_none'].includes(after.paymentReviewStatus);
  if (!completed && !confirmed && !reviewResolved) return;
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

async function transferCancellationFeeToDriver({ stripe, db, rideId, after, chargeId, capturedCents }) {
  const rate = Number.isFinite(Number(after.commissionRate)) ? Number(after.commissionRate) : 0.15;
  const commissionCents = Math.round(capturedCents * rate);
  const payoutCents = Math.max(0, capturedCents - commissionCents);
  const baseUpdate = {
    commissionAmount: Math.round(commissionCents) / 100,
    driverPayout: Math.round(payoutCents) / 100,
  };
  if (payoutCents <= 0 || !after.driverId) {
    return {
      ...baseUpdate,
      paymentSettlement: {
        status: 'cancellation_fee_captured',
        feeCents: capturedCents,
        commission: commissionCents,
        payout: payoutCents,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
    };
  }
  const driverSnap = await db.collection('drivers').doc(after.driverId).get();
  const stripeAccountId = driverSnap.data()?.stripeAccountId;
  if (!stripeAccountId || !chargeId) {
    return {
      ...baseUpdate,
      paymentSettlement: {
        status: 'cancellation_fee_review',
        reason: !stripeAccountId ? 'driver_account_missing' : 'charge_missing',
        feeCents: capturedCents,
        commission: commissionCents,
        payout: payoutCents,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
    };
  }
  const transfer = await stripe.transfers.create({
    amount: payoutCents,
    currency: 'eur',
    destination: stripeAccountId,
    source_transaction: chargeId,
    transfer_group: rideId,
    metadata: { rideId, driverId: after.driverId, type: 'cancellation_fee' },
  }, { idempotencyKey: `cancel-fee-transfer-${rideId}-${chargeId}` });

  return {
    ...baseUpdate,
    stripeTransferId: transfer.id,
    paymentSettlement: {
      status: 'cancellation_fee_transferred',
      feeCents: capturedCents,
      commission: commissionCents,
      payout: payoutCents,
      transferId: transfer.id,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
  };
}

exports.cancelRidePayment = onDocumentUpdated({
  document: 'rides/{rideId}', secrets: [stripeSecretKey], retry: true,
}, async event => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!after || after.status !== 'cancelled' || before?.status === 'cancelled' ||
      !after.paymentIntentId || after.paymentMethod === 'Espèces') return;
  const db = admin.firestore();
  const stripe = getStripe();
  const rideId = event.params.rideId;
  let intent = await stripe.paymentIntents.retrieve(after.paymentIntentId);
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
          idempotencyKey: `cancel-fee-capture-${rideId}-${amountToCapture}`,
        });
        intent = await stripe.paymentIntents.retrieve(intent.id);
        const chargeId = typeof intent.latest_charge === 'string'
          ? intent.latest_charge
          : intent.latest_charge?.id || null;
        const settlementUpdate = await transferCancellationFeeToDriver({
          stripe, db, rideId, after, chargeId, capturedCents: amountToCapture,
        });
        await event.data.after.ref.update(settlementUpdate);
        return;
      }
    } else if (intent.status === 'succeeded') {
      const capturedCents = Math.min(intent.amount_received, feeCents);
      const refundAmount = Math.max(0, intent.amount_received - feeCents);
      if (refundAmount > 0) {
        await stripe.refunds.create({ payment_intent: intent.id, amount: refundAmount }, {
          idempotencyKey: `cancel-fee-refund-${rideId}-${refundAmount}`,
        });
      }
      const chargeId = typeof intent.latest_charge === 'string'
        ? intent.latest_charge
        : intent.latest_charge?.id || null;
      const settlementUpdate = await transferCancellationFeeToDriver({
        stripe, db, rideId, after, chargeId, capturedCents,
      });
      await event.data.after.ref.update(settlementUpdate);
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

const DOC_LABEL_MAP = {
  vtcCard: "Carte professionnelle VTC",
  vtc_card: "Carte professionnelle VTC",
  drivingLicense: "Permis de conduire",
  driving_license: "Permis de conduire",
  idCard: "Pièce d'identité",
  id_card: "Pièce d'identité",
  insurance: "Assurance RC Pro / Transport onéreux",
  rcPro: "Assurance RC Pro",
  registration: "Carte grise",
  carteGrise: "Carte grise",
  macaron: "Macaron VTC",
  kbis: "Extrait Kbis / SIRENE",
  revtc: "Attestation REVTC",
  selfie: "Photo d'identité (selfie)",
};

function getParisTodayIso(now = new Date()) {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Europe/Paris",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(now);
  const y = parts.find((p) => p.type === "year")?.value || "2026";
  const m = parts.find((p) => p.type === "month")?.value || "01";
  const d = parts.find((p) => p.type === "day")?.value || "01";
  return `${y}-${m}-${d}`;
}

function daysBetweenIso(fromIso, toIso) {
  const fromMs = Date.parse(`${fromIso}T00:00:00Z`);
  const toMs = Date.parse(`${toIso}T00:00:00Z`);
  if (!Number.isFinite(fromMs) || !Number.isFinite(toMs)) return null;
  return Math.round((toMs - fromMs) / (24 * 60 * 60 * 1000));
}

function evaluateDriverDocuments(driver, now = new Date()) {
  const reviews = driver?.documentReviews && typeof driver.documentReviews === "object"
    ? driver.documentReviews
    : {};
  const todayIso = getParisTodayIso(now);
  const expiredDocs = [];
  const expiringSoonDocs = [];

  for (const [key, rev] of Object.entries(reviews)) {
    const exp = typeof rev?.expiresAt === "string" ? rev.expiresAt.trim() : "";
    if (!/^\d{4}-\d{2}-\d{2}$/.test(exp)) continue;
    const daysLeft = daysBetweenIso(todayIso, exp);
    if (daysLeft === null) continue;
    const label = DOC_LABEL_MAP[key] || key;
    if (daysLeft < 0) {
      expiredDocs.push({ key, label, expiresAt: exp, daysOverdue: Math.abs(daysLeft) });
    } else if (daysLeft <= 30) {
      expiringSoonDocs.push({ key, label, expiresAt: exp, daysLeft });
    }
  }
  return { todayIso, expiredDocs, expiringSoonDocs };
}

exports.checkDriverDocumentExpirations = onSchedule(
  { schedule: "every day 09:00", timeZone: "Europe/Paris" },
  async () => {
    const db = admin.firestore();
    const now = new Date();
    const driversSnap = await db.collection("drivers")
      .where("status", "in", ["approved", "suspended"])
      .get();

    let notifiedCount = 0;
    let suspendedCount = 0;

    for (const docSnap of driversSnap.docs) {
      const driver = docSnap.data() || {};
      const driverId = docSnap.id;
      const { todayIso, expiredDocs, expiringSoonDocs } = evaluateDriverDocuments(driver, now);
      if (expiredDocs.length === 0 && expiringSoonDocs.length === 0) continue;

      const token = typeof driver.fcmToken === "string" ? driver.fcmToken.trim() : "";
      const driverName = `${driver.firstName || ""} ${driver.lastName || ""}`.trim() || driver.email || driverId.slice(0, 8);

      if (expiredDocs.length > 0) {
        const labels = expiredDocs.map((d) => d.label).join(", ");
        const firstSuspension = driver.status !== "suspended" || driver.docsExpiredSuspended !== true;

        if (firstSuspension) {
          await docSnap.ref.update({
            status: "suspended",
            docsExpiredSuspended: true,
            expiredDocumentKeys: expiredDocs.map((d) => d.key),
            suspendedReason: `Document(s) expiré(s) : ${labels}`,
            suspendedAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          await db.collection("driver_locations").doc(driverId).delete().catch(() => {});
          await db.collection("driver_dispatch").doc(driverId).set({
            availabilityStatus: "offline",
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          }, { merge: true }).catch(() => {});
          await db.collection("notifications").add({
            type: "driver_doc_expired_suspended",
            severity: "high",
            title: `Chauffeur suspendu automatiquement (${driverName})`,
            body: `Document(s) expiré(s) : ${labels}. Le compte a été mis hors ligne automatiquement.`,
            driverId,
            expiredDocs: expiredDocs.map((d) => d.key),
            read: false,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          suspendedCount += 1;
        }

        // Daily reminder notification (FCM + Driver Inbox) until documents are renewed
        const title = "Compte suspendu — Document expiré";
        const body = `Votre document (${labels}) est expiré. Renouvelez-le dès aujourd'hui pour réactiver la réception des courses.`;
        await docSnap.ref.collection("notifications").add({
          type: "document_expired_daily",
          title,
          body,
          dateKey: todayIso,
          read: false,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        if (token) {
          await sendFcmNotification({
            tokenEntries: [{ collection: "drivers", docId: driverId, token }],
            title,
            body,
            data: { type: "document_expired", driverId },
          });
        }
        notifiedCount += 1;
      } else if (expiringSoonDocs.length > 0) {
        expiringSoonDocs.sort((a, b) => a.daysLeft - b.daysLeft);
        const urgent = expiringSoonDocs[0];
        const summary = expiringSoonDocs
          .map((d) => `${d.label} (${d.daysLeft === 0 ? "expire aujourd'hui" : `J-${d.daysLeft}`})`)
          .join(", ");
        const title = urgent.daysLeft === 0
          ? "Document expirant aujourd'hui !"
          : `Document bientôt expiré (J-${urgent.daysLeft})`;
        const body = `Rappel quotidien : ${summary}. Renouvelez vos justificatifs pour éviter la suspension automatique.`;

        await docSnap.ref.collection("notifications").add({
          type: "document_expiring_daily",
          title,
          body,
          dateKey: todayIso,
          daysLeft: urgent.daysLeft,
          read: false,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        if (token) {
          await sendFcmNotification({
            tokenEntries: [{ collection: "drivers", docId: driverId, token }],
            title,
            body,
            data: { type: "document_expiring", driverId, daysLeft: String(urgent.daysLeft) },
          });
        }
        if ([30, 7, 1, 0].includes(urgent.daysLeft)) {
          await db.collection("notifications").add({
            type: "driver_doc_expiring_soon",
            severity: urgent.daysLeft <= 7 ? "high" : "medium",
            title: `Document chauffeur bientôt expiré (${driverName})`,
            body: `${summary}.`,
            driverId,
            read: false,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }
        notifiedCount += 1;
      }
    }

    console.log(
      `checkDriverDocumentExpirations: notified=${notifiedCount}, suspended=${suspendedCount}`,
    );
  },
);

exports.acceptDriverRide = onCall({ memory: "512MiB" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }

  const rideId = request.data?.rideId;
  if (typeof rideId !== "string" || !rideId) {
    throw new HttpsError("invalid-argument", "A ride ID is required.");
  }

  const db = admin.firestore();
  const driverId = request.auth.uid;
  const rideRef = db.collection("rides").doc(rideId);
  const driverRef = db.collection("drivers").doc(driverId);
  const locationRef = db.collection("driver_locations").doc(driverId);
  const dispatchRef = db.collection("driver_dispatch").doc(driverId);
  const settingsRef = db.collection("users_driver").doc(driverId);

  return db.runTransaction(async (transaction) => {
    const [rideSnapshot, driverSnapshot, locationSnapshot, dispatchSnapshot, settingsSnapshot] =
      await Promise.all([
        transaction.get(rideRef),
        transaction.get(driverRef),
        transaction.get(locationRef),
        transaction.get(dispatchRef),
        transaction.get(settingsRef),
      ]);

    if (!rideSnapshot.exists) {
      throw new HttpsError("not-found", "Ride not found.");
    }
    if (!driverSnapshot.exists || driverSnapshot.data()?.status !== "approved") {
      throw new HttpsError("permission-denied", "An approved driver account is required.");
    }
    if (!locationSnapshot.exists || !isRecentLocation(locationSnapshot.data())) {
      throw new HttpsError("failed-precondition", "Go online before accepting a ride.");
    }

    const ride = rideSnapshot.data();
    const driver = driverSnapshot.data();
    const { expiredDocs } = evaluateDriverDocuments(driver);
    if (expiredDocs.length > 0) {
      const labels = expiredDocs.map((d) => d.label).join(", ");
      throw new HttpsError(
        "failed-precondition",
        `Document(s) expiré(s) : ${labels}. Renouvelez vos documents avant d'accepter une course.`,
      );
    }
    const categories = Array.isArray(driver.vehicleCategories)
      ? driver.vehicleCategories
      : (typeof driver.vehicle === "string" ? [driver.vehicle] : []);
    if (!categories.includes(ride.vehicleType)) {
      throw new HttpsError("permission-denied", "This ride does not match your vehicle category.");
    }
    if (ride.status !== "pending") {
      throw new HttpsError("failed-precondition", "This ride is no longer available.");
    }
    const isRadarRide = !ride.targetDriverId;
    if (ride.targetDriverId && ride.targetDriverId !== driverId) {
      throw new HttpsError("permission-denied", "This ride is assigned to another driver.");
    }
    if (!isRadarRide
        && Array.isArray(ride.proposedDrivers)
        && ride.proposedDrivers.length > 0
        && !ride.proposedDrivers.includes(driverId)) {
      throw new HttpsError("permission-denied", "This ride was not offered to you.");
    }
    // Live offer (targetDriverId != null) keeps priority and rejects drivers who already declined.
    // Once a ride is in Radar (targetDriverId == null), any eligible driver may accept it
    // even if they previously declined it or let the 15s countdown expire.
    if (!isRadarRide
        && Array.isArray(ride.declinedDrivers)
        && ride.declinedDrivers.includes(driverId)) {
      throw new HttpsError("failed-precondition", "You already declined this ride.");
    }

    const dispatch = dispatchSnapshot.exists ? dispatchSnapshot.data() : {};
    if (dispatch.queuedRideId) {
      throw new HttpsError("failed-precondition", "You already have a next ride reserved.");
    }

    let activeRideId = dispatch.activeRideId || null;
    let activeRide = null;
    const activeRideSnapshot = activeRideId
      ? await transaction.get(db.collection("rides").doc(activeRideId))
      : null;
    activeRide = activeRideSnapshot?.exists ? activeRideSnapshot.data() : null;
    const clientSnapshot = ride.clientId
      ? await transaction.get(db.collection("users").doc(ride.clientId))
      : null;
    const clientPhone = typeof clientSnapshot?.data()?.phone === "string"
      ? clientSnapshot.data().phone.trim()
      : "";
    const driverPhone = typeof driver.phone === "string" ? driver.phone.trim() : "";
    const acceptanceMode = getRideAcceptanceMode({ dispatch, activeRide, driverId });
    if (acceptanceMode === "blocked") {
      throw new HttpsError(
        "failed-precondition",
        dispatch.queuedRideId
          ? "You already have a next ride reserved."
          : "A next ride can only be accepted after your current ride has started.",
      );
    }
    const queued = acceptanceMode === "queued";
    if (!activeRide || ["completed", "cancelled"].includes(activeRide.status)) {
      activeRideId = null;
    }

    const profileName = [driver.firstName, driver.lastName]
      .filter((part) => typeof part === "string" && part.trim())
      .join(" ");
    const driverName = profileName || request.auth.token.name || "Chauffeur";
    const driverRating = Number(driver.rating ?? driver.averageRating ?? 5);
    const acceptedData = {
      status: "accepted",
      driverId,
      driverName,
      ...(driverPhone ? { driverPhone } : {}),
      ...(clientPhone ? { clientPhone } : {}),
      driverRatingDisplay: Number.isFinite(driverRating) ? driverRating : 5,
      requirePinCode: settingsSnapshot.data()?.requirePinCode === true,
      driverIsFinishingRide: queued,
      queuedForRideId: queued ? activeRideId : null,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };

    transaction.update(rideRef, acceptedData);
    transaction.set(dispatchRef, {
      activeRideId: activeRideId || rideId,
      queuedRideId: queued ? rideId : null,
      availabilityStatus: queued ? "next_ride_reserved" : "busy_to_pickup",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });

    return { rideId, queued, activeRideId: activeRideId || rideId };
  });
});

exports.startDriverRide = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }

  const { rideId, driverLat, driverLng, farPickupConfirmed = false } = request.data || {};
  if (typeof rideId !== "string" || !rideId) {
    throw new HttpsError("invalid-argument", "A ride ID is required.");
  }

  const db = admin.firestore();
  const driverId = request.auth.uid;
  const rideRef = db.collection("rides").doc(rideId);
  const dispatchRef = db.collection("driver_dispatch").doc(driverId);
  const locationRef = db.collection("driver_locations").doc(driverId);

  let pickupStartDistanceMeters = null;
  let startedFarFromPickup = false;

  await db.runTransaction(async (transaction) => {
    const [rideSnapshot, dispatchSnapshot, locationSnapshot] = await Promise.all([
      transaction.get(rideRef),
      transaction.get(dispatchRef),
      transaction.get(locationRef),
    ]);
    if (!rideSnapshot.exists) {
      throw new HttpsError("not-found", "Ride not found.");
    }
    const ride = rideSnapshot.data();
    if (ride.driverId !== driverId) {
      throw new HttpsError("permission-denied", "This ride belongs to another driver.");
    }
    if (!["accepted", "arrived"].includes(ride.status)) {
      if (ride.status === "in_progress") return;
      throw new HttpsError("failed-precondition", "This ride cannot be started.");
    }
    const dispatch = dispatchSnapshot.exists ? dispatchSnapshot.data() : {};
    if (dispatch.activeRideId && dispatch.activeRideId !== rideId) {
      throw new HttpsError("failed-precondition", "Another ride is already active.");
    }

    const location = locationSnapshot.exists ? (locationSnapshot.data() || {}) : {};
    const curLat = Number.isFinite(Number(driverLat))
      ? Number(driverLat)
      : Number.isFinite(Number(location.latitude))
        ? Number(location.latitude)
        : Number(ride.driverLat);
    const curLng = Number.isFinite(Number(driverLng))
      ? Number(driverLng)
      : Number.isFinite(Number(location.longitude))
        ? Number(location.longitude)
        : Number(ride.driverLng);
    const pickupLat = Number(ride.pickupLat ?? ride.pickup?.lat);
    const pickupLng = Number(ride.pickupLng ?? ride.pickup?.lng);

    if (Number.isFinite(curLat) && Number.isFinite(curLng) &&
        Number.isFinite(pickupLat) && Number.isFinite(pickupLng)) {
      pickupStartDistanceMeters = Math.round(haversineMeters(curLat, curLng, pickupLat, pickupLng));
      startedFarFromPickup = pickupStartDistanceMeters > 200;
    }

    transaction.update(rideRef, {
      status: "in_progress",
      startedAt: admin.firestore.FieldValue.serverTimestamp(),
      driverIsFinishingRide: false,
      pickupStartDistanceMeters,
      startedFarFromPickup,
      farPickupConfirmed: farPickupConfirmed === true,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    transaction.set(dispatchRef, {
      activeRideId: rideId,
      queuedRideId: dispatch.queuedRideId || null,
      availabilityStatus: dispatch.queuedRideId
        ? "next_ride_reserved"
        : "ready_for_next_ride",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  });

  return {
    rideId,
    status: "in_progress",
    pickupStartDistanceMeters,
    startedFarFromPickup,
  };
});

exports.cancelDriverRide = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const rideId = request.data?.rideId;
  const cancelReason = String(request.data?.cancelReason || "").trim();
  if (typeof rideId !== "string" || !rideId || cancelReason.length > 500) {
    throw new HttpsError("invalid-argument", "Invalid ride cancellation data.");
  }

  const db = admin.firestore();
  const driverId = request.auth.uid;
  const rideRef = db.collection("rides").doc(rideId);
  const dispatchRef = db.collection("driver_dispatch").doc(driverId);
  await db.runTransaction(async (transaction) => {
    const [rideSnapshot, dispatchSnapshot] = await Promise.all([
      transaction.get(rideRef),
      transaction.get(dispatchRef),
    ]);
    if (!rideSnapshot.exists) {
      throw new HttpsError("not-found", "Ride not found.");
    }
    const ride = rideSnapshot.data();
    if (ride.driverId !== driverId) {
      throw new HttpsError("permission-denied", "This ride belongs to another driver.");
    }
    if (!["accepted", "arrived"].includes(ride.status)) {
      throw new HttpsError("failed-precondition", "This ride can no longer be cancelled by the driver.");
    }

    transaction.update(rideRef, {
      status: "pending",
      driverId: admin.firestore.FieldValue.delete(),
      driverName: admin.firestore.FieldValue.delete(),
      driverRatingDisplay: admin.firestore.FieldValue.delete(),
      requirePinCode: admin.firestore.FieldValue.delete(),
      targetDriverId: null,
      declinedDrivers: admin.firestore.FieldValue.arrayUnion(driverId),
      driverCancelReason: cancelReason || "Annulation par le chauffeur",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    const dispatch = dispatchSnapshot.exists ? dispatchSnapshot.data() : {};
    if (dispatch.activeRideId === rideId) {
      transaction.set(dispatchRef, {
        activeRideId: null,
        queuedRideId: null,
        availabilityStatus: "online",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
    }
  });
  return { rideId, status: "pending" };
});

exports.cancelDriverRideWithFee = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const rideId = request.data?.rideId;
  const chargeFee = request.data?.chargeFee === true;
  const cancelReason = String(request.data?.cancelReason || "").trim();
  if (typeof rideId !== "string" || !rideId || cancelReason.length > 500) {
    throw new HttpsError("invalid-argument", "Invalid ride cancellation data.");
  }

  const db = admin.firestore();
  const driverId = request.auth.uid;
  const rideRef = db.collection("rides").doc(rideId);
  const pricingRef = db.collection("config").doc("pricing");
  const dispatchRef = db.collection("driver_dispatch").doc(driverId);

  return db.runTransaction(async (transaction) => {
    const [rideSnapshot, pricingSnapshot, dispatchSnapshot] = await Promise.all([
      transaction.get(rideRef),
      transaction.get(pricingRef),
      transaction.get(dispatchRef),
    ]);
    if (!rideSnapshot.exists) {
      throw new HttpsError("not-found", "Ride not found.");
    }
    const ride = rideSnapshot.data();
    if (ride.driverId !== driverId) {
      throw new HttpsError("permission-denied", "This ride belongs to another driver.");
    }
    if (ride.status !== "arrived") {
      throw new HttpsError("failed-precondition", "No-show cancellation requires arrived status.");
    }

    let configuredFee = 7.0;
    let commissionRate = 0.15;
    if (pricingSnapshot.exists) {
      const pricing = pricingSnapshot.data() || {};
      const rawFee = Number(pricing.cancellationFee);
      if (Number.isFinite(rawFee) && rawFee >= 0 && rawFee <= 100) {
        configuredFee = Math.round(rawFee * 100) / 100;
      }
      const configuredRate = Number(pricing.commission ?? 15) / 100;
      if (Number.isFinite(configuredRate) && configuredRate >= 0 && configuredRate <= 1) {
        commissionRate = configuredRate;
      }
    }
    const cancellationFee = chargeFee ? configuredFee : 0.0;
    const computedCommission = cancellationFee > 0
      ? Math.round(cancellationFee * commissionRate * 100) / 100
      : 0.0;
    const computedPayout = cancellationFee > 0
      ? Math.round((cancellationFee - computedCommission) * 100) / 100
      : 0.0;

    const isCashRide = ride.paymentMethod === "Espèces" || !ride.paymentIntentId;
    const recordAsClientDebt = isCashRide && cancellationFee > 0;
    const debtCents = recordAsClientDebt ? Math.round(cancellationFee * 100) : 0;

    const rideUpdate = {
      status: "cancelled",
      cancelledBy: "driver",
      cancelReason: cancelReason || "Le client ne s'est pas présenté après 5 minutes",
      cancellationFee,
      commissionRate,
      commissionAmount: recordAsClientDebt ? 0.0 : computedCommission,
      driverPayout: recordAsClientDebt ? 0.0 : computedPayout,
      ...(recordAsClientDebt ? {
        pendingDebtCommission: computedCommission,
        pendingDebtDriverPayout: computedPayout,
        paymentSettlement: {
          status: "client_debt_recorded",
          debtCents,
          pendingCommissionCents: Math.round(computedCommission * 100),
          pendingDriverPayoutCents: Math.round(computedPayout * 100),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
      } : {}),
      cancelledAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    };

    transaction.update(rideRef, rideUpdate);

    if (recordAsClientDebt && ride.clientId) {
      const userRef = db.collection("users").doc(ride.clientId);
      const debtRef = userRef.collection("debts").doc(rideId);
      transaction.set(userRef, {
        unpaidDebtCents: admin.firestore.FieldValue.increment(debtCents),
        unpaidDebtUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
      transaction.set(debtRef, {
        rideId,
        driverId,
        amountCents: debtCents,
        pendingDriverPayoutCents: Math.round(computedPayout * 100),
        pendingCommissionCents: Math.round(computedCommission * 100),
        reason: cancelReason || "Frais d'annulation (no-show espèces)",
        status: "unpaid",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }

    const dispatch = dispatchSnapshot.exists ? dispatchSnapshot.data() : {};
    if (dispatch.activeRideId === rideId) {
      transaction.set(dispatchRef, {
        activeRideId: null,
        queuedRideId: null,
        availabilityStatus: "online",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
    }
    return {
      rideId,
      status: "cancelled",
      cancellationFee,
      commissionRate,
      commissionAmount: recordAsClientDebt ? 0.0 : computedCommission,
      driverPayout: recordAsClientDebt ? 0.0 : computedPayout,
      recordedAsClientDebt: recordAsClientDebt,
      clientId: ride.clientId || null,
      debtCents,
    };
  }).then(async (res) => {
    if (res.recordedAsClientDebt && res.clientId) {
      try {
        await db.collection("notifications").add({
          type: "client_debt_created",
          severity: "medium",
          title: "Dette client enregistrée (no-show espèces)",
          body: `Course ${rideId.slice(0, 8)} : ${(res.debtCents / 100).toFixed(2)} € ajoutés en dette client.`,
          rideId,
          clientId: res.clientId,
          driverId,
          debtCents: res.debtCents,
          read: false,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      } catch (e) {
        console.error("client_debt_created notification failed:", e);
      }
    }
    return res;
  });
});

exports.clearClientDebt = onCall({ invoker: "public" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const db = admin.firestore();
  if (!(await isAuthorizedAdmin(request.auth, db))) {
    throw new HttpsError("permission-denied", "Action réservée aux administrateurs.");
  }
  const { clientId, action = "paid" } = request.data || {};
  if (typeof clientId !== "string" || !clientId || !["paid", "waive"].includes(action)) {
    throw new HttpsError("invalid-argument", "Paramètres invalides.");
  }

  const userRef = db.collection("users").doc(clientId);
  const debtsSnap = await userRef.collection("debts").where("status", "==", "unpaid").get();
  const batch = db.batch();
  let clearedCents = 0;

  for (const debtDoc of debtsSnap.docs) {
    const debt = debtDoc.data() || {};
    clearedCents += Number(debt.amountCents ?? 0);
    batch.update(debtDoc.ref, {
      status: action === "paid" ? "paid" : "waived",
      resolvedBy: request.auth.uid,
      resolvedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    if (debt.rideId) {
      const rideRef = db.collection("rides").doc(debt.rideId);
      const payoutEuros = action === "paid" ? Math.round(Number(debt.pendingDriverPayoutCents ?? 0)) / 100 : 0;
      const commEuros = action === "paid" ? Math.round(Number(debt.pendingCommissionCents ?? 0)) / 100 : 0;
      batch.set(rideRef, {
        commissionAmount: commEuros,
        driverPayout: payoutEuros,
        paymentSettlement: {
          status: action === "paid" ? "client_debt_settled" : "client_debt_waived",
          debtCents: Number(debt.amountCents ?? 0),
          resolvedBy: request.auth.uid,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });
    }
  }

  batch.set(userRef, {
    unpaidDebtCents: 0,
    unpaidDebtUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, { merge: true });

  await batch.commit();
  return { ok: true, clientId, action, clearedCents };
});

function haversineMeters(lat1, lng1, lat2, lng2) {
  const R = 6371000;
  const toRad = (deg) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(a));
}

function resolveVehicleIdFromRide(ride) {
  const raw = String(ride.vehicleId || ride.vehicleType || '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  if (raw.includes('elec')) return 'elec';
  if (raw.includes('van')) return 'van';
  if (raw.includes('premium') || raw.includes('berline')) return 'premium';
  if (raw.includes('confort')) return 'confort';
  return 'eco';
}

exports.completeDriverRide = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }

  const { rideId, waitTimeSeconds = 0, driverLat, driverLng } = request.data || {};
  if (typeof rideId !== "string" || !rideId ||
      !Number.isInteger(waitTimeSeconds) || waitTimeSeconds < 0 || waitTimeSeconds > 86400) {
    throw new HttpsError("invalid-argument", "Invalid ride completion data.");
  }

  const db = admin.firestore();
  const driverId = request.auth.uid;
  const rideRef = db.collection("rides").doc(rideId);
  const dispatchRef = db.collection("driver_dispatch").doc(driverId);
  const result = await db.runTransaction(async (transaction) => {
    const rideSnapshot = await transaction.get(rideRef);
    if (!rideSnapshot.exists) {
      throw new HttpsError("not-found", "Ride not found.");
    }

    const ride = rideSnapshot.data();
    if (ride.driverId !== driverId) {
      throw new HttpsError("permission-denied", "This ride belongs to another driver.");
    }
    if (ride.status === "completed") {
      return {
        finalPrice: ride.finalPrice,
        driverPayout: ride.driverPayout,
        alreadyCompleted: true,
        nextRideId: ride.nextRideId || null,
      };
    }
    if (ride.status !== "in_progress") {
      throw new HttpsError("failed-precondition", "Only an active ride can be completed.");
    }

    const dispatchSnapshot = await transaction.get(dispatchRef);
    const dispatch = dispatchSnapshot.exists ? dispatchSnapshot.data() : {};
    if (dispatch.activeRideId && dispatch.activeRideId !== rideId) {
      throw new HttpsError("failed-precondition", "Another ride is registered as active.");
    }
    const queuedRideId = dispatch.queuedRideId || null;
    const queuedRideRef = queuedRideId ? db.collection("rides").doc(queuedRideId) : null;
    const [queuedRideSnapshot, locationSnapshot, pricingSnapshot] = await Promise.all([
      queuedRideRef ? transaction.get(queuedRideRef) : Promise.resolve(null),
      transaction.get(db.collection("driver_locations").doc(driverId)),
      transaction.get(db.collection("config").doc("pricing")),
    ]);
    const queuedRide = queuedRideSnapshot?.exists ? queuedRideSnapshot.data() : null;
    const nextRideId = queuedRide
      && queuedRide.status === "accepted"
      && queuedRide.driverId === driverId
      && queuedRide.driverIsFinishingRide === true
      && queuedRide.queuedForRideId === rideId
      ? queuedRideId
      : null;

    const clientPrice = Number(ride.price);
    if (!Number.isFinite(clientPrice) || clientPrice < 0 || clientPrice > 10000) {
      throw new HttpsError("failed-precondition", "The ride price is invalid.");
    }
    const rawBasePrice = Number(ride.basePrice);
    const hasPromoDiscount = Number(ride.promoDiscount ?? 0) > 0;
    const basePriceBeforePromo =
      hasPromoDiscount && Number.isFinite(rawBasePrice) && rawBasePrice >= clientPrice
        ? rawBasePrice
        : clientPrice;

    let commissionRate = 0.15;
    let freeWaitMinutes = 2;
    let waitFeePerMinute = 0.50;
    if (pricingSnapshot.exists) {
      const pricing = pricingSnapshot.data();
      const configuredRate = Number(pricing.commission ?? 15) / 100;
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
    // Client pays price (after promo) + waitFee; driver payout is computed on basePrice (before promo)
    // so promotional discounts are 100% funded by GMH and never deducted from the driver.
    const finalPrice = Math.round((clientPrice + waitFee) * 100) / 100;
    const baseFinalPrice = Math.round((basePriceBeforePromo + waitFee) * 100) / 100;
    const gmhPromoSubsidy = Math.max(0, Math.round((baseFinalPrice - finalPrice) * 100) / 100);

    // Guarantee ARPE minimum net payout of 9.00 € per ride whenever gross >= 9.00 €.
    let commissionAmount = Math.round(baseFinalPrice * commissionRate * 100) / 100;
    let driverPayout = Math.round((baseFinalPrice - commissionAmount) * 100) / 100;
    if (!ride.groupId && baseFinalPrice >= 9.0 && driverPayout < 9.0) {
      driverPayout = 9.0;
      commissionAmount = Math.round((baseFinalPrice - driverPayout) * 100) / 100;
    }
    const netPlatformCommission = Math.round((commissionAmount - gmhPromoSubsidy) * 100) / 100;

    // Safety check: > 200m from destination OR ride duration < 60s
    const location = locationSnapshot.data() || {};
    const finalLat = Number.isFinite(Number(driverLat))
      ? Number(driverLat)
      : Number.isFinite(Number(location.latitude))
        ? Number(location.latitude)
        : Number(ride.driverLat);
    const finalLng = Number.isFinite(Number(driverLng))
      ? Number(driverLng)
      : Number.isFinite(Number(location.longitude))
        ? Number(location.longitude)
        : Number(ride.driverLng);
    const destLat = Number(ride.destinationLat ?? ride.destination?.lat ?? ride.dropoff?.lat);
    const destLng = Number(ride.destinationLng ?? ride.destination?.lng ?? ride.dropoff?.lng);

    let dropoffDistanceMeters = null;
    if (Number.isFinite(finalLat) && Number.isFinite(finalLng) &&
        Number.isFinite(destLat) && Number.isFinite(destLng)) {
      dropoffDistanceMeters = Math.round(haversineMeters(finalLat, finalLng, destLat, destLng));
    }

    let rideDurationSeconds = null;
    if (ride.startedAt && typeof ride.startedAt.toMillis === "function") {
      rideDurationSeconds = Math.max(0, Math.round((Date.now() - ride.startedAt.toMillis()) / 1000));
    }

    const farFromDropoff = dropoffDistanceMeters !== null && dropoffDistanceMeters > 200;
    const earlyCompletion = rideDurationSeconds !== null && rideDurationSeconds < 60;
    const safetyCheckRequired = farFromDropoff || earlyCompletion;
    const safetyCheckReason = farFromDropoff && earlyCompletion
      ? "both"
      : farFromDropoff
        ? "dropoff_distance"
        : earlyCompletion
          ? "early_completion"
          : null;

    transaction.update(rideRef, {
      status: "completed",
      finalPrice,
      baseFinalPrice,
      originalFinalPrice: finalPrice,
      originalGmhPromoSubsidy: gmhPromoSubsidy,
      gmhPromoSubsidy,
      waitTimeSeconds,
      commissionRate,
      commissionAmount,
      netPlatformCommission,
      driverPayout,
      completedAt: admin.firestore.FieldValue.serverTimestamp(),
      nextRideId,
      safetyCheckRequired,
      safetyCheckReason,
      safetyCheckStatus: safetyCheckRequired ? "pending_admin_review" : "none",
      paymentReviewStatus: safetyCheckRequired ? "pending_admin_review" : "approved_full",
      dropoffDistanceMeters,
      rideDurationSeconds,
    });
    if (nextRideId && queuedRideRef) {
      const nextRideUpdate = {
        driverIsFinishingRide: false,
        queuedForRideId: null,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      if (Number.isFinite(Number(location.latitude))
          && Number.isFinite(Number(location.longitude))) {
        nextRideUpdate.driverLat = Number(location.latitude);
        nextRideUpdate.driverLng = Number(location.longitude);
      }
      transaction.update(queuedRideRef, nextRideUpdate);
    }
    transaction.set(dispatchRef, {
      activeRideId: nextRideId,
      queuedRideId: null,
      availabilityStatus: nextRideId ? "busy_to_pickup" : "online",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    return {
      finalPrice,
      driverPayout,
      alreadyCompleted: false,
      nextRideId,
      safetyCheckRequired,
      safetyCheckReason,
      dropoffDistanceMeters,
      rideDurationSeconds,
      clientId: ride.clientId || null,
    };
  });

  if (result.safetyCheckRequired && !result.alreadyCompleted && result.clientId) {
    try {
      const clientSnap = await db.collection("users").doc(result.clientId).get();
      const token = clientSnap.data()?.fcmToken;
      if (token) {
        await sendFcmNotification({
          tokenEntries: [{ collection: "users", docId: result.clientId, token }],
          title: "Vérification de sécurité GMH VTC",
          body: "Votre course vient de se terminer. Ouvrez l'application pour confirmer que tout s'est bien passé.",
          data: {
            type: "safety_check_required",
            rideId,
          },
        });
      }
    } catch (e) {
      console.error("safety_check_required FCM failed:", e);
    }
  }

  return result;
});

exports.submitRideSafetyCheck = onCall({ invoker: "public" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const { rideId, role, status, incidentType = "", note = "" } = request.data || {};
  if (typeof rideId !== "string" || !rideId ||
      !["driver", "client"].includes(role) ||
      !["ok", "incident"].includes(status)) {
    throw new HttpsError("invalid-argument", "Invalid safety check payload.");
  }

  const db = admin.firestore();
  const uid = request.auth.uid;
  const rideRef = db.collection("rides").doc(rideId);
  const rideSnap = await rideRef.get();
  if (!rideSnap.exists) {
    throw new HttpsError("not-found", "Ride not found.");
  }
  const ride = rideSnap.data() || {};
  if (role === "driver" && ride.driverId !== uid) {
    throw new HttpsError("permission-denied", "Not your ride.");
  }
  if (role === "client" && ride.clientId !== uid) {
    throw new HttpsError("permission-denied", "Not your ride.");
  }

  const safeIncidentType = String(incidentType || "").trim().slice(0, 120);
  const safeNote = String(note || "").trim().slice(0, 500);
  const fieldName = role === "driver" ? "safetyCheckDriverResponse" : "safetyCheckClientResponse";

  const responsePayload = {
    status,
    incidentType: status === "incident" ? safeIncidentType : null,
    note: status === "incident" ? safeNote : null,
    submittedAt: admin.firestore.FieldValue.serverTimestamp(),
  };

  let resolvedStatus = "pending_admin_review";
  await db.runTransaction(async (transaction) => {
    const snap = await transaction.get(rideRef);
    const current = snap.data() || {};
    const driverResp = role === "driver" ? responsePayload : current.safetyCheckDriverResponse;
    const clientResp = role === "client" ? responsePayload : current.safetyCheckClientResponse;
    const bothOk = driverResp?.status === "ok" && clientResp?.status === "ok";
    resolvedStatus = bothOk ? "resolved_ok" : "pending_admin_review";
    transaction.update(rideRef, {
      [fieldName]: responsePayload,
      safetyCheckStatus: resolvedStatus,
      paymentReviewStatus: bothOk ? "approved_full" : "pending_admin_review",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });

  if (status === "incident") {
    const roleLabel = role === "driver" ? "Chauffeur" : "Client";
    await db.collection("notifications").add({
      type: "safety_incident",
      severity: "high",
      title: `Incident signalé (${roleLabel})`,
      body: `Course ${rideId.slice(0, 8)} : ${safeIncidentType || "Autre"}${safeNote ? ` — ${safeNote}` : ""}`,
      rideId,
      reportedBy: uid,
      reportedRole: role,
      incidentType: safeIncidentType || "Autre",
      note: safeNote,
      read: false,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }

  return { ok: true, rideId, role, status, safetyCheckStatus: resolvedStatus };
});

exports.autoResolvePendingSafetyChecks = onSchedule("every 60 minutes", async () => {
  const db = admin.firestore();
  const cutoffMs = Date.now() - 24 * 60 * 60 * 1000;
  const snap = await db.collection("rides")
    .where("status", "==", "completed")
    .where("paymentReviewStatus", "==", "pending_admin_review")
    .limit(100)
    .get();

  let resolvedCount = 0;
  for (const docSnap of snap.docs) {
    const ride = docSnap.data() || {};
    const completedMs = ride.completedAt?.toMillis?.();
    if (!Number.isFinite(completedMs) || completedMs > cutoffMs) continue;
    const driverOk = ride.safetyCheckDriverResponse?.status === "ok";
    const clientReportedIncident = ride.safetyCheckClientResponse?.status === "incident";
    if (!driverOk || clientReportedIncident) continue;

    await docSnap.ref.update({
      safetyCheckStatus: "auto_resolved_24h",
      paymentReviewStatus: "approved_full",
      autoResolvedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    resolvedCount += 1;
  }
  if (resolvedCount > 0) {
    console.log(`autoResolvePendingSafetyChecks: auto-approved ${resolvedCount} ride(s) after 24h.`);
  }
});

exports.resolveRidePaymentReview = onCall({ invoker: "public" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const { rideId, decision } = request.data || {};
  if (typeof rideId !== "string" || !rideId || !["full", "half", "none"].includes(decision)) {
    throw new HttpsError("invalid-argument", "Décision de paiement invalide.");
  }

  const db = admin.firestore();
  const uid = request.auth.uid;
  if (!(await isAuthorizedAdmin(request.auth, db))) {
    throw new HttpsError("permission-denied", "Action réservée aux administrateurs.");
  }

  const factorMap = { full: 1.0, half: 0.5, none: 0.0 };
  const statusMap = {
    full: "approved_full",
    half: "approved_half",
    none: "rejected_none",
  };
  const factor = factorMap[decision];
  const paymentReviewStatus = statusMap[decision];

  const rideRef = db.collection("rides").doc(rideId);
  return db.runTransaction(async (transaction) => {
    const snap = await transaction.get(rideRef);
    if (!snap.exists) {
      throw new HttpsError("not-found", "Course introuvable.");
    }
    const ride = snap.data() || {};
    const settledStatus = ride.paymentSettlement?.status;
    if (["transferred", "offset_by_cash_commission", "cancelled_by_admin"].includes(settledStatus)) {
      throw new HttpsError("failed-precondition", "Cette course a déjà été réglée sur Stripe.");
    }

    const baseFinal = Number(ride.originalFinalPrice ?? ride.finalPrice ?? ride.price ?? 0);
    const origSubsidy = Number(ride.originalGmhPromoSubsidy ?? ride.gmhPromoSubsidy ?? 0);
    const commissionRate = Number.isFinite(Number(ride.commissionRate))
      ? Number(ride.commissionRate)
      : 0.15;
    const adjustedPrice = Math.round(baseFinal * factor * 100) / 100;
    const adjustedSubsidy = Math.round(origSubsidy * factor * 100) / 100;
    const adjustedGross = Math.round((adjustedPrice + adjustedSubsidy) * 100) / 100;
    const commissionAmount = Math.round(adjustedGross * commissionRate * 100) / 100;
    const driverPayout = Math.round((adjustedGross - commissionAmount) * 100) / 100;
    const netPlatformCommission = Math.round((commissionAmount - adjustedSubsidy) * 100) / 100;

    transaction.update(rideRef, {
      originalFinalPrice: baseFinal,
      originalGmhPromoSubsidy: origSubsidy,
      finalPrice: adjustedPrice,
      baseFinalPrice: adjustedGross,
      gmhPromoSubsidy: adjustedSubsidy,
      commissionAmount,
      netPlatformCommission,
      driverPayout,
      safetyCheckStatus: "resolved_by_admin",
      paymentReviewStatus,
      reviewedBy: uid,
      reviewedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    return {
      rideId,
      decision,
      paymentReviewStatus,
      finalPrice: adjustedPrice,
      commissionAmount,
      driverPayout,
    };
  });
});

async function getCoveredCardCents(stripe, ride) {
  if (!stripe || ride.paymentMethod === "Espèces" || !ride.paymentIntentId) {
    return Math.round(Number(ride.price ?? 0) * 100);
  }
  const extraIds = Array.isArray(ride.extraPaymentIntentIds) ? ride.extraPaymentIntentIds : [];
  const ids = [...new Set([ride.paymentIntentId, ...extraIds, ride.balancePaymentIntentId].filter(Boolean))];
  let covered = 0;
  for (const id of ids) {
    try {
      const intent = await stripe.paymentIntents.retrieve(id);
      if (intent.status === "requires_capture") {
        covered += Number(intent.amount_capturable ?? intent.amount ?? 0);
      } else if (intent.status === "succeeded") {
        covered += Number(intent.amount_received ?? intent.amount ?? 0);
      }
    } catch (e) {
      console.warn("getCoveredCardCents retrieve warning:", id, e?.message);
    }
  }
  return covered;
}

async function resolveRideOriginalPromo(db, ride) {
  if (ride.promoId) {
    try {
      const promoSnap = await db.collection("promo_codes").doc(ride.promoId).get();
      if (promoSnap.exists) {
        const d = promoSnap.data() || {};
        return {
          discountPercent: Number(d.discountPercent ?? 0),
          discountFixed: Number(d.discountFixed ?? 0),
        };
      }
    } catch (_) {
      // Fallback below
    }
  }
  const discount = Number(ride.promoDiscount ?? 0);
  if (Number.isFinite(discount) && discount > 0) {
    return { discountPercent: 0, discountFixed: discount };
  }
  return null;
}

async function computeDestinationChangeQuote(db, ride, destination, stripe = null) {
  const destLat = Number(destination?.lat);
  const destLng = Number(destination?.lng);
  const destAddress = String(destination?.address || "").trim().slice(0, 240);
  if (!Number.isFinite(destLat) || !Number.isFinite(destLng) || !destAddress) {
    throw new HttpsError("invalid-argument", "Destination invalide.");
  }
  const pickupLat = Number(ride.pickupLat ?? ride.pickup?.lat);
  const pickupLng = Number(ride.pickupLng ?? ride.pickup?.lng);
  if (!Number.isFinite(pickupLat) || !Number.isFinite(pickupLng)) {
    throw new HttpsError("failed-precondition", "Point de départ introuvable.");
  }

  const route = await routeGeometry([
    { lat: pickupLat, lng: pickupLng },
    { lat: destLat, lng: destLng },
  ]);
  const { calculateQuote, resolveVehicles } = require("./pricing");
  const pricingSnap = await db.collection("config").doc("pricing").get();
  const config = pricingSnap.exists ? pricingSnap.data() || {} : {};
  const vehicles = resolveVehicles(config);
  const vehicleId = resolveVehicleIdFromRide(ride);
  const promo = await resolveRideOriginalPromo(db, ride);
  const originalSurge = Number.isFinite(Number(ride.surge)) && Number(ride.surge) >= 1
    ? Number(ride.surge)
    : undefined;

  const quote = calculateQuote({
    vehicles,
    vehicleId: vehicles.some((v) => v.id === vehicleId) ? vehicleId : "eco",
    distanceKm: route.distanceKm,
    durationMinutes: route.durationMinutes,
    passengers: Math.max(1, Math.floor(Number(ride.passengers ?? 1))),
    promo,
    surgeOverride: originalSurge,
    now: new Date(),
  });

  const oldPrice = Number(ride.price ?? 0);
  const newPrice = Math.round((quote.priceCents / 100) * 100) / 100;
  const isCardRide = ride.paymentMethod !== "Espèces" && Boolean(ride.paymentIntentId);
  const coveredCents = isCardRide
    ? await getCoveredCardCents(stripe, ride)
    : quote.priceCents;
  const extraCentsToPay = isCardRide ? Math.max(0, quote.priceCents - coveredCents) : 0;

  return {
    oldPrice,
    newPrice,
    basePrice: Math.round((quote.basePriceCents / 100) * 100) / 100,
    promoDiscount: Math.round((quote.promoDiscountCents / 100) * 100) / 100,
    priceDiff: Math.round((newPrice - oldPrice) * 100) / 100,
    distanceKm: Math.round(route.distanceKm * 100) / 100,
    durationMins: Math.max(1, Math.round(route.durationMinutes)),
    destinationAddress: destAddress,
    destinationLat: destLat,
    destinationLng: destLng,
    points: route.points,
    coveredCents,
    extraCentsToPay,
    requiresExtraPayment: extraCentsToPay > 0,
  };
}

exports.previewRideDestinationChange = onCall({ secrets: [stripeSecretKey], invoker: "public" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const { rideId, destination } = request.data || {};
  if (typeof rideId !== "string" || !rideId) {
    throw new HttpsError("invalid-argument", "Ride ID required.");
  }
  const db = admin.firestore();
  const rideSnap = await db.collection("rides").doc(rideId).get();
  if (!rideSnap.exists) {
    throw new HttpsError("not-found", "Course introuvable.");
  }
  const ride = rideSnap.data() || {};
  if (ride.clientId !== request.auth.uid) {
    throw new HttpsError("permission-denied", "Cette course ne vous appartient pas.");
  }
  if (!["accepted", "arrived", "in_progress"].includes(ride.status)) {
    throw new HttpsError("failed-precondition", "La destination ne peut plus être modifiée.");
  }
  const stripe = ride.paymentMethod !== "Espèces" && ride.paymentIntentId ? getStripe() : null;
  return computeDestinationChangeQuote(db, ride, destination, stripe);
});

exports.createDestinationChangePayment = onCall({ secrets: [stripeSecretKey], invoker: "public" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const { rideId, destination, platform = "mobile", returnUrl } = request.data || {};
  if (typeof rideId !== "string" || !rideId) {
    throw new HttpsError("invalid-argument", "Ride ID required.");
  }
  const db = admin.firestore();
  const rideSnap = await db.collection("rides").doc(rideId).get();
  if (!rideSnap.exists) {
    throw new HttpsError("not-found", "Course introuvable.");
  }
  const ride = rideSnap.data() || {};
  if (ride.clientId !== request.auth.uid) {
    throw new HttpsError("permission-denied", "Cette course ne vous appartient pas.");
  }
  if (!["accepted", "arrived", "in_progress"].includes(ride.status)) {
    throw new HttpsError("failed-precondition", "La destination ne peut plus être modifiée.");
  }
  if (ride.paymentMethod === "Espèces" || !ride.paymentIntentId) {
    return { extraCentsToPay: 0, requiresExtraPayment: false };
  }

  const stripe = getStripe();
  const calc = await computeDestinationChangeQuote(db, ride, destination, stripe);
  if (calc.extraCentsToPay < 50) {
    // Stripe minimum charge is 50 cents EUR.
    return { extraCentsToPay: 0, requiresExtraPayment: false };
  }

  const customer = await getOrCreateStripeCustomer(stripe, request.auth.uid, request.auth.token.email);

  if (platform === "web") {
    const returnBase = resolveWebReturnBase(returnUrl);
    const session = await stripe.checkout.sessions.create({
      mode: "payment",
      customer: customer.id,
      line_items: [{
        price_data: {
          currency: "eur",
          unit_amount: calc.extraCentsToPay,
          product_data: {
            name: "Supplément changement de destination — GMH VTC",
            description: calc.destinationAddress,
          },
        },
        quantity: 1,
      }],
      payment_intent_data: {
        capture_method: "manual",
        metadata: {
          userId: request.auth.uid,
          rideId,
          purpose: "destination_change",
        },
      },
      metadata: {
        userId: request.auth.uid,
        rideId,
        purpose: "destination_change",
      },
      success_url: `${returnBase}?dest_checkout=success&session_id={CHECKOUT_SESSION_ID}`,
      cancel_url: `${returnBase}?dest_checkout=cancel`,
    });
    return {
      requiresExtraPayment: true,
      extraCentsToPay: calc.extraCentsToPay,
      url: session.url,
      sessionId: session.id,
    };
  }

  const intent = await stripe.paymentIntents.create({
    amount: calc.extraCentsToPay,
    currency: "eur",
    customer: customer.id,
    capture_method: "manual",
    automatic_payment_methods: { enabled: true },
    metadata: {
      userId: request.auth.uid,
      rideId,
      purpose: "destination_change",
    },
  });
  const ephemeralKey = await stripe.ephemeralKeys.create(
    { customer: customer.id },
    { apiVersion: "2023-10-16" },
  );

  return {
    requiresExtraPayment: true,
    extraCentsToPay: calc.extraCentsToPay,
    clientSecret: intent.client_secret,
    paymentIntentId: intent.id,
    customer: customer.id,
    ephemeralKey: ephemeralKey.secret,
  };
});

exports.confirmRideDestinationChange = onCall({ secrets: [stripeSecretKey], invoker: "public" }, async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const { rideId, destination, extraPaymentIntentId, checkoutSessionId } = request.data || {};
  if (typeof rideId !== "string" || !rideId) {
    throw new HttpsError("invalid-argument", "Ride ID required.");
  }
  const db = admin.firestore();
  const rideRef = db.collection("rides").doc(rideId);
  const rideSnap = await rideRef.get();
  if (!rideSnap.exists) {
    throw new HttpsError("not-found", "Course introuvable.");
  }
  const ride = rideSnap.data() || {};
  if (ride.clientId !== request.auth.uid) {
    throw new HttpsError("permission-denied", "Cette course ne vous appartient pas.");
  }
  if (!["accepted", "arrived", "in_progress"].includes(ride.status)) {
    throw new HttpsError("failed-precondition", "La destination ne peut plus être modifiée.");
  }

  const isCardRide = ride.paymentMethod !== "Espèces" && Boolean(ride.paymentIntentId);
  const stripe = isCardRide ? getStripe() : null;
  const calc = await computeDestinationChangeQuote(db, ride, destination, stripe);

  let verifiedExtraPiId = null;
  if (isCardRide && calc.extraCentsToPay >= 50) {
    let piId = typeof extraPaymentIntentId === "string" ? extraPaymentIntentId : null;
    if (!piId && typeof checkoutSessionId === "string" && checkoutSessionId) {
      const session = await stripe.checkout.sessions.retrieve(checkoutSessionId);
      if (session.metadata?.userId !== request.auth.uid || session.metadata?.rideId !== rideId) {
        throw new HttpsError("permission-denied", "Session de paiement invalide.");
      }
      piId = typeof session.payment_intent === "string"
        ? session.payment_intent
        : session.payment_intent?.id || null;
    }
    if (!piId) {
      throw new HttpsError(
        "failed-precondition",
        "Veuillez autoriser le supplément par carte avant de confirmer la nouvelle destination.",
      );
    }
    const intent = await stripe.paymentIntents.retrieve(piId);
    if (intent.metadata?.userId && intent.metadata.userId !== request.auth.uid) {
      throw new HttpsError("permission-denied", "Paiement complémentaire non autorisé.");
    }
    if (!["requires_capture", "succeeded"].includes(intent.status) || intent.currency !== "eur") {
      throw new HttpsError("failed-precondition", "L'autorisation du supplément n'a pas été confirmée.");
    }
    const intentCents = intent.status === "requires_capture"
      ? Number(intent.amount_capturable ?? intent.amount ?? 0)
      : Number(intent.amount_received ?? intent.amount ?? 0);
    if (intentCents < calc.extraCentsToPay) {
      throw new HttpsError("failed-precondition", "Le montant autorisé est insuffisant pour ce trajet.");
    }
    verifiedExtraPiId = intent.id;
  }

  const previousAddress = ride.destinationAddress || ride.destination?.address || "";

  await rideRef.update({
    previousPrice: calc.oldPrice,
    previousDestinationAddress: previousAddress,
    destination: {
      lat: calc.destinationLat,
      lng: calc.destinationLng,
      address: calc.destinationAddress,
    },
    dropoff: {
      lat: calc.destinationLat,
      lng: calc.destinationLng,
      address: calc.destinationAddress,
    },
    destinationAddress: calc.destinationAddress,
    destinationLat: calc.destinationLat,
    destinationLng: calc.destinationLng,
    price: calc.newPrice,
    basePrice: calc.basePrice,
    promoDiscount: calc.promoDiscount,
    distanceKm: calc.distanceKm,
    durationMins: calc.durationMins,
    ...(verifiedExtraPiId ? {
      extraPaymentIntentIds: admin.firestore.FieldValue.arrayUnion(verifiedExtraPiId),
    } : {}),
    destinationChangeCount: admin.firestore.FieldValue.increment(1),
    destinationChangedAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  if (ride.driverId) {
    try {
      const driverSnap = await db.collection("drivers").doc(ride.driverId).get();
      const token = driverSnap.data()?.fcmToken;
      if (token) {
        await sendFcmNotification({
          tokenEntries: [{ collection: "drivers", docId: ride.driverId, token }],
          title: "Destination modifiée",
          body: `${calc.destinationAddress} — Nouveau tarif : ${calc.newPrice.toFixed(2)} €`,
          data: {
            type: "destination_changed",
            rideId,
            newPrice: String(calc.newPrice),
          },
        });
      }
    } catch (e) {
      console.error("destination_changed FCM failed:", e);
    }
  }

  return calc;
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

exports.claimDailyQuestBonus = onCall({ secrets: [stripeSecretKey] }, async (request) => {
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

  const driverData = driverSnap.data() || {};
  const driverName = `${driverData.firstName || ""} ${driverData.lastName || ""}`.trim()
    || driverData.email
    || "";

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
      driverName,
      clientName: "Système — Quête journalière",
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
      paymentSettlement: {
        status: "bonus_manual",
        payout: Math.round(bonus * 100),
      },
    });
    return { awarded: true, bonus, completedCount, target };
  });

  if (outcome.awarded && driverData.stripeAccountId) {
    const bonusCents = Math.round(outcome.bonus * 100);
    if (Number.isSafeInteger(bonusCents) && bonusCents > 0) {
      try {
        const stripe = getStripe();
        const transfer = await stripe.transfers.create(
          {
            amount: bonusCents,
            currency: "eur",
            destination: driverData.stripeAccountId,
            transfer_group: bonusRideRef.id,
            metadata: {
              type: "daily_quest_bonus",
              driverId: uid,
              questDate: todayKey,
            },
          },
          { idempotencyKey: `quest-bonus-${uid}-${todayKey}` },
        );
        await bonusRideRef.update({
          stripeTransferId: transfer.id,
          paymentSettlement: {
            status: "transferred",
            payout: bonusCents,
            transferIds: [transfer.id],
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
        });
        return { ...outcome, stripeTransferId: transfer.id, payoutStatus: "transferred" };
      } catch (err) {
        console.warn("Daily quest Stripe transfer failed, falling back to manual:", err?.message);
        await bonusRideRef.update({
          paymentSettlement: {
            status: "bonus_manual",
            payout: bonusCents,
            reason: "stripe_transfer_failed",
            error: String(err?.message || err).slice(0, 200),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          },
        });
        return { ...outcome, payoutStatus: "bonus_manual" };
      }
    }
  }

  return outcome;
});
