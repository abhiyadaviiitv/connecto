import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { GET } from "../app/api/account/transactions/route";
import { firebaseAuth } from "../src/server/modules/auth/firebase";
import { closeDatabase } from "../src/server/shared/db";

test("profile transaction history pages only the authenticated wallet", async (t) => {
  const uri = "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true";
  const client = new MongoClient(uri, { serverSelectionTimeoutMS: 8000 });
  const db = client.db(`ct_profile_${randomUUID().replaceAll("-", "")}`);
  const now = new Date();
  try {
    process.env.MONGODB_URI = uri;
    process.env.MONGODB_DB = db.databaseName;
    process.env.FIREBASE_PROJECT_ID = "demo-connecto-profile";
    t.mock.method(firebaseAuth(), "verifyIdToken", async (token: string) => ({ uid: token, email_verified: true }));
    await db.collection("users").insertMany(["customer", "other"].map((id) => ({
      id, role: "customer", accountStatus: "active", isDummy: false, brandIds: ["demo"],
    })));
    await db.collection("auth_identities").insertMany(["customer", "other"].map((id) => ({
      userId: id, provider: "firebase", providerUid: id,
    })));
    await db.collection("wallets").insertMany(["customer", "other"].map((userId) => ({
      id: userId + "-wallet", userId, currency: "INR",
    })));
    await db.collection("wallet_ledger_entries").insertMany([
      ...Array.from({length: 26}, (_, index) => ({
        id: String(index).padStart(2, "0"), walletId: "customer-wallet", createdAt: now,
        reason: "recharge", paidDeltaPaise: 500, promoDeltaPaise: 0, referenceId: "private",
      })),
      { id: "other-entry", walletId: "other-wallet", createdAt: now },
    ]);
    const request = (token?: string, after?: string) => GET(new Request(
      "http://localhost/api/account/transactions" + (after ? "?after=" + after : ""),
      { headers: token ? { Authorization: "Bearer " + token } : {} },
    ));
    assert.equal((await request()).status, 401);
    assert.equal((await request("customer", "other-entry")).status, 400);
    const first = await (await request("customer")).json();
    assert.equal(first.transactions.length, 25);
    assert.equal(first.transactions[0].id, "25");
    assert.ok(first.transactions.every((entry: object) => !("walletId" in entry) && !("referenceId" in entry)));
    const last = await (await request("customer", first.nextCursor)).json();
    assert.equal(last.transactions[0].id, "00");
    assert.equal(last.nextCursor, null);

    await db.collection("payment_orders").insertMany([
      { id: "pending", userId: "customer", status: "pending" },
      { id: "failed", userId: "customer", status: "failed" },
      { id: "paid", userId: "customer", status: "paid" },
      { id: "other-pending", userId: "other", status: "pending" },
    ].map(order => ({
      ...order, brandId: "demo", currency: "INR", amountPaise: 500, provider: "razorpay",
      providerPaymentId: "private", createdAt: now,
    })));
    const combined = await (await request("customer")).json();
    assert.deepEqual(combined.transactions.slice(0, 2).map((entry: { status: string }) => entry.status), ["pending", "failed"]);
    assert.ok(combined.transactions.every((entry: object) => !("providerPaymentId" in entry)));
    assert.equal((await request("customer", "order:other-pending")).status, 400);
    const fromAttempt = await (await request("customer", "order:failed")).json();
    assert.equal(fromAttempt.transactions[0].id, "25");
  } finally {
    try { await db.dropDatabase(); } finally { await Promise.all([client.close(), closeDatabase()]); }
  }
});
