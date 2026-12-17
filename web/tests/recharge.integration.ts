import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import type { Account } from "../src/server/modules/auth/identity";
import { listFinance, refundSandboxRecharge, saveRechargePackage } from "../src/server/modules/payments/admin-finance";
import { applyWalletOperation, getWalletBalance } from "../src/server/modules/wallet/ledger";
import { completeSandboxOrder, latestSandboxOrder, createSandboxOrder, listRechargePackages, sandboxRechargeEnabled } from "../src/server/modules/payments/recharge";
import { schema } from "../src/server/shared/schema";

test("recharge scope, server pricing and concurrent order retries", async () => {
  const client = new MongoClient(process.env.RECHARGE_TEST_MONGODB_URI ??
    "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 15_000 });
  const db = client.db(`ct_pay_${randomUUID().replaceAll("-", "").slice(0, 25)}`);
  const actor: Account = { id: "buyer", role: "customer", accountStatus: "active", ageVerified: true, brandIds: ["allowed", "disabled"] };
  const quote = { packageId: "standard", pricePaise: 10000, creditPaise: 10000, bonusPaise: 1000 };
  const now = new Date();
  let testError: unknown;
  try {
    for (const name of ["brands", "recharge_packages", "payment_orders", "users", "wallets", "wallet_ledger_entries", "audit_events"] as const) {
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
    // A dropped response after commit must be recoverable through a fresh request.
    assert.deepEqual(await latestSandboxOrder(db, actor), settlements[0]);
    assert.deepEqual(await completeSandboxOrder(db, actor, first.order.id, "paid"), settlements[0]);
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
    await db.collection("users").insertOne({
      id: "finance-admin", displayName: "Finance tester", role: "admin", accountStatus: "active",
      isDummy: false, ageVerified: false, brandIds: [], createdAt: now,
    });
    const admin = "finance-admin";
    const pack = { id: "admin-package", brandId: "allowed", label: "Admin package", pricePaise: 2500,
      creditPaise: 2500, bonusPaise: 100, enabled: true, revision: null };
    await assert.rejects(saveRechargePackage(db, actor.id, pack), { code: "ADMIN_REQUIRED" });
    await saveRechargePackage(db, admin, pack);
    assert.ok((await listRechargePackages(db, actor)).some(row => row.id === pack.id && row.pricePaise === 2500));
    const saved = (await listFinance(db, 1)).packages.find(row => row.id === pack.id);
    assert.ok(saved?.updatedAt);
    await saveRechargePackage(db, admin, { ...pack, enabled: false, revision: saved.updatedAt.toISOString() });
    await assert.rejects(saveRechargePackage(db, admin, pack), { code: "PACKAGE_CHANGED" });
    assert.ok(!(await listRechargePackages(db, actor)).some(row => row.id === pack.id));

    const refund = { orderId: first.order.id, reason: "Verified sandbox refund" };
    await assert.rejects(refundSandboxRecharge(db, actor.id, refund), { code: "ADMIN_REQUIRED" });
    await assert.rejects(refundSandboxRecharge(db, admin, { orderId: failed.order.id, reason: refund.reason }), { code: "REFUND_UNAVAILABLE" });
    await applyWalletOperation(db, actor.id, {
      operationId: "spend-part", referenceId: "spent", reason: "session_charge", paidDeltaPaise: -100, promoDeltaPaise: 0,
    });
    await assert.rejects(refundSandboxRecharge(db, admin, refund), { code: "INSUFFICIENT_WALLET_BALANCE" });
    assert.ok((await listFinance(db, 1, "paid")).orders.some(order => order.id === first.order.id));
    await applyWalletOperation(db, actor.id, {
      operationId: "restore-part", referenceId: "spent", reason: "refund", paidDeltaPaise: 100, promoDeltaPaise: 0,
    });
    await Promise.all([refundSandboxRecharge(db, admin, refund), refundSandboxRecharge(db, admin, refund)]);
    assert.equal((await listFinance(db, 1, "refunded")).orders[0]?.refundReason, refund.reason);
    assert.equal((await getWalletBalance(db, actor.id)).totalPaise, 0);
    await assert.rejects(completeSandboxOrder(db, actor, first.order.id, "paid"), { code: "RECHARGE_RESULT_CONFLICT" });
    assert.equal((await getWalletBalance(db, actor.id)).totalPaise, 0);
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments({ operationId: `recharge-refund:${first.order.id}` }), 1);
    assert.equal(await db.collection("audit_events").countDocuments({ action: "sandbox_recharge_refunded" }), 1);
    assert.equal(await db.collection("audit_events").countDocuments({ targetId: pack.id }), 2);
  } catch (error) {
    testError = error;
    throw error;
  } finally {
    try {
      await db.dropDatabase();
    } catch (cleanupError) {
      if (!testError) throw cleanupError;
      console.error("Could not clean up isolated recharge test database", db.databaseName);
    } finally {
      await client.close();
    }
  }
});
