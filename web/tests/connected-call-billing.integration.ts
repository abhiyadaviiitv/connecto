import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { billConnectedSession, billDueSessions, endUnaffordableCalls } from "../src/server/modules/billing/connected-calls";
import { getEarningsStatement, holdEarnings, releaseHold, settleHold } from "../src/server/modules/billing/earnings";
import { decideWithdrawal } from "../src/server/modules/withdrawals/review";
import { reconcileCallCharges, reconcileCallReport } from "../src/server/modules/billing/reconciliation";
import { previewMessageRetention } from "../src/server/modules/chat/retention";
import { getWalletBalance } from "../src/server/modules/wallet/ledger";
import { completeSandboxOrder, createSandboxOrder } from "../src/server/modules/payments/recharge";
import { recordRtcPresence } from "../src/server/modules/sessions/calls";
import { schema } from "../src/server/shared/schema";

test("connected call billing uses the saved rate and commits each elapsed increment once", async () => {
  const client = new MongoClient(process.env.BILLING_TEST_MONGODB_URI ??
    "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 5_000 });
  const db = client.db(`ct_bill_${randomUUID().replaceAll("-", "").slice(0, 24)}`);
  const connectedAt = new Date("2026-01-01T00:00:00Z");
  const at = (seconds: number) => new Date(connectedAt.getTime() + seconds * 1000);
  try {
    for (const name of ["users", "wallets", "wallet_ledger_entries", "interaction_sessions", "billing_entries", "brands", "recharge_packages", "payment_orders", "host_reservations", "earnings_accounts", "earnings_ledger", "withdrawal_holds", "withdrawal_requests", "audit_events", "messages"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    const customerId = "customer";
    await db.collection("users").insertOne({
      id: customerId, displayName: "Customer", role: "customer", accountStatus: "active",
      ageVerified: true, isDummy: false, brandIds: ["brand"], createdAt: connectedAt,
    });
    const actor = { id: customerId, role: "customer", accountStatus: "active", ageVerified: true, brandIds: ["brand"] } satisfies import("../src/server/modules/auth/identity").Account;
    await db.collection("brands").insertOne({
      id: "brand", name: "Test", slug: "test", enabled: true, theme: {}, createdAt: connectedAt,
    });
    await db.collection("recharge_packages").insertOne({
      id: "package", brandId: "brand", enabled: true, label: "Test", currency: "INR",
      pricePaise: 800, creditPaise: 800, bonusPaise: 300, createdAt: connectedAt,
    });
    const order = await createSandboxOrder(db, actor, { packageId: "package", pricePaise: 800, creditPaise: 800, bonusPaise: 300 }, "bill-test-recharge");
    await completeSandboxOrder(db, actor, order.order.id, "paid");
    const call = {
      id: "connected", brandId: "brand", customerId, hostId: "host", service: "video",
      status: "connected", connectedAt, nextDueAt: at(15), idempotencyKey: "connected",
      priceSnapshot: { amountPaise: 700, unit: "minute", rateVersion: 1,
        currency: "INR", hostShareBps: 5000, billingIncrementSeconds: 15 },
      createdAt: connectedAt, chargedPaise: 0, connectedSeconds: 0,
    };
    await db.collection("interaction_sessions").insertMany([
      { ...call }, { ...call, id: "accepted", idempotencyKey: "accepted", status: "accepted" },
    ]);
    assert.equal(await billConnectedSession(db, call.id, at(14)), false);
    const raced = await Promise.all([
      billConnectedSession(db, call.id, at(46)), billConnectedSession(db, call.id, at(46)),
    ]);
    assert.equal(raced.filter(Boolean).length, 1);
    assert.deepEqual(await billDueSessions(db, at(60)), { processed: 1, insufficient: 0, failed: 0 });
    const entries = await db.collection("billing_entries").find({ sessionId: call.id }).sort({ createdAt: 1 }).toArray();
    assert.deepEqual(entries.map(row => row.customerChargePaise), [525, 175]);
    assert.deepEqual(entries.map(row => row.hostCreditPaise), [262, 88]);
    assert.equal(entries.reduce((total, row) => total + row.platformPaise, 0), 350);
    assert.deepEqual(await getWalletBalance(db, customerId), {
      currency: "INR", paidPaise: 100, promoPaise: 300, totalPaise: 400,
    });
    await endUnaffordableCalls(db, at(75));
    const exhausted = await db.collection("interaction_sessions").findOne({ id: call.id });
    assert.equal(exhausted?.status, "completed");
    assert.equal(exhausted?.endReason, "insufficient_balance");
    assert.equal((await getWalletBalance(db, customerId)).paidPaise, 100);
    assert.equal((await db.collection("interaction_sessions").findOne({ id: call.id }))?.chargedPaise, 700);
    assert.equal(await db.collection("billing_entries").countDocuments(), 2);
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments(), 3);

    const rtc = {
      ...call, id: "rtc", idempotencyKey: "rtc", status: "accepted",
      priceSnapshot: { ...call.priceSnapshot, amountPaise: 120 },
    };
    delete (rtc as Partial<typeof rtc>).connectedAt;
    delete (rtc as Partial<typeof rtc>).nextDueAt;
    await db.collection("interaction_sessions").insertOne(rtc);
    await db.collection("host_reservations").insertOne({
      id: "rtc", sessionId: "rtc", customerId, hostId: "host", expiresAt: at(120), createdAt: connectedAt,
    });
    await recordRtcPresence(db, "rtc", 101, 10, at(10), true);
    assert.equal((await db.collection("interaction_sessions").findOne({ id: "rtc" }))?.status, "accepted");
    await recordRtcPresence(db, "rtc", 102, 12, at(12), true);
    await recordRtcPresence(db, "rtc", 102, 11, at(13), false);
    assert.equal((await db.collection("interaction_sessions").findOne({ id: "rtc" }))?.status, "connected");
    assert.deepEqual(await billDueSessions(db, at(55), true), { processed: 0, insufficient: 0, failed: 0 });
    await recordRtcPresence(db, "rtc", 101, 59, at(59), false);
    await recordRtcPresence(db, "rtc", 101, 59, at(59), false);
    assert.deepEqual(await billDueSessions(db, at(60), true), { processed: 0, insufficient: 0, failed: 0 });
    await recordRtcPresence(db, "rtc", 102, 63, at(63), false);
    const final = await Promise.all([billDueSessions(db, at(90), true), billDueSessions(db, at(90), true)]);
    assert.equal(final[0].processed + final[1].processed, 1);
    const settled = await db.collection("interaction_sessions").findOne({ id: "rtc" });
    assert.equal(settled?.connectedSeconds, 47);
    assert.equal(settled?.chargedPaise, 90);
    assert.ok(settled?.billingFinalizedAt);
    assert.equal((await getWalletBalance(db, customerId)).paidPaise, 10);
    assert.equal(await db.collection("billing_entries").countDocuments({ sessionId: "rtc" }), 1);
    assert.equal(await db.collection("host_reservations").countDocuments({ sessionId: "rtc" }), 0);
    const transact = <T>(callback: (session: import("mongodb").ClientSession) => Promise<T>) =>
      client.withSession((session) => session.withTransaction(() => callback(session)));
    assert.equal((await getEarningsStatement(db, "host")).availablePaise, 395);
    const holds = await Promise.allSettled(["first", "second"].map(id =>
      transact(session => holdEarnings(db, session, id, "host", 300))));
    assert.equal(holds.filter(result => result.status === "fulfilled").length, 1);
    const winner = holds[0].status === "fulfilled" ? "first" : "second";
    await transact(session => releaseHold(db, session, winner));
    await transact(session => releaseHold(db, session, winner));
    await transact(session => holdEarnings(db, session, "payout", "host", 300));
    await transact(session => settleHold(db, session, "payout", "confirmed-payout"));
    await transact(session => settleHold(db, session, "payout", "confirmed-payout"));
    await assert.rejects(transact(session => releaseHold(db, session, "payout")));
    await db.collection("users").insertOne({
      id: "reviewer", displayName: "Reviewer", role: "admin", accountStatus: "active",
      ageVerified: false, isDummy: false, brandIds: [], createdAt: connectedAt,
    });
    for (const id of ["reject", "confirm"]) {
      await transact(async session => {
        await holdEarnings(db, session, id, "host", 30);
        await db.collection("withdrawal_requests").insertOne({
          id, hostId: "host", payoutAccountId: "bank", amountPaise: 30, currency: "INR",
          status: "pending", operationId: id, createdAt: connectedAt,
        }, { session });
      });
    }
    await assert.rejects(decideWithdrawal(db, "missing", { id: "reject", status: "rejected", reason: "Invalid details" }), { code: "ADMIN_REQUIRED" });
    await decideWithdrawal(db, "reviewer", { id: "reject", status: "rejected", reason: "Invalid details" });
    await decideWithdrawal(db, "reviewer", { id: "confirm", status: "approved" });
    await decideWithdrawal(db, "reviewer", { id: "confirm", status: "processing" });
    const paid = { id: "confirm", status: "paid", payoutReference: "confirmed-bank-transfer" };
    assert.equal(await decideWithdrawal(db, "reviewer", paid), "host");
    await assert.rejects(decideWithdrawal(db, "reviewer", paid), { code: "WITHDRAWAL_CONFLICT" });
    const statement = await getEarningsStatement(db, "host");
    assert.equal(statement.availablePaise, 65);
    assert.equal(statement.heldPaise, 0);
    assert.equal(statement.paidOutPaise, 330);
    assert.deepEqual(await reconcileCallCharges(db), { entries: 3, charges: 790, host: 395, platform: 395, mismatches: 0 });
    await recordRtcPresence(db, "rtc", 102, 64, at(75), false);
    assert.equal((await billDueSessions(db, at(100), true)).processed, 0);
    const billing = db.collection("billing_entries");
    const original = await billing.findOne({ sessionId: "rtc" });
    assert.ok(original);
    assert.deepEqual((await reconcileCallReport(db)).ledgers, { checked: 3, walletMismatches: 0, earningsMismatches: 0 });
    const operationId = original.operationId;
    await db.collection("wallet_ledger_entries").updateOne({ operationId }, { $set: { walletId: "wrong-wallet" } });
    await db.collection("earnings_ledger").updateOne({ operationId }, { $set: { hostId: "wrong-host" } });
    assert.deepEqual((await reconcileCallReport(db)).ledgers, { checked: 3, walletMismatches: 1, earningsMismatches: 1 });

    await billing.updateOne({ _id: original._id }, { $inc: { platformPaise: 1 } });
    assert.equal((await reconcileCallCharges(db)).mismatches, 1);
    const messages = db.collection("messages");
    await messages.insertMany([
      { id: "older-text", type: "text", createdAt: at(1) },
      { id: "older-image", type: "image", createdAt: at(2) },
      { id: "exact-cutoff", type: "text", createdAt: at(3) },
    ].map(row => ({
      senderId: "customer", conversationId: "chat", sessionId: "chat",
      clientMessageId: row.id, deliveryStatus: "sent", ...row,
    })));
    assert.deepEqual(await previewMessageRetention(db, at(3)), { messages: 2, images: 1 });
    assert.deepEqual(await previewMessageRetention(db, at(1)), { messages: 0, images: 0 });
    await assert.rejects(previewMessageRetention(db, new Date(NaN)), RangeError);
    assert.equal(await messages.countDocuments(), 3);
    assert.equal(await db.collection("audit_events").countDocuments({ actorId: "reviewer" }), 4);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
