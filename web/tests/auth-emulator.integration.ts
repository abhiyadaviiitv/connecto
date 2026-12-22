import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { GET } from "../app/api/auth/me/route";
import { POST } from "../app/api/sessions/route";
import { firebaseAuth } from "../src/server/modules/auth/firebase";
import { closeDatabase, getDatabase } from "../src/server/shared/db";

test("Firebase verifies email and maps a real token to its Connecto account", async () => {
  const emulator = process.env.FIREBASE_AUTH_EMULATOR_HOST;
  assert.match(emulator ?? "", /^127\.0\.0\.1:\d+$/);
  process.env.FIREBASE_PROJECT_ID = "demo-connecto";
  process.env.MONGODB_URI = "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true";
  process.env.MONGODB_DB = `connecto_test_${randomUUID().replaceAll("-", "")}`;

  const email = `day4-${randomUUID()}@example.invalid`;
  const password = randomUUID();
  const session = async (action: string) => {
    const response = await fetch(`http://${emulator}/identitytoolkit.googleapis.com/v1/accounts:${action}?key=demo-key`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    });
    assert.equal(response.status, 200);
    return await response.json() as { idToken: string; localId: string };
  };
  const profile = (token?: string) => GET(new Request("http://localhost/api/auth/me", {
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  }));

  const database = getDatabase();
  let uid: string | undefined;
  try {
    assert.equal((await profile()).status, 401);
    assert.equal((await profile("invalid-token")).status, 401);
    const created = await session("signUp");
    uid = created.localId;
    const unverified = await profile(created.idToken);
    assert.equal(unverified.status, 403);
    assert.equal((await unverified.json()).error.code, "VERIFICATION_REQUIRED");

    await firebaseAuth().updateUser(uid, { emailVerified: true });
    const { idToken } = await session("signInWithPassword");
    const unlinked = await profile(idToken);
    assert.equal(unlinked.status, 200);
    assert.deepEqual(await unlinked.json(), { account: null, onboardingRequired: true });
    const deniedCall = await POST(new Request("http://localhost/api/sessions", {
      method: "POST", headers: { Authorization: `Bearer ${idToken}` },
    }));
    assert.equal(deniedCall.status, 403);
    assert.equal((await deniedCall.json()).error.code, "ONBOARDING_REQUIRED");

    const account = { id: randomUUID(), role: "customer", accountStatus: "active", ageVerified: true, brandIds: ["test-brand"] };
    await database.collection("auth_identities").insertOne({ provider: "firebase", providerUid: uid, userId: account.id });
    await database.collection("users").insertOne({ ...account, isDummy: false });
    const linked = await profile(idToken);
    assert.equal(linked.status, 200);
    assert.deepEqual(await linked.json(), { account, onboardingRequired: false });

    const placeCall = () => POST(new Request("http://localhost/api/sessions", {
      method: "POST", headers: { Authorization: `Bearer ${idToken}` },
    }));
    assert.equal((await placeCall()).status, 400);
    for (const [fields, code] of [
      [{ role: "admin", accountStatus: "active", ageVerified: true }, "CALL_FORBIDDEN"],
      [{ role: "customer", accountStatus: "pending", ageVerified: true }, "CALL_FORBIDDEN"],
      [{ role: "customer", accountStatus: "active", ageVerified: false }, "AGE_VERIFICATION_REQUIRED"],
    ] as const) {
      await database.collection("users").updateOne({ id: account.id }, { $set: fields });
      const denied = await placeCall();
      assert.equal(denied.status, 403);
      assert.equal((await denied.json()).error.code, code);
    }

    await firebaseAuth().updateUser(uid, { disabled: true });
    assert.equal((await profile(idToken)).status, 401);
  } finally {
    try {
      if (uid) await firebaseAuth().deleteUser(uid);
      await database.dropDatabase();
    } finally {
      await closeDatabase();
    }
  }
});
