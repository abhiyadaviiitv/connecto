import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { applyWalletOperation, getWalletBalance } from "../src/server/modules/wallet/ledger";
import { schema } from "../src/server/shared/schema";

test("wallet operations atomically record balances, replay, and reject overspending", async () => {
  const client = new MongoClient(process.env.WALLET_TEST_MONGODB_URI ??
    "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 5_000 });
  const db = client.db(`ct_wallet_${randomUUID().replaceAll("-", "").slice(0, 24)}`);
  const customer = "customer";
  const credit = { operationId: "payment-1", referenceId: "checkout-1", reason: "recharge" as const, paidDeltaPaise: 600, promoDeltaPaise: 100 };
  const debit = { operationId: "call-1", referenceId: "session-1", reason: "session_charge" as const, paidDeltaPaise: -400, promoDeltaPaise: 0 };
  const balance = (paidPaise: number, promoPaise: number) =>
    ({ currency: "INR", paidPaise, promoPaise, totalPaise: paidPaise + promoPaise });
  try {
    for (const name of ["users", "wallets", "wallet_ledger_entries"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    const now = new Date();
    await db.collection("users").insertMany([customer, "other"].map((id) => ({
      id, role: "customer", accountStatus: "active", isDummy: false, ageVerified: true,
      displayName: id, brandIds: ["brand"], createdAt: now,
    })));
    assert.deepEqual(await getWalletBalance(db, customer), balance(0, 0));
    assert.equal(await db.collection("wallets").countDocuments(), 0);
    await assert.rejects(applyWalletOperation(db, customer, debit), { code: "INSUFFICIENT_WALLET_BALANCE" });
    await assert.rejects(applyWalletOperation(db, "absent", credit), { code: "WALLET_OWNER_NOT_FOUND" });

    const credits = await Promise.all([applyWalletOperation(db, customer, credit), applyWalletOperation(db, customer, credit)]);
    assert.equal(credits.filter((result) => result.applied).length, 1);
    assert.equal(credits[0].entry.id, credits[1].entry.id);
    assert.deepEqual(await getWalletBalance(db, customer), balance(600, 100));
    await assert.rejects(applyWalletOperation(db, customer, { ...credit, paidDeltaPaise: 601 }), { code: "WALLET_OPERATION_CONFLICT" });

    const charges = await Promise.allSettled([
      applyWalletOperation(db, customer, debit),
      applyWalletOperation(db, customer, { ...debit, operationId: "call-2" }),
    ]);
    assert.equal(charges.filter((charge) => charge.status === "fulfilled").length, 1);
    const rejected = charges.find((charge) => charge.status === "rejected");
    assert.equal(rejected?.reason.code, "INSUFFICIENT_WALLET_BALANCE");
    assert.deepEqual(await getWalletBalance(db, customer), balance(200, 100));
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments(), 2);
    assert.deepEqual(await getWalletBalance(db, "other"), balance(0, 0));

    await db.collection("wallets").insertOne({
      id: "old-wallet", userId: "other", currency: "INR", paidPaise: 77, promoPaise: 31, createdAt: now,
    });
    assert.deepEqual(await getWalletBalance(db, "other"), balance(77, 31));
    await assert.rejects(applyWalletOperation(db, "other", { ...credit, paidDeltaPaise: Number.MAX_SAFE_INTEGER }), { code: "WALLET_BALANCE_LIMIT" });
    assert.deepEqual(await getWalletBalance(db, "other"), balance(77, 31));
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments(), 2);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
