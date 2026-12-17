import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { accountPrivacy, localeInput, requestDeletion, reviewDeletion } from "../src/server/modules/privacy/account-privacy";
import { schema } from "../src/server/shared/schema";

test("account privacy returns only the caller's state and deduplicates deletion requests", async () => {
  const client = new MongoClient("mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 5000 });
  const db = client.db(`ct_privacy_${randomUUID().replaceAll("-", "")}`);
  await client.connect();
  try {
    await db.createCollection("privacy_requests", { validator: schema.privacy_requests.validator });
    const requests = db.collection("privacy_requests");
    await requests.createIndexes(schema.privacy_requests.indexes);
    await db.collection("users").insertMany([{ id: "customer", locale: "hi" }, { id: "host", locale: "invalid" }]);
    assert.equal(localeInput.safeParse({ locale: "te" }).success, true);
    assert.equal(localeInput.safeParse({ locale: "fr" }).success, false);
    assert.deepEqual(await accountPrivacy(db, "host"), { locale: "en", deletion: null });
    await Promise.all([requestDeletion(db, "customer"), requestDeletion(db, "customer")]);
    assert.equal(await requests.countDocuments(), 1);
    const customer = await accountPrivacy(db, "customer");
    assert.equal(customer.locale, "hi");
    assert.equal(customer.deletion?.status, "pending");
    assert.equal((await accountPrivacy(db, "host")).deletion, null);
    assert.equal((await db.collection("users").findOne({ id: "customer" }))?.locale, "hi");
    const request = await requests.findOne({ userId: "customer" });
    assert.ok(request);
    await reviewDeletion(db, "staff", { id: request.id, status: "processing", reason: "Review started" });
    await reviewDeletion(db, "staff", { id: request.id, status: "rejected", reason: "Test decision" });
    assert.equal(await db.collection("audit_events").countDocuments({ targetId: request.id }), 2);
    await requestDeletion(db, "customer");
    assert.equal(await requests.countDocuments(), 2);
    assert.equal((await accountPrivacy(db, "customer")).deletion?.status, "pending");
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
