const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { setGlobalOptions } = require("firebase-functions/v2");
const admin = require("firebase-admin");
const {
  isAuthorizedAdmin,
  normalizeEmail,
  normalizeString,
  generateTemporaryPassword,
  buildDriverProfile,
  buildClientProfile,
} = require("./adminUsers");

setGlobalOptions({ region: "europe-west1" });
admin.initializeApp();

function mapAuthError(error) {
  switch (error?.code) {
    case "auth/email-already-exists":
      return new HttpsError("already-exists", "Cette adresse e-mail est déjà utilisée par un autre compte.");
    case "auth/invalid-email":
      return new HttpsError("invalid-argument", "Adresse e-mail invalide.");
    case "auth/invalid-password":
      return new HttpsError("invalid-argument", "Le mot de passe doit contenir au moins 6 caractères.");
    case "auth/invalid-phone-number":
      return new HttpsError("invalid-argument", "Numéro de téléphone invalide.");
    case "auth/user-not-found":
      return new HttpsError("not-found", "Utilisateur introuvable dans Firebase Auth.");
    default:
      return new HttpsError("internal", error?.message || "Erreur serveur lors de la gestion du compte.");
  }
}

async function requireAdmin(request) {
  const db = admin.firestore();
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  if (!(await isAuthorizedAdmin(request.auth, db))) {
    throw new HttpsError("permission-denied", "Administrator access required.");
  }
  return db;
}

