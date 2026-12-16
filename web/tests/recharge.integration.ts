import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import type { Account } from "../src/server/modules/auth/identity";
import { getWalletBalance } from "../src/server/modules/wallet/ledger";
import { completeSandboxOrder, latestSandboxOrder, createSandboxOrder, listRechargePackages, sandboxRechargeEnabled } from "../src/server/modules/payments/recharge";
import { schema } from "../src/server/shared/schema";

test("recharge scope, server pricing and concurrent order retries", async () => {
  const client = new MongoClient(process.env.RECHARGE_TEST_MONGODB_URI ??
    "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 5_000 });
  const db = client.db(`ct_pay_${randomUUID().replaceAll("-", "").slice(0, 25)}`);
  const actor: Account = { id: "buyer", role: "customer", accountStatus: "active", ageVerified: true, brandIds: ["allowed", "disabled"] };
  const quote = { packageId: "standard", pricePaise: 10000, creditPaise: 10000, bonusPaise: 1000 };
  const now = new Date();
  try {
    for (const name of ["brands", "recharge_packages", "payment_orders", "users", "wallets", "wallet_ledger_entries"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    await db.collection("brands").insertMany(["allowed", "other", "disabled"].map((id) => ({
      id, name: id, slug: id, enabled: id !== "disabled", theme: {}, createdAt: now,
    })));
    await db.collection("recharge_packages").insertMany([
      { id: "standard", brandId: "allowed", enabled: true },
      { id: "hidden", brandId: "allowed", enabled: false },
      { id: "other-package", brandId: "other", enabled: true },
      { id: "disabled-package", brandId: "disabled", enabled: true },
    ].map(row => ({
      label: row.id, pricePaise: quote.pricePaise, creditPaise: quote.creditPaise,
      bonusPaise: quote.bonusPaise, currency: "INR", createdAt: now, ...row,
    })));
    await db.collection("users").insertOne({
      ...actor, displayName: "Wallet tester", isDummy: false, createdAt: now,
    });
    assert.equal(sandboxRechargeEnabled(db), false);
    assert.deepEqual((await listRechargePackages(db, actor)).map(row => row.id), ["standard"]);
    await assert.rejects(createSandboxOrder(db, actor, { ...quote, pricePaise: 1 }, "order-retry"), { code: "RECHARGE_PRICE_CHANGED" });
    for (const id of ["hidden", "other-package", "disabled-package"]) {
      await assert.rejects(createSandboxOrder(db, actor, { ...quote, packageId: id }, "order-retry"), { code: "RECHARGE_PACKAGE_UNAVAILABLE" });
    }

    const [first, retry] = await Promise.all([
      createSandboxOrder(db, actor, quote, "order-retry"),
      createSandboxOrder(db, actor, quote, "order-retry"),
    ]);
    assert.equal(Number(first.created) + Number(retry.created), 1);
    assert.deepEqual(first.order, retry.order);
    assert.equal(first.order.amountPaise, 10000);
    assert.equal(first.order.bonusPaise, 1000);
    assert.equal(first.order.status, "pending");
    assert.equal(await db.collection("payment_orders").countDocuments(), 1);
    await assert.rejects(createSandboxOrder(db, actor, { ...quote, bonusPaise: 0 }, "order-retry"), { code: "RECHARGE_KEY_CONFLICT" });
    await db.collection("recharge_packages").updateOne({ id: "standard" }, { $set: { pricePaise: 20000 } });
    assert.equal((await createSandboxOrder(db, actor, quote, "order-retry")).order.amountPaise, 10000);
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments(), 0);
    assert.equal(await db.collection("wallets").countDocuments(), 0);

    assert.equal((await latestSandboxOrder(db, actor))?.id, first.order.id);
    await assert.rejects(completeSandboxOrder(db, { ...actor, id: "outsider" }, first.order.id, "paid"),
      { code: "RECHARGE_ORDER_NOT_FOUND" });
    const settlements = await Promise.all([
      completeSandboxOrder(db, actor, first.order.id, "paid"),
      completeSandboxOrder(db, actor, first.order.id, "paid"),
    ]);
    assert.deepEqual(settlements[0], settlements[1]);
    assert.equal(settlements[0].status, "paid");
    assert.deepEqual(await getWalletBalance(db, actor.id), {
      currency: "INR", paidPaise: 10000, promoPaise: 1000, totalPaise: 11000,
    });
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments(), 1);
    await assert.rejects(completeSandboxOrder(db, actor, first.order.id, "failed"),
      { code: "RECHARGE_RESULT_CONFLICT" });

    const newQuote = { ...quote, pricePaise: 20000 };
    const failed = await createSandboxOrder(db, actor, newQuote, "order-failure");
    assert.equal((await completeSandboxOrder(db, actor, failed.order.id, "failed")).status, "failed");
    await assert.rejects(completeSandboxOrder(db, actor, failed.order.id, "paid"),
      { code: "RECHARGE_RESULT_CONFLICT" });
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments(), 1);

    const absentOwner = { ...actor, id: "absent-owner" };
    const uncreditable = await createSandboxOrder(db, absentOwner, newQuote, "order-rollback");
    await assert.rejects(completeSandboxOrder(db, absentOwner, uncreditable.order.id, "paid"),
      { code: "WALLET_OWNER_NOT_FOUND" });
    assert.equal((await latestSandboxOrder(db, absentOwner))?.status, "pending");
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments(), 1);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
