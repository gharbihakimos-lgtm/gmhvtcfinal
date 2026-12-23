const test = require("node:test");
const assert = require("node:assert/strict");
const {
  normalizeEmail,
  normalizeStringList,
  normalizeVehicleCategories,
  generateTemporaryPassword,
  buildDriverProfile,
  buildClientProfile,
  isAuthorizedAdmin,
} = require("../adminUsers");

test("normalizeEmail trims, lowercases, and rejects invalid emails", () => {
  assert.equal(normalizeEmail("  Test@Example.COM "), "test@example.com");
  assert.equal(normalizeEmail("not-an-email"), null);
  assert.equal(normalizeEmail(""), null);
});

test("normalizeStringList parses comma-separated values and arrays", () => {
  assert.deepEqual(normalizeStringList("Français, Anglais, "), ["Français", "Anglais"]);
  assert.deepEqual(normalizeStringList([" Rennes ", ""]), ["Rennes"]);
  assert.deepEqual(normalizeStringList("", ["Français"]), ["Français"]);
});

test("normalizeVehicleCategories filters invalid values and deduplicates", () => {
  assert.deepEqual(
    normalizeVehicleCategories(["Éco", "Van", "Invalid", "Éco"]),
    ["Éco", "Van"],
  );
});

test("generateTemporaryPassword creates strong non-empty password", () => {
  const pwd = generateTemporaryPassword();
  assert.ok(pwd.length >= 12);
});

test("buildDriverProfile creates synced private and public profiles", () => {
  const { profile, publicProfile } = buildDriverProfile(
    {
      firstName: "Jean",
      lastName: "Dupont",
      phone: "+33612345678",
      vtcCardNumber: "VTC-123",
      status: "approved",
      vehicleCategories: ["Éco", "Confort"],
      vehicleDetails: { brand: "Mercedes", model: "Classe E", registration: "AB-123-CD" },
      languages: "Français, Anglais",
      workingZone: "Rennes, Saint-Malo",
      stripeAccountId: "acct_123",
    },
    { isCreate: true, email: "jean@example.com", timestamp: "TS" },
  );

  assert.equal(profile.role, "driver");
  assert.equal(profile.approved, true);
  assert.equal(profile.vehicle, "Mercedes Classe E");
  assert.equal(profile.stripeAccountId, "acct_123");
  assert.deepEqual(profile.vehicleCategories, ["Éco", "Confort"]);
  assert.equal(publicProfile.firstName, "Jean");
  assert.equal(publicProfile.email, undefined);
  assert.equal(publicProfile.stripeAccountId, undefined);
  assert.deepEqual(publicProfile.vehicleCategories, ["Éco", "Confort"]);
});

test("buildClientProfile formats client document cleanly", () => {
  const profile = buildClientProfile(
    {
      firstName: "Marie",
      lastName: "Martin",
      phone: "+33600000000",
      homeCity: "Nantes",
      preferredLanguage: "Anglais",
      bio: "Client VIP",
      referralCode: "MARI1234",
    },
    { isCreate: true, uid: "u1", email: "marie@example.com", timestamp: "TS" },
  );

  assert.equal(profile.uid, "u1");
  assert.equal(profile.email, "marie@example.com");
  assert.equal(profile.homeCity, "Nantes");
  assert.equal(profile.preferredLanguage, "Anglais");
  assert.equal(profile.referralCode, "MARI1234");
  assert.equal(profile.createdAt, "TS");
});

test("isAuthorizedAdmin checks verified allowlisted email or admins collection", async () => {
  const fakeDb = (exists, role) => ({
    collection: () => ({
      doc: () => ({
        get: async () => ({ exists, data: () => ({ role }) }),
      }),
    }),
  });

  assert.equal(
    await isAuthorizedAdmin({ uid: "1", token: { email: "admin@gmhvtc.fr", email_verified: true } }, fakeDb(false)),
    true,
  );
  assert.equal(
    await isAuthorizedAdmin({ uid: "1", token: { email: "admin@gmhvtc.fr", email_verified: false } }, fakeDb(false)),
    false,
  );
  assert.equal(
    await isAuthorizedAdmin({ uid: "1", token: { email: "other@example.com", email_verified: true } }, fakeDb(true, "admin")),
    true,
  );
  assert.equal(
    await isAuthorizedAdmin({ uid: "1", token: { email: "other@example.com", email_verified: true } }, fakeDb(false)),
    false,
  );
});
