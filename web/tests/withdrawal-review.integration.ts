import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import {
  addDemoWithdrawal, decideDemoWithdrawal, listWithdrawals,
} from "../src/server/modules/withdrawals/review";

test("staff can review and process a demo withdrawal once without affecting ledgers", async () => {
  const client = new MongoClient("mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", {
    serverSelectionTimeoutMS: 8_000,
  });
  const db = client.db("connecto_dev");
  const adminId = `test_admin_${randomUUID()}`;
  const ids: string[] = [];
  try {
    await db.collection("users").insertOne({
      id: adminId, role: "admin", accountStatus: "active", isDummy: false,
      ageVerified: false, brandIds: [], displayName: "Test withdrawal reviewer", createdAt: new Date(),
    });
    await assert.rejects(addDemoWithdrawal(db, "missing-admin"), { code: "ADMIN_REQUIRED" });
    await assert.rejects(addDemoWithdrawal(client.db("connecto_test"), adminId), { code: "WITHDRAWAL_DEMO_DISABLED" });
    const id = await addDemoWithdrawal(db, adminId);
    ids.push(id);
    const pending = await listWithdrawals(db, "pending", 1);
    assert.equal(pending.withdrawals.find((row) => row.id === id)?.payoutLabel, "Demo bank account");
    await assert.rejects(decideDemoWithdrawal(db, adminId, { id, status: "rejected", reason: " " }), {
      code: "INVALID_WITHDRAWAL_DECISION",
    });
    await assert.rejects(decideDemoWithdrawal(db, adminId, { id, status: "processing" }), {
      code: "WITHDRAWAL_CONFLICT",
    });
    const reviews = await Promise.allSettled([
      decideDemoWithdrawal(db, adminId, { id, status: "approved" }),
      decideDemoWithdrawal(db, adminId, { id, status: "approved" }),
    ]);
    assert.equal(reviews.filter(({ status }) => status === "fulfilled").length, 1);
    assert.ok(reviews.some((result) => result.status === "rejected" && result.reason.code === "WITHDRAWAL_CONFLICT"));
    await decideDemoWithdrawal(db, adminId, { id, status: "processing" });
    assert.equal((await db.collection("withdrawal_requests").findOne({ id }))?.status, "processing");
    assert.equal(await db.collection("audit_events").countDocuments({ targetId: id, actorId: adminId }), 3);
    assert.equal(await db.collection("withdrawal_holds").countDocuments({ withdrawalId: id }), 0);
    assert.equal(await db.collection("earnings_ledger").countDocuments({ referenceId: id }), 0);

    const rejected = await addDemoWithdrawal(db, adminId);
    ids.push(rejected);
    await decideDemoWithdrawal(db, adminId, { id: rejected, status: "rejected", reason: "Demo rejection" });
    const record = await db.collection("withdrawal_requests").findOne({ id: rejected });
    assert.equal(record?.status, "rejected");
    assert.equal(record?.reason, "Demo rejection");
  } finally {
    try {
      await db.collection("audit_events").deleteMany({ actorId: adminId, targetId: { $in: ids } });
      await db.collection("withdrawal_requests").deleteMany({ id: { $in: ids }, hostId: "demo-withdrawal-host" });
      await db.collection("users").deleteOne({ id: adminId });
    } finally {
      await client.close();
    }
  }
});
