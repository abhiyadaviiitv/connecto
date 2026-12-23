import assert from "node:assert/strict";
import { randomBytes, randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { saveManualPayoutMethod, revealManualPayout } from "../src/server/modules/withdrawals/payout-methods";
import { decideWithdrawal, listWithdrawals } from "../src/server/modules/withdrawals/review";
import { schema } from "../src/server/shared/schema";

test("manual payout destinations are masked, scoped, and require review", async () => {
  const client = new MongoClient("mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 5000 });
  const db = client.db(`ct_manual_payout_${randomUUID().replaceAll("-", "")}`);
  const previous = process.env.MANUAL_PAYOUT_DETAILS_KEY;
  process.env.MANUAL_PAYOUT_DETAILS_KEY = randomBytes(32).toString("hex");
  try {
    await db.createCollection("payout_accounts", { validator: schema.payout_accounts.validator });
    await db.collection("payout_accounts").createIndexes(schema.payout_accounts.indexes);
    await db.collection("users").insertOne({ id: "staff", role: "admin", accountStatus: "active", isDummy: false });
    const bank = {
      type: "bank", bank: "Example Bank", branch: "Fixture Branch", holder: "Fixture Beneficiary",
      accountNumber: "0000111122223333", ifsc: "TEST0000001", accountType: "savings",
    };
    const upiId = "example-beneficiary@testpsp";
    const [upi, bankAccount] = await Promise.all([
      saveManualPayoutMethod(db, "host", { type: "upi", upiId }),
      saveManualPayoutMethod(db, "host", bank),
    ]);
    assert.equal(upi.status, "pending");
    assert.equal(bankAccount.status, "pending");
    assert.notEqual(upi.id, bankAccount.id);
    assert.equal((await saveManualPayoutMethod(db, "host", { type: "upi", upiId })).id, upi.id);
    assert.notEqual((await saveManualPayoutMethod(db, "different-host", { type: "upi", upiId })).id, upi.id);
    await assert.rejects(saveManualPayoutMethod(db, "host", { ...bank, ifsc: "wrong" }), { code: "INVALID_PAYOUT_METHOD" });
    const stored = JSON.stringify(await db.collection("payout_accounts").find({ hostId: "host" }).toArray());
    assert.ok(!stored.includes(upiId));
    assert.ok(!stored.includes(bank.accountNumber));
    assert.ok(!stored.includes(bank.holder));

    const request = { hostId: "host", payoutAccountId: bankAccount.id, amountPaise: 100, status: "pending", operationId: "test-request", currency: "INR", createdAt: new Date() };
    await db.collection("withdrawal_requests").insertMany([
      { ...request, id: "mine" }, { ...request, id: "not-mine", hostId: "another-host" },
    ]);
    const listed = JSON.stringify(await listWithdrawals(db, "pending", 1));
    assert.ok(!listed.includes(bank.accountNumber));
    assert.ok(!listed.includes("encryptedDetails"));
    await assert.rejects(revealManualPayout(db, "staff", "not-mine"), { code: "PAYOUT_DETAILS_UNAVAILABLE" });
    assert.deepEqual(await revealManualPayout(db, "staff", "mine"), bank);
    assert.equal(await db.collection("audit_events").countDocuments({ action: "withdrawal_payout_details_viewed" }), 1);
    await assert.rejects(decideWithdrawal(db, "staff", { id: "mine", status: "approved" }), { code: "PAYOUT_DETAILS_CONFIRMATION_REQUIRED" });
    assert.equal((await db.collection("withdrawal_requests").findOne({ id: "mine" }))?.status, "pending");
    await decideWithdrawal(db, "staff", { id: "mine", status: "approved", payoutVerified: true });
    assert.equal((await db.collection("payout_accounts").findOne({ id: bankAccount.id }))?.status, "approved");
  } finally {
    if (previous === undefined) delete process.env.MANUAL_PAYOUT_DETAILS_KEY;
    else process.env.MANUAL_PAYOUT_DETAILS_KEY = previous;
    await db.dropDatabase();
    await client.close();
  }
});
