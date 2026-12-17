import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { POST } from "../app/api/safety/route";
import { applySafetyAction, decideReport, listReports, safetyAction } from "../src/server/modules/moderation/safety";
import { schema } from "../src/server/shared/schema";

test("reports and blocks are scoped to members and moderation changes are audited once", async () => {
  assert.equal((await POST(new Request("http://localhost/api/safety", { method: "POST" }))).status, 401);
  const client = new MongoClient("mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 5000 });
  const db = client.db(`ct_safety_${randomUUID().replaceAll("-", "")}`);
  try {
    await client.connect();
    for (const key of ["blocks", "reports", "audit_events"] as const) {
      await db.createCollection(key, { validator: schema[key].validator });
      await db.collection(key).createIndexes(schema[key].indexes);
    }
    const actor = { id: "customer", role: "customer", accountStatus: "active", ageVerified: true, brandIds: ["shared"] } as const;
    const customer = { ...actor, brandIds: [...actor.brandIds] };
    await db.collection("brands").insertOne({ id: "shared", enabled: true });
    await db.collection("users").insertMany([
      { id: "host", role: "host", accountStatus: "active", brandIds: ["shared"], isDummy: false },
      { id: "other", role: "host", accountStatus: "active", brandIds: ["other"], isDummy: false },
      { id: "demo_day10_host_01", role: "host", accountStatus: "active", brandIds: ["shared"], isDummy: true },
      { id: "staff", role: "admin", accountStatus: "active", isDummy: false },
    ]);
    await assert.rejects(applySafetyAction(db, customer, { action: "block", targetId: "other" }), { code: "SAFETY_TARGET_NOT_FOUND" });
    await assert.rejects(applySafetyAction(db, customer, { action: "block", targetId: "demo_day10_host_01" }), { code: "SAFETY_TARGET_NOT_FOUND" });
    assert.equal(safetyAction.safeParse({ action: "report", targetId: "host", reason: "   " }).success, false);
    await Promise.all([1, 2].map(() => applySafetyAction(db, customer, { action: "block", targetId: "host" })));
    assert.equal(await db.collection("blocks").countDocuments({ blockerId: "customer", blockedId: "host" }), 1);
    await applySafetyAction(db, customer, { action: "report", targetId: "host", reason: "Abusive language" });
    const [report] = (await listReports(db, "open", 1)).reports;
    assert.equal(report.reporterId, "customer");
    const decision = { id: report.id, status: "resolved", reason: "Reviewed by staff" };
    await assert.rejects(decideReport(db, "customer", decision), { code: "ADMIN_REQUIRED" });
    await decideReport(db, "staff", { ...decision, status: "reviewing" });
    const results = await Promise.allSettled([decideReport(db, "staff", decision), decideReport(db, "staff", decision)]);
    assert.equal(results.filter(({ status }) => status === "fulfilled").length, 1);
    assert.equal((await listReports(db, "resolved", 1)).reports[0].resolution, decision.reason);
    assert.equal(await db.collection("audit_events").countDocuments({ targetId: report.id }), 3);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
