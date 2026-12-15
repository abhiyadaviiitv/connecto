import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { GET } from "../app/api/hosts/discover/route";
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
    for (const name of ["users", "host_profiles", "auth_identities", "brands", "languages"] as const) {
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
        location: { state: "Gujarat", district: "Surat", street: "private value" },
      });
    }
    await db.collection("auth_identities").insertMany(["customer", "eligible-00"].map((id) => ({
      id: `identity-${id}`, userId: id, provider: "firebase", providerUid: id, createdAt,
    })));
    process.env.MONGODB_URI = uri;
    process.env.MONGODB_DB = db.databaseName;
    process.env.FIREBASE_PROJECT_ID = "demo-connecto-discovery";
    t.mock.method(firebaseAuth(), "verifyIdToken", async (token: string) => ({ uid: token, email_verified: true }));

    const browse = (token?: string, page = "1") => GET(new Request(`http://localhost/api/hosts/discover?page=${page}`, {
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
    assert.deepEqual(result.hosts[0], {
      hostId: "eligible-20", displayName: "eligible-20", bio: "Host bio",
      location: { state: "Gujarat", district: "Surat" }, languages: ["English"],
    });
    const last = await (await browse("customer", "2")).json();
    assert.equal(last.nextPage, null);
    assert.deepEqual([...result.hosts, ...last.hosts].map(({ hostId }) => hostId).sort(), eligibleIds);
  } finally {
    try { await db.dropDatabase(); } finally { await Promise.all([client.close(), closeDatabase()]); }
  }
});
