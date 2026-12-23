const crypto = require("crypto");

const ALLOWED_ADMIN_EMAILS = [
  "admin@gmhvtc.com",
  "admin@gmhvtc.fr",
  "hakim@gmhvtc.com",
  "admin@gmhmotors.fr",
  "admin@gmh.fr",
  "contact@gmhmotors.fr",
];

const DRIVER_STATUSES = ["pending_approval", "pending", "approved", "suspended"];
const VEHICLE_CATEGORIES = ["Éco", "Confort", "Premium", "Van"];

async function isAuthorizedAdmin(auth, db) {
  if (!auth) return false;
  const email = typeof auth.token?.email === "string" ? auth.token.email.toLowerCase() : "";
  if (auth.token?.email_verified === true && ALLOWED_ADMIN_EMAILS.includes(email)) {
    return true;
  }
  const adminDoc = await db.collection("admins").doc(auth.uid).get();
  return adminDoc.exists && adminDoc.data()?.role === "admin";
}

function normalizeEmail(value) {
  const email = typeof value === "string" ? value.trim().toLowerCase() : "";
  if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return null;
  }
  return email;
}

function normalizeString(value, maxLength = 500) {
  if (typeof value !== "string") return "";
  return value.trim().slice(0, maxLength);
}

function normalizeStringList(value, fallback = []) {
  if (Array.isArray(value)) {
    const items = value
      .map((item) => (typeof item === "string" ? item.trim() : ""))
      .filter(Boolean)
      .slice(0, 20);
    return items.length ? items : fallback;
  }
  if (typeof value === "string") {
    const items = value
      .split(",")
      .map((item) => item.trim())
      .filter(Boolean)
      .slice(0, 20);
    return items.length ? items : fallback;
  }
  return fallback;
}

function normalizeVehicleCategories(value) {
  if (!Array.isArray(value)) return [];
  return [...new Set(value.filter((item) => VEHICLE_CATEGORIES.includes(item)))];
}

function generateTemporaryPassword() {
  return crypto.randomBytes(9).toString("base64url");
}

function buildDriverProfile(data, { isCreate, email, timestamp }) {
  const firstName = normalizeString(data.firstName, 120);
  const lastName = normalizeString(data.lastName, 120);
  const phone = normalizeString(data.phone, 40);
  const vtcCardNumber = normalizeString(data.vtcCardNumber, 80);
  const bio = normalizeString(data.bio, 1000) || (isCreate ? "Chauffeur professionnel GMH VTC." : "");
  const languages = normalizeStringList(data.languages, ["Français"]);
  const workingZone = normalizeStringList(data.workingZone, ["Rennes"]);
  const seniority = normalizeString(data.seniority, 80) || (isCreate ? "Nouveau" : "");
  const bannerPreset = normalizeString(data.bannerPreset, 80) || "Bleu Minuit";
  const status = DRIVER_STATUSES.includes(data.status)
    ? data.status
    : (isCreate ? "pending_approval" : undefined);
  const vehicleCategories = data.vehicleCategories !== undefined
    ? normalizeVehicleCategories(data.vehicleCategories)
    : undefined;

  const brand = normalizeString(data.vehicleDetails?.brand, 100);
  const model = normalizeString(data.vehicleDetails?.model, 100);
  const registration = normalizeString(data.vehicleDetails?.registration, 50);
  const color = normalizeString(data.vehicleDetails?.color, 50);
  const rawVehicle = normalizeString(data.vehicle, 160);
  const computedVehicle = [brand, model].filter(Boolean).join(" ");
  const vehicle = rawVehicle || computedVehicle || "Berline";

  const stripeAccountId = data.stripeAccountId !== undefined
    ? normalizeString(data.stripeAccountId, 120)
    : undefined;

  const profile = {
    email,
    firstName,
    lastName,
    phone,
    vtcCardNumber,
    bio,
    languages,
    workingZone,
    seniority,
    vehicle,
    bannerPreset,
    vehicleDetails: {
      brand,
      model,
      registration,
      ...(color ? { color } : {}),
    },
    updatedAt: timestamp,
  };

  if (status) {
    profile.status = status;
    profile.approved = status === "approved";
  }
  if (vehicleCategories !== undefined) {
    profile.vehicleCategories = vehicleCategories;
  }
  if (stripeAccountId !== undefined) {
    profile.stripeAccountId = stripeAccountId;
  }
  if (isCreate) {
    profile.role = "driver";
    profile.profileCompleted = true;
    profile.hasCompletedOnboarding = true;
    profile.createdAt = timestamp;
  }

  const publicProfile = {
    firstName,
    lastName,
    bio,
    languages,
    workingZone,
    seniority,
    vehicle,
    bannerPreset,
    updatedAt: timestamp,
  };
  if (vehicleCategories !== undefined) {
    publicProfile.vehicleCategories = vehicleCategories;
  }

  return { profile, publicProfile };
}

function buildClientProfile(data, { isCreate, uid, email, timestamp }) {
  const firstName = normalizeString(data.firstName, 120);
  const lastName = normalizeString(data.lastName, 120);
  const phone = normalizeString(data.phone, 40);
  const preferredLanguage = normalizeString(data.preferredLanguage, 80) || "Français";
  const homeCity = normalizeString(data.homeCity, 120) || "Rennes";
  const bio = normalizeString(data.bio, 1000);
  const bannerPreset = normalizeString(data.bannerPreset, 80) || "Bleu Minuit";
  const referralCode = data.referralCode !== undefined
    ? normalizeString(data.referralCode, 40)
    : undefined;

  const profile = {
    uid,
    email,
    firstName,
    lastName,
    phone,
    preferredLanguage,
    homeCity,
    bio,
    bannerPreset,
    updatedAt: timestamp,
  };

  if (referralCode !== undefined) {
    profile.referralCode = referralCode;
  }
  if (isCreate) {
    profile.createdAt = timestamp;
  }

  return profile;
}

module.exports = {
  ALLOWED_ADMIN_EMAILS,
  DRIVER_STATUSES,
  VEHICLE_CATEGORIES,
  isAuthorizedAdmin,
  normalizeEmail,
  normalizeString,
  normalizeStringList,
  normalizeVehicleCategories,
  generateTemporaryPassword,
  buildDriverProfile,
  buildClientProfile,
};
