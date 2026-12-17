import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { exportAuditCsv, listAdminContent, operationalMetrics, saveAdminContent } from "../src/server/modules/admin/operations";
import { schema } from "../src/server/shared/schema";

test("admin operations restrict metrics, audit CMS updates, and sanitize CSV exports", async () => {
  const client = new MongoClient("mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 5000 });
  const db = client.db(`ct_ops_${randomUUID().replaceAll("-", "")}`);
  await client.connect();
  try {
    for (const name of ["cms_content", "audit_events"] as const) {
      await db.createCollection(name, { validator: schema[name].validator });
      await db.collection(name).createIndexes(schema[name].indexes);
    }
    const now = new Date();
    await db.collection("brands").insertMany([{ id: "on", name: "Connecto", enabled: true }, { id: "off", name: "Disabled", enabled: false }]);
    await db.collection("users").insertMany([
      { role: "customer", accountStatus: "active", isDummy: false, createdAt: now },
      { role: "host", accountStatus: "active", isDummy: false, createdAt: now },
      { role: "customer", accountStatus: "active", isDummy: true, createdAt: now },
      { role: "admin", accountStatus: "active", isDummy: false, createdAt: now },
    ]);
    await db.collection("reports").insertOne({ status: "open" });
    assert.deepEqual(await operationalMetrics(db, [], now), []);
    assert.deepEqual(await operationalMetrics(db, ["accounts.read"], now), [
      { label: "Active customers", value: 1 }, { label: "Active hosts", value: 1 },
      { label: "New accounts in the last 7 days", value: 2 },
    ]);
    assert.deepEqual(await operationalMetrics(db, ["reports.review"], now), [{ label: "Open reports", value: 1 }]);

    const entry = { brandId: "on", key: "faq.support", locale: "en", content: "Draft help", published: false, reason: "Add support copy" };
    await assert.rejects(saveAdminContent(db, "admin", { ...entry, brandId: "off" }), { code: "CONTENT_BRAND_UNAVAILABLE" });
    await assert.rejects(saveAdminContent(db, "admin", { ...entry, reason: "" }), { code: "INVALID_CONTENT" });
    await saveAdminContent(db, "admin", entry);
    await saveAdminContent(db, "admin", { ...entry, published: true, content: "Published help" });
    const { entries } = await listAdminContent(db, "on");
    assert.equal(entries.length, 1);
    assert.equal(entries[0].content, "Published help");
    assert.equal(entries[0].published, true);
    assert.equal(await db.collection("audit_events").countDocuments({ action: "cms_content_saved", targetId: entries[0].id }), 2);

    await db.collection("audit_events").insertOne({
      id: "unsafe", actorId: "=1+1", action: 'look,"up"', targetType: "staff", targetId: "id",
      createdAt: now, metadata: { omitted: "private-example" },
    });
    await assert.rejects(exportAuditCsv(db, "admin", " "), { code: "EXPORT_REASON_REQUIRED" });
    const csv = await exportAuditCsv(db, "admin", "Day 23 test export");
    assert.ok(csv.includes('"' + "'=1+1" + '"'));
    assert.ok(csv.includes('"look,""up"""'));
    assert.ok(!csv.includes("private-example"));
    assert.equal(await db.collection("audit_events").countDocuments({ action: "audit_csv_exported", actorId: "admin" }), 1);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
