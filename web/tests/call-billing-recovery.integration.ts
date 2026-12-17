import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { billDueSessions } from "../src/server/modules/billing/connected-calls";
import { reconcileCallReport } from "../src/server/modules/billing/reconciliation";
import { getWalletBalance } from "../src/server/modules/wallet/ledger";
import { schema } from "../src/server/shared/schema";

test("overlapping call billing workers recover after a failed transaction without double charging", async () => {
  const uri = "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true";
  const clients = Array.from({ length: 4 }, () => new MongoClient(uri, { serverSelectionTimeoutMS: 5_000 }));
  const [owner, workerA, workerB, restarted] = clients;
  const database = "ct_day28_" + randomUUID().replaceAll("-", "").slice(0, 24);
  const db = owner.db(database);
  const start = new Date("2026-01-01T00:00:00Z");
  const due = new Date(start.getTime() + 60_000);
  const brands = ["demo_brand_a", "demo_brand_b", "demo_brand_c"];
  const count = 24;
  const calls = Array.from({ length: count }, (_, index) => ({
    id: `call-${index}`,
    customerId: `customer-${index}`,
    hostId: `host-${index}`,
    brandId: brands[index % brands.length],
    service: index % 2 === 0 ? "audio" : "video",
    status: "connected",
    priceSnapshot: { amountPaise: 600, currency: "INR", unit: "minute",
      rateVersion: 1, hostShareBps: 5000, billingIncrementSeconds: 60 },
    idempotencyKey: `req-${index}`,
    chargedPaise: 0,
    connectedSeconds: 0,
    createdAt: start,
    connectedAt: start,
    nextDueAt: due,
  }));
  const delayed = calls[0];

  try {
    for (const name of ["users", "wallets", "wallet_ledger_entries", "interaction_sessions",
      "billing_entries", "host_reservations", "earnings_accounts", "earnings_ledger"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    await db.collection("users").insertMany(calls.map(call => ({
      id: call.customerId, displayName: call.customerId, role: "customer", accountStatus: "active",
      ageVerified: true, isDummy: false, brandIds: brands, createdAt: start,
    })));
    await db.collection("wallets").insertMany(calls.map(call => ({
      id: `wallet-${call.customerId}`, userId: call.customerId, currency: "INR",
      paidPaise: 1_200, promoPaise: 0, createdAt: start,
    })));
    await db.collection("earnings_accounts").insertOne({
      id: "recovery-fixture", hostId: delayed.hostId, currency: "INR",
      availablePaise: Number.MAX_SAFE_INTEGER, heldPaise: 0, paidOutPaise: 0, createdAt: start,
    });
    await db.collection("interaction_sessions").insertMany(calls);

    const passes = await Promise.all([
      billDueSessions(workerA.db(database), due),
      billDueSessions(workerB.db(database), due),
    ]);
    assert.equal(passes.reduce((sum, pass) => sum + pass.processed, 0), count - 1);
    assert.ok(passes.some(pass => pass.failed > 0));
    assert.equal(await db.collection("billing_entries").countDocuments({ sessionId: delayed.id }), 0);
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments({ referenceId: delayed.id }), 0);
    assert.equal((await getWalletBalance(db, delayed.customerId)).paidPaise, 1_200);
    assert.equal((await db.collection("interaction_sessions").findOne({ id: delayed.id }))?.chargedPaise, 0);

    await Promise.all([workerA.close(), workerB.close()]);
    await db.collection("earnings_accounts").updateOne({ hostId: delayed.hostId }, { $set: { availablePaise: 0 } });
    const recovered = restarted.db(database);
    assert.deepEqual(await billDueSessions(recovered, due), { processed: 1, insufficient: 0, failed: 0 });
    assert.deepEqual(await billDueSessions(recovered, due), { processed: 0, insufficient: 0, failed: 0 });
    assert.equal(await db.collection("wallets").countDocuments({ paidPaise: 600 }), count);
    assert.equal(await db.collection("earnings_accounts").countDocuments({ availablePaise: 300 }), count);
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments(), count);
    assert.equal(await db.collection("earnings_ledger").countDocuments(), count);
    assert.deepEqual(await reconcileCallReport(db), {
      totals: { entries: count, charges: count * 600, host: count * 300, platform: count * 300, mismatches: 0 },
      ledgers: { checked: count, walletMismatches: 0, earningsMismatches: 0 },
    });
  } finally {
    try { await db.dropDatabase(); } finally { await Promise.all(clients.map(client => client.close())); }
  }
});
