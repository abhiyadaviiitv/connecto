import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { staffPermissionsFor } from "../src/server/modules/auth/staff-access";

test("staff permissions are scoped to assigned roles and revoked on removal", async () => {
  const client = new MongoClient("mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", {
    serverSelectionTimeoutMS: 5000,
  });
  const db = client.db(`ct_staff_${randomUUID().replaceAll("-", "")}`);
  await client.connect();
  try {
    await db.collection("staff_roles").insertMany([
      { id: "reviewer", permissionKeys: ["hosts.review", "unknown"] },
      { id: "auditor", permissionKeys: ["audit.read"] },
    ]);
    await db.collection("staff_assignments").insertMany([
      { userId: "staff", roleId: "reviewer" },
      { userId: "staff", roleId: "auditor" },
      { userId: "orphan", roleId: "missing" },
    ]);
    assert.deepEqual(await staffPermissionsFor(db, "staff"), ["hosts.review", "audit.read"]);
    assert.deepEqual(await staffPermissionsFor(db, "unassigned"), []);
    assert.deepEqual(await staffPermissionsFor(db, "orphan"), []);
    await db.collection("staff_assignments").deleteOne({ userId: "staff", roleId: "auditor" });
    assert.deepEqual(await staffPermissionsFor(db, "staff"), ["hosts.review"]);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
