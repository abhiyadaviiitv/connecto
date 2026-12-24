import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { GET } from "../app/api/hosts/discover/route";
import { PATCH as saveProfile } from "../app/api/profiles/me/route";
import { GET as getHost, PUT as saveFavorite, DELETE as removeFavorite } from "../app/api/hosts/[hostId]/route";
import { firebaseAuth } from "../src/server/modules/auth/firebase";
import { closeDatabase } from "../src/server/shared/db";
import { schema } from "../src/server/shared/schema";

test("discovery lists only public fields for eligible hosts on enabled shared brands", async (t) => {
  const uri = "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true";
  const client = new MongoClient(uri, { serverSelectionTimeoutMS: 8_000 });
  const db = client.db(`connecto_test_${randomUUID().replaceAll("-", "")}`);
  const templates = {
    approved: { accountStatus: "active", ageVerified: true, isDummy: false, brandIds: ["shared"], approvalStatus: "approved" },
    pending: { accountStatus: "pending", approvalStatus: "pending" },
    rejected: { approvalStatus: "rejected" },
    suspended: { accountStatus: "suspended" },
    unverified: { ageVerified: false },
    dummy: { isDummy: true },
    other: { brandIds: ["other"] },
    disabled: { brandIds: ["disabled"] },
  };
  const createdAt = new Date();
  try {
    for (const name of ["users", "host_profiles", "auth_identities", "brands", "languages", "categories", "service_rates", "host_availability", "host_reservations", "favorites", "customer_profiles"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    await db.collection("brands").insertMany(["shared", "other", "disabled"].map((id) => ({
      id, createdAt, slug: id, name: id, enabled: id !== "disabled", theme: {},
    })));
    await db.collection("languages").insertMany([
      { id: "en", code: "en", label: "English", enabled: true, createdAt },
      { id: "old", code: "old", label: "Disabled", enabled: false, createdAt },
    ]);
    const customer = { id: "customer", role: "customer", displayName: "Customer", accountStatus: "active", ageVerified: false, isDummy: false, brandIds: ["shared", "disabled"], createdAt };
    await db.collection("users").insertOne(customer);
    const eligibleIds = Array.from({ length: 21 }, (_, index) => `eligible-${index.toString().padStart(2, "0")}`);
    const excluded = Object.entries(templates).filter(([kind]) => kind !== "approved");
    for (const [id, overrides] of [...eligibleIds.map((id) => [id, {}] as const), ...excluded]) {
      const { approvalStatus, ...fields } = { ...templates.approved, ...overrides };
      await db.collection("users").insertOne({ id, role: "host", displayName: id, createdAt, email: "private@example.invalid", ...fields });
      await db.collection("host_profiles").insertOne({
        id: `profile-${id}`, userId: id, createdAt, approvalStatus, bio: "Host bio", languageIds: ["en", "old"],
        categoryIds: [], ratingCount: 0, ratingSum: 0, featured: id === "eligible-20",
        location: id === "other" ? { state: "Other brand", district: "Hidden" }
          : { state: "Gujarat", district: "Surat", street: "private value" },
      });
    }
    await db.collection("auth_identities").insertMany(["customer", "eligible-00"].map((id) => ({
      id: `identity-${id}`, userId: id, provider: "firebase", providerUid: id, createdAt,
    })));
    process.env.MONGODB_URI = uri;
    process.env.MONGODB_DB = db.databaseName;
    process.env.FIREBASE_PROJECT_ID = "demo-connecto-discovery";
    t.mock.method(firebaseAuth(), "verifyIdToken", async (token: string) => ({ uid: token, email_verified: true }));

    const browse = (token?: string, page = "1", filters = "") => GET(new Request(`http://localhost/api/hosts/discover?page=${page}${filters}`, {
      headers: token ? { Authorization: `Bearer ${token}` } : {},
    }));
    assert.equal((await browse()).status, 401);
    assert.equal((await browse("eligible-00")).status, 403);
    assert.equal((await browse("customer", "0")).status, 400);
    const first = await browse("customer");
    assert.equal(first.status, 200);
    const result = await first.json();
    assert.equal(result.hosts.length, 20);
    assert.equal(result.nextPage, 2);
    assert.deepEqual(result.options.locations, [{ state: "Gujarat", district: "Surat" }]);
    assert.deepEqual(result.hosts[0], {
      hostId: "eligible-20", displayName: "eligible-20", bio: "Host bio",
      location: { state: "Gujarat", district: "Surat" }, languages: ["English"],
      age: null, categories: [], featured: true, rating: null, ratingCount: 0, status: "offline", rates: [], availableServices: [],
    });
    const last = await (await browse("customer", "2")).json();
    assert.equal(last.nextPage, null);
    assert.deepEqual([...result.hosts, ...last.hosts].map(({ hostId }) => hostId).sort(), eligibleIds);

    const hostId = "eligible-20";
    const avatarUrl = "https://res.cloudinary.com/example/image/upload/host.jpg";
    await db.collection("users").updateOne({ id: hostId }, { $set: {
      avatarUrl, birthDate: new Date(Date.UTC(createdAt.getUTCFullYear() - 30, 0, 1)),
      phone: "+919876543210",
    } });

    await db.collection("categories").insertOne({ id: "friendship", slug: "friendship", label: "Friendship", enabled: true, createdAt });
    await db.collection("host_profiles").updateOne({ userId: hostId }, { $set: { categoryIds: ["friendship"], ratingCount: 2, ratingSum: 9 } });
    await db.collection("service_rates").insertMany([
      { hostId, service: "audio", rateVersion: 2, amountPaise: 750, currency: "INR", unit: "minute", enabled: true, updatedAt: createdAt },
      { hostId, service: "video", rateVersion: 1, amountPaise: 500, currency: "INR", unit: "minute", enabled: false, updatedAt: createdAt },
    ]);
    await db.collection("host_availability").insertOne({ id: "presence", hostId, online: true, chatEnabled: false,
      audioEnabled: true, videoEnabled: false, lastSeenAt: new Date(), createdAt });
    await db.collection("verification_reviews").insertOne({
      userId: hostId, kind: "host", status: "approved", applicationDetails: { gender: "woman" },
    });
    const auth = { Authorization: "Bearer customer", "Content-Type": "application/json" };
    const params = { params: Promise.resolve({ hostId }) };
    const action = (method: string) => new Request("http://localhost/api/hosts/" + hostId, { method, headers: auth });
    assert.equal((await saveFavorite(action("PUT"), params)).status, 200);
    assert.equal((await saveFavorite(action("PUT"), params)).status, 200);
    assert.equal(await db.collection("favorites").countDocuments({ customerId: "customer" }), 1);
    assert.equal((await (await browse("customer", "1", "&favoritesOnly=true")).json()).hosts[0].hostId, hostId);
    assert.equal((await removeFavorite(action("DELETE"), params)).status, 200);
    assert.deepEqual((await (await browse("customer", "1", "&favoritesOnly=true")).json()).hosts, []);
    const edit = (categoryIds: string[]) => saveProfile(new Request("http://localhost/api/profiles/me", {
      method: "PATCH", headers: auth, body: JSON.stringify({ categoryIds }),
    }));
    assert.equal((await edit(["missing"])).status, 400);
    assert.equal((await edit(["friendship"])).status, 200);
    assert.deepEqual((await (await browse("customer", "1", "&myInterests=true")).json()).hosts.map(({ hostId }: { hostId: string }) => hostId), [hostId]);
    const searched = await (await browse("customer", "1", "&name=ELIGIBLE-2&availableOnly=true&callsOnly=true")).json();
    assert.deepEqual(searched.hosts.map(({ hostId }: { hostId: string }) => hostId), [hostId]);
    assert.deepEqual(searched.hosts[0].availableServices, ["audio"]);
    assert.deepEqual((await (await browse("customer", "1", "&name=.*&availableOnly=true")).json()).hosts, []);
    const random = await (await browse("customer", "1", "&random=true&languageIds=en&gender=woman&minRatePaise=500&maxRatePaise=750&service=audio&unit=minute")).json();
    assert.deepEqual(random.hosts.map(({ hostId }: { hostId: string }) => hostId), [hostId]);
    assert.equal(random.nextPage, null);
    assert.deepEqual((await (await browse("customer", "1", "&random=true&gender=man")).json()).hosts, []);
    const filtered = "&state=gujarat&district=surat&languageId=en&categoryId=friendship&minimumRating=4&service=audio&unit=minute&maxRatePaise=750&availableOnly=true";
    assert.equal((await browse("customer", "1", "&maxRatePaise=750")).status, 400);
    const match = await (await browse("customer", "1", filtered)).json();
    assert.deepEqual(match.hosts.map(({ hostId }: { hostId: string }) => hostId), [hostId]);
    assert.equal(match.hosts[0].age, 30);
    assert.equal(match.hosts[0].avatarUrl, avatarUrl);
    assert.equal(match.hosts[0].status, "available");
    assert.equal(match.hosts[0].rating, 4.5);
    assert.equal("birthDate" in match.hosts[0], false);
    assert.equal("phone" in match.hosts[0], false);
    assert.deepEqual(match.hosts[0].categories, ["Friendship"]);
    assert.deepEqual(match.hosts[0].rates, [{ service: "audio", unit: "minute", amountPaise: 750 }]);
    assert.deepEqual(match.options.categories, [{ id: "friendship", label: "Friendship" }]);
    assert.deepEqual((await (await browse("customer", "1", "&service=audio&unit=minute&maxRatePaise=749")).json()).hosts, []);
    assert.deepEqual((await (await browse("customer", "1", "&state=.*")).json()).hosts, []);
    await db.collection("host_reservations").insertOne({ id: "busy", hostId, customerId: "someone-else", sessionId: "session", expiresAt: new Date(Date.now() + 60_000), createdAt });
    assert.deepEqual((await (await browse("customer", "1", filtered)).json()).hosts, []);

    const busy = await (await browse("customer")).json();
    assert.equal(busy.hosts[0].status, "busy");
    assert.deepEqual(busy.hosts[0].availableServices, []);

    const detail = (id: string) => getHost(new Request(`http://localhost/api/hosts/${id}`, {
      headers: { Authorization: "Bearer customer" },
    }), { params: Promise.resolve({ hostId: id }) });
    const profile = await detail(hostId);
    assert.equal(profile.status, 200);
    assert.deepEqual(await profile.json(), {
      hostId, displayName: hostId, bio: "Host bio", location: { state: "Gujarat", district: "Surat" },
      languages: ["English"], categories: ["Friendship"], rating: 4.5, ratingCount: 2, age: 30, avatarUrl,
      brandId: "shared", brandIds: ["shared"], availableServices: [], reviews: [],
      rates: [{ service: "audio", rateVersion: 2, amountPaise: 750, currency: "INR", unit: "minute", enabled: true }],
    });
    assert.equal((await detail("suspended")).status, 404);
    assert.equal((await detail("other")).status, 404);
    await db.collection("blocks").insertOne({ blockerId: hostId, blockedId: "customer" });
    assert.equal((await detail(hostId)).status, 404);
    assert.deepEqual((await (await browse("customer", "1", "&service=audio")).json()).hosts, []);
  } finally {
    try { await db.dropDatabase(); } finally { await Promise.all([client.close(), closeDatabase()]); }
  }
});
