import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { GET, POST } from "../app/api/onboarding/route";
import { GET as getAccount } from "../app/api/auth/me/route";
import { GET as getProfile, PATCH as updateProfile } from "../app/api/profiles/me/route";
import { firebaseAuth } from "../src/server/modules/auth/firebase";
import { closeDatabase } from "../src/server/shared/db";
import { initialConsentVersion } from "../src/server/modules/onboarding/policy";
import { createOnboardingAccount } from "../src/server/modules/onboarding/service";
import { schema } from "../src/server/shared/schema";

test("onboarding stores one account, identity, and consent set per Firebase UID", async (t) => {
  const uri = "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true";
  const client = new MongoClient(uri, {
    serverSelectionTimeoutMS: 8_000,
  });
  const db = client.db(`connecto_test_${randomUUID().replaceAll("-", "")}`);
  const applicant = { firebaseUid: "test-firebase-uid", displayName: "Test applicant", brandIds: ["test-brand"] };
  const input = {
    birthDate: "1990-01-01",
    contactPhone: "+919876543210",
    accountType: "host",
    consent: { version: initialConsentVersion, termsAccepted: true, privacyAccepted: true, processingAccepted: true },
  };
  try {
    for (const name of ["users", "auth_identities", "consents", "verification_reviews", "host_profiles", "customer_profiles"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }

    await assert.rejects(createOnboardingAccount(db, applicant, input, null), { code: "CONSENT_UNAVAILABLE" });
    assert.equal(await db.collection("users").countDocuments(), 0);
    await assert.rejects(createOnboardingAccount(db, applicant, { ...input, contactPhone: "123" }, initialConsentVersion), { code: "INVALID_ONBOARDING" });

    const [first, second] = await Promise.allSettled([
      createOnboardingAccount(db, applicant, input, initialConsentVersion),
      createOnboardingAccount(db, applicant, input, initialConsentVersion),
    ]);
    const [success, duplicate] = first.status === "fulfilled" ? [first, second] : [second, first];
    if (success.status === "rejected") throw success.reason;
    assert.equal(duplicate.status, "rejected");
    assert.equal(duplicate.reason.code, "ACCOUNT_ALREADY_LINKED");

    const account = success.value;
    assert.equal(account.role, "host");
    assert.equal(account.accountStatus, "pending");
    assert.equal(account.ageVerified, false);
    const savedApplicant = await db.collection("users").findOne({ id: account.id });
    assert.equal(savedApplicant?.contactPhone, input.contactPhone);
    assert.equal(savedApplicant?.phone, undefined);
    assert.equal(await db.collection("users").countDocuments(), 1);
    assert.equal(await db.collection("auth_identities").countDocuments(), 1);
    assert.equal((await db.collection("auth_identities").findOne({ providerUid: applicant.firebaseUid }))?.userId, account.id);
    assert.equal((await db.collection("verification_reviews").findOne({ userId: account.id, kind: "host" }))?.status, "pending");
    assert.equal(await db.collection("consents").countDocuments({ userId: account.id, version: initialConsentVersion }), 3);

    await db.command({ collMod: "verification_reviews", validator: { status: "approved" } });
    await assert.rejects(
      createOnboardingAccount(db, { ...applicant, firebaseUid: "rollback-test-uid" }, input, initialConsentVersion),
      { code: 121 },
    );
    assert.equal(await db.collection("users").countDocuments(), 1);
    assert.equal(await db.collection("auth_identities").countDocuments(), 1);
    assert.equal(await db.collection("consents").countDocuments(), 3);

    process.env.FIREBASE_PROJECT_ID = "demo-connecto-onboarding";
    process.env.MONGODB_URI = uri;
    process.env.MONGODB_DB = db.databaseName;
    process.env.ONBOARDING_BRAND_ID = "test-brand";
    delete process.env.ONBOARDING_CONSENT_VERSION;
    assert.equal(GET().status, 503);
    const body = JSON.stringify({ ...input, accountType: "customer" });
    const submit = (token?: string) => POST(new Request("http://localhost/api/onboarding", {
      method: "POST", body, headers: token ? { Authorization: `Bearer ${token}` } : {},
    }));
    assert.equal((await submit()).status, 401);

    process.env.ONBOARDING_CONSENT_VERSION = initialConsentVersion;
    process.env.ONBOARDING_TERMS_URL = "https://example.test/terms";
    process.env.ONBOARDING_PRIVACY_URL = "https://example.test/privacy";
    assert.deepEqual(await GET().json(), {
      version: initialConsentVersion, termsUrl: "https://example.test/terms", privacyUrl: "https://example.test/privacy",
    });
    await db.collection("brands").insertOne({ id: "test-brand", enabled: true });
    t.mock.method(firebaseAuth(), "verifyIdToken", async (token: string) => ({
      uid: token === "host-test-token" ? applicant.firebaseUid : "customer-test-uid",
      email_verified: token === "verified-test-token" || token === "host-test-token",
    }));
    assert.equal((await submit("unverified-test-token")).status, 403);
    const response = await submit("verified-test-token");
    assert.equal(response.status, 201);
    const linked = await response.json();
    assert.equal(linked.account.role, "customer");
    assert.equal(linked.account.ageVerified, false);
    assert.equal((await submit("verified-test-token")).status, 409);
    const me = await getAccount(new Request("http://localhost/api/auth/me", {
      headers: { Authorization: "Bearer verified-test-token" },
    }));
    assert.deepEqual(await me.json(), linked);
    for (const [token, userId, displayName] of [
      ["verified-test-token", linked.account.id, "Connecto member"],
      ["host-test-token", account.id, applicant.displayName],
    ]) {
      const profile = await getProfile(new Request("http://localhost/api/profiles/me", {
        headers: { Authorization: `Bearer ${token}` },
      }));
      assert.equal(profile.status, 200);
      const user = await db.collection("users").findOne({ id: userId });
      assert.deepEqual(await profile.json(), {
        userId, displayName, languageIds: [], bio: "", location: null, languages: [],
        avatarUrl: null, memberSince: user!.createdAt.toISOString(),
        ...(token === "host-test-token" ? { approvalStatus: null } : {}),
      });
    }

    await db.collection("languages").insertOne({ id: "test-en", label: "English", enabled: true });
    const edit = (token: string, changes: object) => updateProfile(new Request("http://localhost/api/profiles/me", {
      method: "PATCH", headers: { Authorization: `Bearer ${token}` }, body: JSON.stringify(changes),
    }));
    assert.equal((await edit("verified-test-token", { role: "host" })).status, 400);
    assert.equal((await edit("verified-test-token", { languageIds: ["disabled-language"] })).status, 400);
    assert.equal((await edit("host-test-token", { displayName: "New host name" })).status, 400);
    const saved = await edit("verified-test-token", {
      displayName: "Test customer", languageIds: ["test-en"], location: { state: "Gujarat", district: "Surat" },
    });
    assert.equal(saved.status, 200);
    const customer = await db.collection("users").findOne({ id: linked.account.id });
    assert.deepEqual(await saved.json(), {
      avatarUrl: null, memberSince: customer!.createdAt.toISOString(),
      userId: linked.account.id, displayName: "Test customer", languageIds: ["test-en"],
      bio: "", location: { state: "Gujarat", district: "Surat" },
    });
    assert.equal((await edit("verified-test-token", { location: null })).status, 200);
    assert.equal((await db.collection("customer_profiles").findOne({ userId: linked.account.id }))?.location, undefined);
    assert.equal((await edit("host-test-token", { bio: "Host test bio", languageIds: ["test-en"] })).status, 200);
    assert.equal((await db.collection("host_profiles").findOne({ userId: account.id }))?.approvalStatus, "pending");
    assert.equal((await db.collection("users").findOne({ id: account.id }))?.accountStatus, "pending");
    await db.collection("host_profiles").updateOne({ userId: account.id }, { $set: { approvalStatus: "approved", ratingCount: 2 } });
    assert.equal((await edit("host-test-token", { bio: "Updated host bio" })).status, 200);
    const hostProfile = await db.collection("host_profiles").findOne({ userId: account.id });
    assert.equal(hostProfile?.approvalStatus, "approved");
    assert.equal(hostProfile?.ratingCount, 2);
  } finally {
    try {
      await db.dropDatabase();
    } finally {
      await Promise.all([client.close(), closeDatabase()]);
    }
  }
});
