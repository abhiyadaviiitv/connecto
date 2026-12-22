import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { linkedStaffId, staffAccessForIdentity, staffPermissionsFor } from "../src/server/modules/auth/staff-access";

test("staff permissions are scoped to assigned roles and revoked on removal", async () => {
  const client = new MongoClient("mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", {
    serverSelectionTimeoutMS: 5000, monitorCommands: true,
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
    await db.collection("users").insertMany([
      { id: "staff", role: "admin", accountStatus: "active", isDummy: false },
      { id: "customer", role: "customer", accountStatus: "active", isDummy: false },
    ]);
    await db.collection("auth_identities").insertMany([
      { provider: "firebase", providerUid: "staff-firebase", userId: "staff" },
      { provider: "firebase", providerUid: "customer-firebase", userId: "customer" },
    ]);
    assert.equal(await linkedStaffId(db, "staff-firebase"), "staff");
    const operations: string[] = [];
    const observe = ({ commandName }: { commandName: string }) => operations.push(commandName);
    client.on("commandStarted", observe);
    assert.deepEqual(await staffAccessForIdentity(db, "staff-firebase"), {
      adminId: "staff", permissions: ["hosts.review", "audit.read"],
    });
    client.off("commandStarted", observe);
    assert.deepEqual(operations.filter((name) => name !== "endSessions"), ["aggregate"]);
    assert.equal(await staffAccessForIdentity(db, "customer-firebase"), null);
    assert.equal(await staffAccessForIdentity(db, "unknown"), null);
    assert.deepEqual(await staffPermissionsFor(db, "staff"), ["hosts.review", "audit.read"]);
    assert.deepEqual(await staffPermissionsFor(db, "unassigned"), []);
    assert.deepEqual(await staffPermissionsFor(db, "orphan"), []);
    await db.collection("staff_assignments").deleteOne({ userId: "staff", roleId: "auditor" });
    assert.deepEqual(await staffPermissionsFor(db, "staff"), ["hosts.review"]);
    assert.deepEqual(await staffAccessForIdentity(db, "staff-firebase"), { adminId: "staff", permissions: ["hosts.review"] });
    await db.collection("users").updateOne({ id: "staff" }, { $set: { accountStatus: "suspended" } });
    assert.equal(await staffAccessForIdentity(db, "staff-firebase"), null);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