async function writeAuditLog(db, auth, action, targetType, targetId, details = {}) {
  try {
    await db.collection("audit_logs").add({
      action,
      targetType,
      targetId: targetId || "",
      details,
      adminUid: auth?.uid || "",
      adminEmail: auth?.token?.email || "",
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  } catch (error) {
    console.error("Failed to write audit log:", error);
  }
}

function collectTokenEntries(collectionName, docId, data, bucket) {
  if (!data) return;
  if (typeof data.fcmToken === "string" && data.fcmToken.trim()) {
    const token = data.fcmToken.trim();
    if (!bucket.has(token)) {
      bucket.set(token, { collectionName, docId, field: "fcmToken" });
    }
  }
  if (Array.isArray(data.fcmTokens)) {
    for (const raw of data.fcmTokens) {
      if (typeof raw === "string" && raw.trim()) {
        const token = raw.trim();
        if (!bucket.has(token)) {
          bucket.set(token, { collectionName, docId, field: "fcmTokens" });
        }
      }
    }
  }
}

const INVALID_TOKEN_CODES = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);

async function cleanupInvalidTokens(db, entries) {
  if (!entries.length) return 0;
  let cleaned = 0;
  for (let i = 0; i < entries.length; i += 400) {
    const batch = db.batch();
    for (const item of entries.slice(i, i + 400)) {
      const ref = db.collection(item.collectionName).doc(item.docId);
      if (item.field === "fcmToken") {
        batch.set(ref, { fcmToken: admin.firestore.FieldValue.delete() }, { merge: true });
      } else {
        batch.set(ref, { fcmTokens: admin.firestore.FieldValue.arrayRemove(item.token) }, { merge: true });
      }
      cleaned++;
    }
    await batch.commit().catch((err) => {
      console.error("Failed to cleanup stale FCM tokens:", err);
    });
  }
  return cleaned;
}

function matchesZone(data, zoneFilter) {
  if (!zoneFilter) return true;
  const target = zoneFilter.toLowerCase();
  const zones = Array.isArray(data.workingZone)
    ? data.workingZone
    : typeof data.workingZone === "string"
      ? [data.workingZone]
      : [];
  const city = typeof data.homeCity === "string" ? data.homeCity : "";
  return zones.some((z) => String(z).toLowerCase().includes(target)) ||
    city.toLowerCase().includes(target);
}

exports.adminCreateUser = onCall(async (request) => {
  const db = await requireAdmin(request);

  const data = request.data || {};
  const userType = data.userType;
  if (userType !== "driver" && userType !== "client") {
    throw new HttpsError("invalid-argument", "userType must be 'driver' or 'client'.");
  }

  const email = normalizeEmail(data.email);
  if (!email) {
    throw new HttpsError("invalid-argument", "Adresse e-mail invalide ou manquante.");
  }

  const firstName = normalizeString(data.firstName, 120);
  const lastName = normalizeString(data.lastName, 120);
  if (!firstName && !lastName) {
    throw new HttpsError("invalid-argument", "Le prénom ou le nom est requis.");
  }

  const providedPassword = typeof data.password === "string" ? data.password.trim() : "";
  if (providedPassword && providedPassword.length < 6) {
    throw new HttpsError("invalid-argument", "Le mot de passe doit contenir au moins 6 caractères.");
  }
  const passwordGenerated = !providedPassword;
  const password = providedPassword || generateTemporaryPassword();
  const displayName = [firstName, lastName].filter(Boolean).join(" ");
  const emailVerified = data.emailVerified === true;

  let userRecord;
  try {
    userRecord = await admin.auth().createUser({
      email,
      password,
      displayName,
      emailVerified,
    });
  } catch (error) {
    throw mapAuthError(error);
  }

  const uid = userRecord.uid;
  const timestamp = admin.firestore.FieldValue.serverTimestamp();

  try {
    if (userType === "driver") {
      const { profile, publicProfile } = buildDriverProfile(data, { isCreate: true, email, timestamp });
      const batch = db.batch();
      batch.set(db.collection("drivers").doc(uid), profile, { merge: true });
      batch.set(db.collection("driver_public").doc(uid), publicProfile, { merge: true });
      await batch.commit();
    } else {
      const profile = buildClientProfile(data, { isCreate: true, uid, email, timestamp });
      await db.collection("users").doc(uid).set(profile, { merge: true });
    }
  } catch (error) {
    await admin.auth().deleteUser(uid).catch((cleanupErr) => {
      console.error("Failed to rollback created auth user:", uid, cleanupErr);
    });
    console.error("Failed to create Firestore profile for user:", uid, error);
    throw new HttpsError("internal", "Erreur lors de l'enregistrement du profil Firestore.");
  }

  await writeAuditLog(db, request.auth, `${userType}_created`, userType, uid, {
    email,
    name: displayName,
  });

  return {
    uid,
    email,
    userType,
    passwordGenerated,
    ...(passwordGenerated ? { temporaryPassword: password } : {}),
  };
});

exports.adminUpdateUser = onCall(async (request) => {
  const db = await requireAdmin(request);

  const data = request.data || {};
  const userType = data.userType;
  const uid = normalizeString(data.uid, 128);
  if ((userType !== "driver" && userType !== "client") || !uid) {
    throw new HttpsError("invalid-argument", "userType and uid are required.");
  }

  const email = normalizeEmail(data.email);
  if (!email) {
    throw new HttpsError("invalid-argument", "Adresse e-mail invalide ou manquante.");
  }

  const firstName = normalizeString(data.firstName, 120);
  const lastName = normalizeString(data.lastName, 120);
  const providedPassword = typeof data.password === "string" ? data.password.trim() : "";
  if (providedPassword && providedPassword.length < 6) {
    throw new HttpsError("invalid-argument", "Le mot de passe doit contenir au moins 6 caractères.");
  }

  const authUpdate = {
    email,
    displayName: [firstName, lastName].filter(Boolean).join(" "),
  };
  if (typeof data.emailVerified === "boolean") {
    authUpdate.emailVerified = data.emailVerified;
  }
  if (providedPassword) {
    authUpdate.password = providedPassword;
  }

  let authSynced = true;
  let authWarning = null;
  try {
    await admin.auth().updateUser(uid, authUpdate);
  } catch (error) {
    if (error?.code === "auth/user-not-found") {
      authSynced = false;
      authWarning = "Aucun compte Firebase Auth trouvé pour cet identifiant : seul le profil Firestore a été mis à jour.";
    } else {
      throw mapAuthError(error);
    }
  }

  const timestamp = admin.firestore.FieldValue.serverTimestamp();
  try {
    if (userType === "driver") {
      const { profile, publicProfile } = buildDriverProfile(data, { isCreate: false, email, timestamp });
      const batch = db.batch();
      batch.set(db.collection("drivers").doc(uid), profile, { merge: true });
      batch.set(db.collection("driver_public").doc(uid), publicProfile, { merge: true });
      await batch.commit();
    } else {
      const profile = buildClientProfile(data, { isCreate: false, uid, email, timestamp });
      await db.collection("users").doc(uid).set(profile, { merge: true });
    }
  } catch (error) {
    console.error("Failed to update Firestore profile for user:", uid, error);
    throw new HttpsError("internal", "Erreur lors de la mise à jour du profil Firestore.");
  }

  await writeAuditLog(db, request.auth, `${userType}_updated`, userType, uid, {
    email,
    passwordChanged: Boolean(providedPassword),
    authSynced,
  });

  return {
    uid,
    email,
    userType,
    authSynced,
    ...(authWarning ? { authWarning } : {}),
  };
});

exports.adminSetUserDisabled = onCall(async (request) => {
  const db = await requireAdmin(request);
  const { userType, uid, disabled } = request.data || {};
  if ((userType !== "driver" && userType !== "client") || !uid || typeof disabled !== "boolean") {
    throw new HttpsError("invalid-argument", "userType, uid et disabled sont requis.");
  }

  let authSynced = true;
  try {
    await admin.auth().updateUser(uid, { disabled });
  } catch (error) {
    if (error?.code === "auth/user-not-found") {
      authSynced = false;
    } else {
      throw mapAuthError(error);
    }
  }

  const timestamp = admin.firestore.FieldValue.serverTimestamp();
  if (userType === "driver") {
    await db.collection("drivers").doc(uid).set({
      disabled,
      status: disabled ? "suspended" : "pending_approval",
      approved: false,
      updatedAt: timestamp,
    }, { merge: true });
    if (disabled) {
      await db.collection("driver_locations").doc(uid).delete().catch(() => {});
    }
  } else {
    await db.collection("users").doc(uid).set({
      disabled,
      updatedAt: timestamp,
    }, { merge: true });
  }

  await writeAuditLog(
    db,
    request.auth,
    disabled ? `${userType}_disabled` : `${userType}_enabled`,
    userType,
    uid,
    { disabled, authSynced },
  );

  return { uid, disabled, authSynced };
});

exports.adminDeleteUser = onCall(async (request) => {
  const db = await requireAdmin(request);
  const { userType, uid } = request.data || {};
  if ((userType !== "driver" && userType !== "client") || typeof uid !== "string" || !uid.trim()) {
    throw new HttpsError("invalid-argument", "userType et uid sont requis.");
  }
  const cleanUid = uid.trim();

  if (cleanUid === request.auth.uid) {
    throw new HttpsError("failed-precondition", "Impossible de supprimer votre propre compte administrateur.");
  }

  let authDeleted = true;
  try {
    await admin.auth().deleteUser(cleanUid);
  } catch (error) {
    if (error?.code === "auth/user-not-found") {
      authDeleted = false;
    } else {
      throw mapAuthError(error);
    }
  }

  if (userType === "driver") {
    await db.recursiveDelete(db.collection("drivers").doc(cleanUid));
    await Promise.all([
      db.collection("driver_public").doc(cleanUid).delete().catch(() => {}),
      db.collection("driver_locations").doc(cleanUid).delete().catch(() => {}),
      db.collection("driver_dispatch").doc(cleanUid).delete().catch(() => {}),
    ]);
  } else {
    await db.recursiveDelete(db.collection("users").doc(cleanUid));
  }

  await writeAuditLog(db, request.auth, `${userType}_deleted`, userType, cleanUid, { authDeleted });
  return { uid: cleanUid, deleted: true, authDeleted };
});

exports.adminSendPushNotification = onCall(async (request) => {
  const db = await requireAdmin(request);
  const data = request.data || {};
  const title = normalizeString(data.title, 120);
  const message = normalizeString(data.message, 500);
  const target = data.target;
  const targetUserId = normalizeString(data.targetUserId, 128);
  const targetUserType = data.targetUserType === "driver" ? "driver" : "client";
  const zoneFilter = normalizeString(data.zone, 80);
  const saveToInbox = data.saveToInbox !== false;

  if (!title || !message) {
    throw new HttpsError("invalid-argument", "Titre et message requis.");
  }
  if (!["all", "drivers", "approved_drivers", "pending_drivers", "clients", "user"].includes(target)) {
    throw new HttpsError("invalid-argument", "Cible invalide.");
  }

  const tokenMap = new Map();
  const inboxTargets = [];

  if (target === "user") {
    if (!targetUserId) {
      throw new HttpsError("invalid-argument", "Identifiant utilisateur requis.");
    }
    const collectionName = targetUserType === "driver" ? "drivers" : "users";
    const docSnap = await db.collection(collectionName).doc(targetUserId).get();
    if (docSnap.exists) {
      collectTokenEntries(collectionName, targetUserId, docSnap.data(), tokenMap);
    }
    if (saveToInbox) {
      inboxTargets.push({ collectionName, docId: targetUserId });
    }
  } else {
    const reads = [];
    if (["all", "drivers", "approved_drivers", "pending_drivers"].includes(target)) {
      reads.push(db.collection("drivers").get().then((snap) => ({ collectionName: "drivers", snap })));
    }
    if (target === "all" || target === "clients") {
      reads.push(db.collection("users").get().then((snap) => ({ collectionName: "users", snap })));
    }
    const results = await Promise.all(reads);
    for (const { collectionName, snap } of results) {
      for (const docSnap of snap.docs) {
        const docData = docSnap.data() || {};
        if (collectionName === "drivers") {
          const st = docData.status;
          if (target === "approved_drivers" && st !== "approved") continue;
          if (target === "pending_drivers" && st !== "pending" && st !== "pending_approval") continue;
        }
        if (zoneFilter && !matchesZone(docData, zoneFilter)) continue;
        collectTokenEntries(collectionName, docSnap.id, docData, tokenMap);
        if (saveToInbox && inboxTargets.length < 400) {
          inboxTargets.push({ collectionName, docId: docSnap.id });
        }
      }
    }
  }

  if (inboxTargets.length > 0) {
    const createdAt = admin.firestore.FieldValue.serverTimestamp();
    for (let i = 0; i < inboxTargets.length; i += 400) {
      const batch = db.batch();
      for (const dest of inboxTargets.slice(i, i + 400)) {
        const ref = db.collection(dest.collectionName).doc(dest.docId).collection("notifications").doc();
        batch.set(ref, {
          title,
          message,
          type: "admin_message",
          read: false,
          createdAt,
        });
      }
      await batch.commit().catch((err) => {
        console.error("Failed to save inbox notifications:", err);
      });
    }
  }

  const tokenList = [...tokenMap.keys()];
  let sentCount = 0;
  let failureCount = 0;
  const staleEntries = [];

  for (let i = 0; i < tokenList.length; i += 500) {
    const chunk = tokenList.slice(i, i + 500);
    const response = await admin.messaging().sendEachForMulticast({
      tokens: chunk,
      notification: { title, body: message },
      data: {
        type: "admin_broadcast",
        click_action: "FLUTTER_NOTIFICATION_CLICK",
      },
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
    sentCount += response.successCount;
    failureCount += response.failureCount;
    response.responses.forEach((resp, idx) => {
      if (!resp.success && INVALID_TOKEN_CODES.has(resp.error?.code)) {
        const badToken = chunk[idx];
        const meta = tokenMap.get(badToken);
        if (meta) staleEntries.push({ ...meta, token: badToken });
      }
    });
  }

  const cleanedTokens = await cleanupInvalidTokens(db, staleEntries);

  const status = tokenList.length === 0
    ? "no_tokens"
    : failureCount === 0
      ? "sent"
      : sentCount === 0
        ? "failed"
        : "partial";

  const docRef = await db.collection("notifications").add({
    title,
    message,
    target,
    ...(zoneFilter ? { zone: zoneFilter } : {}),
    ...(target === "user" ? { targetUserId, targetUserType } : {}),
    totalTokens: tokenList.length,
    sentCount,
    failureCount,
    cleanedTokens,
    status,
    timestamp: admin.firestore.FieldValue.serverTimestamp(),
    sentBy: request.auth.token?.email || request.auth.uid,
  });

  await writeAuditLog(db, request.auth, "notification_sent", "notification", docRef.id, {
    target,
    ...(zoneFilter ? { zone: zoneFilter } : {}),
    title,
    totalTokens: tokenList.length,
    sentCount,
    failureCount,
    cleanedTokens,
  });

  return { id: docRef.id, totalTokens: tokenList.length, sentCount, failureCount, cleanedTokens, status };
});

exports.adminManageAdmins = onCall(async (request) => {
  const db = await requireAdmin(request);
  const { action, email, uid } = request.data || {};

  if (action === "list") {
    const snap = await db.collection("admins").get();
    const admins = snap.docs.map((docSnap) => ({
      uid: docSnap.id,
      email: docSnap.data().email || "",
      role: docSnap.data().role || "admin",
      createdAt: docSnap.data().createdAt?.toMillis?.() || null,
    }));
    return { admins };
  }

  if (action === "add") {
    const normalized = normalizeEmail(email);
    if (!normalized) {
      throw new HttpsError("invalid-argument", "Adresse e-mail invalide.");
    }
    let userRecord;
    try {
      userRecord = await admin.auth().getUserByEmail(normalized);
    } catch (error) {
      throw mapAuthError(error);
    }
    await db.collection("admins").doc(userRecord.uid).set({
      uid: userRecord.uid,
      email: normalized,
      role: "admin",
      addedBy: request.auth.token?.email || request.auth.uid,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });

    await writeAuditLog(db, request.auth, "admin_added", "admin", userRecord.uid, { email: normalized });
    return { uid: userRecord.uid, email: normalized, role: "admin" };
  }

  if (action === "remove") {
    const cleanUid = normalizeString(uid, 128);
    if (!cleanUid) {
      throw new HttpsError("invalid-argument", "UID requis.");
    }
    if (cleanUid === request.auth.uid) {
      throw new HttpsError("failed-precondition", "Impossible de retirer votre propre accès administrateur.");
    }
    await db.collection("admins").doc(cleanUid).delete();
    await writeAuditLog(db, request.auth, "admin_removed", "admin", cleanUid);
    return { uid: cleanUid, removed: true };
  }

  throw new HttpsError("invalid-argument", "Action invalide.");
});
