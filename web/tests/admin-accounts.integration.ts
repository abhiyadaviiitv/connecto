import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { listAdminAccounts, parseAccountFilters } from "../src/server/modules/accounts/admin-directory";

test("account directory filters, paginates, and returns only staff directory fields", async () => {
  const client = new MongoClient(process.env.ACCOUNTS_TEST_MONGODB_URI ??
    "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", {
    serverSelectionTimeoutMS: 5_000,
  });
  const db = client.db(`ct_accounts_${randomUUID().replaceAll("-", "")}`);
  try {
    await client.connect();
  } catch (error) {
    await client.close();
    throw error;
  }
  try {
    const customer = { role: "customer", accountStatus: "active", isDummy: false, ageVerified: true };
    await db.collection("users").insertMany([
      ...Array.from({ length: 26 }, (_, index) => ({
        ...customer, id: `customer-${index}`, displayName: `Customer ${index}`, createdAt: new Date(index),
      })),
      { ...customer, id: "host-1", role: "host", accountStatus: "pending", displayName: "Host [A]", createdAt: new Date(100), email: "private@example.invalid" },
      { ...customer, id: "staff", role: "admin", displayName: "Staff", createdAt: new Date(101) },
      { ...customer, id: "dummy", isDummy: true, displayName: "Dummy", createdAt: new Date(102) },
    ]);
    const page1 = await listAdminAccounts(db, parseAccountFilters({ role: "customer" }));
    assert.equal(page1.accounts.length, 25);
    assert.equal(page1.hasNextPage, true);
    assert.equal(page1.accounts[0].id, "customer-25");
    const page2 = await listAdminAccounts(db, parseAccountFilters({ role: "customer", page: "2" }));
    assert.deepEqual(page2.accounts.map(({ id }) => id), ["customer-0"]);
    const host = await listAdminAccounts(db, parseAccountFilters({ role: "host", status: "pending", q: "[a]" }));
    assert.deepEqual(host.accounts, [{
      id: "host-1", displayName: "Host [A]", role: "host", accountStatus: "pending",
      ageVerified: true, reportedAge: null, createdAt: new Date(100),
    }]);
    await db.collection("users").updateOne({ id: "host-1" }, { $set: { birthDate: new Date("1990-01-01") } });
    const reported = (await listAdminAccounts(db, parseAccountFilters({ q: "host-1" }))).accounts[0];
    assert.equal(reported.reportedAge, "adult");
    assert.ok(!("birthDate" in reported));
    for (const q of ["staff", "dummy", ".*"]) {
      assert.deepEqual((await listAdminAccounts(db, parseAccountFilters({ q }))).accounts, []);
    }
    assert.equal(parseAccountFilters({ role: ["admin"], page: "99999" }).page, 1);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
