import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { GET, PATCH, POST } from "../app/api/hosts/me/availability/route";
import { firebaseAuth } from "../src/server/modules/auth/firebase";
import { discoverHosts } from "../src/server/modules/discovery/hosts";
import { closeDatabase } from "../src/server/shared/db";
import { schema } from "../src/server/shared/schema";

test("host preferences and presence drive customer discovery without overriding reservations", async (t) => {
  const uri = "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true";
  const client = new MongoClient(uri, { serverSelectionTimeoutMS: 8_000 });
  const db = client.db(`connecto_test_${randomUUID().replaceAll("-", "")}`);
  const createdAt = new Date();
  const customer = { id: "customer", role: "customer", accountStatus: "active", ageVerified: false, brandIds: ["brand"] } as const;
  try {
    for (const name of ["users", "auth_identities", "brands", "host_profiles", "host_availability", "host_reservations"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    await db.collection("brands").insertOne({ id: "brand", name: "Test", slug: "test", enabled: true, theme: {}, createdAt });
    await db.collection("users").insertMany([
      customer,
      { ...customer, id: "host", role: "host", ageVerified: true },
      { ...customer, id: "unverified", role: "host" },
      { ...customer, id: "pending", role: "host", accountStatus: "pending", ageVerified: true },
    ].map((user) => ({ ...user, displayName: user.id, isDummy: false, createdAt })));
    await db.collection("auth_identities").insertMany(["customer", "host", "unverified", "pending"].map((id) => ({
      id: `identity-${id}`, userId: id, provider: "firebase", providerUid: id, createdAt,
    })));
    await db.collection("host_profiles").insertMany(["host", "unverified", "pending"].map((userId) => ({
      id: `profile-${userId}`, userId, bio: "Test host", languageIds: [], categoryIds: [],
      approvalStatus: userId === "pending" ? "pending" : "approved", ratingCount: 0, ratingSum: 0, featured: false, createdAt,
    })));
    process.env.MONGODB_DB = db.databaseName;
    process.env.MONGODB_URI = uri;
    process.env.FIREBASE_PROJECT_ID = "demo-connecto-availability";
    t.mock.method(firebaseAuth(), "verifyIdToken", async (token: string) => ({ uid: token, email_verified: true }));
    const request = (method: string, token?: string, body?: object) => new Request("http://localhost/api/hosts/me/availability", {
      method, headers: token ? { Authorization: `Bearer ${token}` } : {}, ...(body ? { body: JSON.stringify(body) } : {}),
    });
    const edit = (body: object, token = "host") => PATCH(request("PATCH", token, body));
    const shown = async () => (await discoverHosts(db, { ...customer, brandIds: [...customer.brandIds] }, { page: 1, availableOnly: true })).hosts.map((host) => host.hostId);

    assert.equal((await GET(request("GET"))).status, 401);
    assert.equal((await edit({ online: true }, "customer")).status, 403);
    assert.equal((await edit({ online: true }, "pending")).status, 403);
    assert.equal((await edit({ online: true }, "unverified")).status, 403);
    assert.equal((await edit({ chatEnabled: true }, "unverified")).status, 200);
    assert.equal((await edit({ hostId: "unverified", online: true })).status, 400);
    assert.equal((await edit({})).status, 400);
    assert.deepEqual(await (await GET(request("GET", "host"))).json(), {
      online: false, chatEnabled: false, audioEnabled: false, videoEnabled: false, canGoOnline: true, status: "offline",
    });
    const firstWrites = await Promise.all([edit({ chatEnabled: true }), edit({ videoEnabled: true })]);
    assert.deepEqual(firstWrites.map(({ status }) => status), [200, 200]);
    const initial = await (await GET(request("GET", "host"))).json();
    assert.equal(initial.chatEnabled && initial.videoEnabled, true);
    assert.equal((await edit({ chatEnabled: false, videoEnabled: false })).status, 200);
    assert.equal((await (await edit({ online: true })).json()).status, "online");
    assert.deepEqual(await shown(), []);
    assert.equal((await (await edit({ audioEnabled: true })).json()).status, "available");
    assert.deepEqual(await shown(), ["host"]);

    await db.collection("host_reservations").insertOne({ id: "reservation", hostId: "host", customerId: "customer", sessionId: "call", expiresAt: new Date(Date.now() + 60_000), createdAt });
    const busy = await (await POST(request("POST", "host"))).json();
    assert.equal(busy.status, "busy");
    assert.equal(busy.audioEnabled, true);
    assert.deepEqual(await shown(), []);
    await db.collection("host_reservations").updateOne({ id: "reservation" }, { $set: { expiresAt: new Date(0) } });
    await db.collection("host_availability").updateOne({ hostId: "host" }, { $set: { lastSeenAt: new Date(0) } });
    assert.equal((await (await GET(request("GET", "host"))).json()).status, "offline");
    assert.deepEqual(await shown(), []);
    assert.equal((await (await POST(request("POST", "host"))).json()).status, "available");
    assert.deepEqual(await shown(), ["host"]);
    assert.equal((await (await edit({ online: false })).json()).status, "offline");
    const offline = await (await POST(request("POST", "host"))).json();
    assert.equal(offline.online, false);
    assert.equal(offline.audioEnabled, true);
    assert.deepEqual(await shown(), []);
  } finally {
    try { await db.dropDatabase(); } finally { await Promise.all([client.close(), closeDatabase()]); }
  }
});
