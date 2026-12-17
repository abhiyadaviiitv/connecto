import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { POST } from "../app/api/sessions/route";
import { firebaseAuth } from "../src/server/modules/auth/firebase";
import { closeDatabase, getDatabase } from "../src/server/shared/db";

test("production rejects new paid calls while RTC billing is unavailable", async (t) => {
  Object.assign(process.env, {
    NODE_ENV: "production",
    MONGODB_URI: "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true",
    MONGODB_DB: `ct_release_test_${randomUUID().replaceAll("-", "")}`,
    FIREBASE_PROJECT_ID: "demo-connecto-release",
    FIREBASE_AUTH_EMULATOR_HOST: "",
  });
  const database = getDatabase();
  try {
    await database.collection("auth_identities").insertOne({ userId: "customer", provider: "firebase", providerUid: "uid" });
    await database.collection("users").insertOne({
      id: "customer", role: "customer", accountStatus: "active", ageVerified: true, isDummy: false, brandIds: ["brand"],
    });
    t.mock.method(firebaseAuth(), "verifyIdToken", async () => ({ uid: "uid", email_verified: true }));
    const response = await POST(new Request("http://localhost/api/sessions", {
      method: "POST",
      headers: { Authorization: "Bearer fixture", "Idempotency-Key": "release-fixture", "Content-Type": "application/json" },
      body: JSON.stringify({ brandId: "brand", hostId: "host", service: "audio", rateVersion: 1 }),
    }));
    assert.equal(response.status, 503);
    assert.equal((await response.json()).error.code, "RTC_BILLING_UNAVAILABLE");
    assert.equal(await database.collection("interaction_sessions").countDocuments(), 0);
    assert.equal(await database.collection("host_reservations").countDocuments(), 0);
  } finally {
    try { await database.dropDatabase(); } finally { await closeDatabase(); }
  }
});
