import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { GET, PATCH } from "../app/api/customers/me/notification-preferences/route";
import { firebaseAuth } from "../src/server/modules/auth/firebase";
import { closeDatabase } from "../src/server/shared/db";
import { schema } from "../src/server/shared/schema";

test("active customers save only their own notification preferences", async (t) => {
  const uri = "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true";
  const client = new MongoClient(uri, { serverSelectionTimeoutMS: 8_000 });
  const db = client.db(`connecto_test_${randomUUID().replaceAll("-", "")}`);
  const createdAt = new Date();
  try {
    for (const name of ["users", "auth_identities", "notification_preferences"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    const ids = ["first", "second", "a-host", "pending"];
    await db.collection("users").insertMany(ids.map((id) => ({
      id, displayName: id, role: id === "a-host" ? "host" : "customer", accountStatus: id === "pending" ? "pending" : "active",
      ageVerified: false, isDummy: false, brandIds: [], createdAt,
    })));
    await db.collection("auth_identities").insertMany(ids.map((id) => ({
      id: `identity-${id}`, userId: id, provider: "firebase", providerUid: id, createdAt,
    })));
    process.env.MONGODB_URI = uri;
    process.env.MONGODB_DB = db.databaseName;
    process.env.FIREBASE_PROJECT_ID = "demo-connecto-preferences";
    t.mock.method(firebaseAuth(), "verifyIdToken", async (uid: string) => ({ uid, email_verified: true }));
    const read = (token?: string) => GET(new Request("http://localhost/api/customers/me/notification-preferences", {
      headers: token ? { Authorization: `Bearer ${token}` } : {},
    }));
    const save = (token: string, body: object) => PATCH(new Request("http://localhost/api/customers/me/notification-preferences", {
      method: "PATCH", headers: { Authorization: `Bearer ${token}` }, body: JSON.stringify(body),
    }));

    assert.equal((await read()).status, 401);
    assert.equal((await read("a-host")).status, 403);
    assert.equal((await save("pending", { calls: false })).status, 403);
    assert.equal((await save("first", { userId: "second", promotions: true })).status, 400);
    assert.equal((await save("first", { calls: "false" })).status, 400);
    assert.deepEqual(await (await read("first")).json(), { calls: true, messages: true, promotions: false });
    const written = await Promise.all([save("first", { calls: false }), save("first", { messages: false })]);
    assert.deepEqual(written.map(({ status }) => status), [200, 200]);
    assert.deepEqual(await (await read("first")).json(), { calls: false, messages: false, promotions: false });
    assert.deepEqual(await (await read("second")).json(), { calls: true, messages: true, promotions: false });
    assert.equal(await db.collection("notification_preferences").countDocuments(), 1);
  } finally {
    try { await db.dropDatabase(); } finally { await Promise.all([client.close(), closeDatabase()]); }
  }
});
