import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import sharp from "sharp";
import { GET as list, POST as create } from "../app/api/account/support/route";
import { GET as detail, POST as reply, PATCH as read } from "../app/api/account/support/[ticketId]/route";
import { firebaseAuth } from "../src/server/modules/auth/firebase";
import { updateSupportTicket } from "../src/server/modules/support/tickets";
import { closeDatabase } from "../src/server/shared/db";
import { schema } from "../src/server/shared/schema";

test("authenticated support keeps tickets, screenshots and staff notes scoped", async (t) => {
  const uri = "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true";
  const client = new MongoClient(uri, { serverSelectionTimeoutMS: 8000 });
  const db = client.db("ct_support_" + randomUUID().replaceAll("-", ""));
  try {
    process.env.MONGODB_URI = uri;
    process.env.MONGODB_DB = db.databaseName;
    process.env.FIREBASE_PROJECT_ID = "demo-connecto-support";
    t.mock.method(firebaseAuth(), "verifyIdToken", async (token: string) => ({ uid: token, email_verified: true }));
    for (const name of ["support_tickets", "support_ticket_messages", "audit_events", "users", "staff_roles", "staff_assignments"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    const createdAt = new Date();
    await db.collection("users").insertMany(["customer", "other", "staff", "restricted"].map(id => ({
      id, displayName: id, role: id === "staff" || id === "restricted" ? "admin" : "customer",
      accountStatus: "active", isDummy: false, ageVerified: true, brandIds: ["demo"], createdAt,
    })));
    await db.collection("staff_roles").insertOne({ id: "support", name: "Support", permissionKeys: ["support.manage"], createdAt });
    await db.collection("staff_assignments").insertOne({ id: "assignment", userId: "staff", roleId: "support", createdAt });
    await db.collection("auth_identities").insertMany(["customer", "other", "staff"].map(userId => ({
      userId, provider: "firebase", providerUid: userId,
    })));
    await db.collection("payment_orders").insertOne({ id: "private-order", userId: "other" });
    const request = (method: string, actor?: string, body?: unknown, query = "") => new Request(
      "http://localhost/api/account/support" + query, {
        method, headers: actor ? { Authorization: "Bearer " + actor } : {},
        body: body === undefined ? undefined : JSON.stringify(body),
      },
    );
    assert.equal((await list(request("GET"))).status, 401);
    assert.equal((await list(request("GET", "staff"))).status, 403);
    const payload = { requestId: "request-123", category: "recharge", subject: "Recharge missing", description: "Please check this recharge" };
    assert.equal((await create(request("POST", "customer", { ...payload, transactionId: "private-order" }))).status, 400);
    assert.equal((await create(request("POST", "customer", { ...payload, image: "YmFk" }))).status, 400);
    const png = await sharp({ create: { width: 10, height: 10, channels: 3, background: "#ffffff" } }).png().toBuffer();
    const initial = await create(request("POST", "customer", { ...payload, image: png.toString("base64") }));
    assert.equal(initial.status, 201);
    const ticket = await initial.json();
    assert.equal(ticket.status, "open");
    assert.equal((await (await create(request("POST", "customer", payload))).json()).id, ticket.id);
    assert.equal((await (await list(request("GET", "other"))).json()).tickets.length, 0);
    const context = { params: Promise.resolve({ ticketId: ticket.id as string }) };
    const first = await (await detail(request("GET", "customer"), context)).json();
    assert.equal(first.entries[0].attachment, true);
    const query = "?image=" + first.entries[0].id;
    assert.equal((await detail(request("GET", "other", undefined, query), context)).status, 404);
    assert.equal((await detail(request("GET", "customer", undefined, query), context)).headers.get("content-type"), "image/jpeg");
    assert.equal((await reply(request("POST", "other", { requestId: "request-456", text: "Not mine" }), context)).status, 404);
    await assert.rejects(updateSupportTicket(db, "restricted", ticket.id, { status: "closed" }), { code: "SUPPORT_FORBIDDEN" });

    await updateSupportTicket(db, "staff", ticket.id, {
      status: "waiting_for_customer", note: "Private note", reply: "Please share the payment reference.",
      assignToMe: true, escalate: true,
    });
    const thread = await (await detail(request("GET", "customer"), context)).json();
    assert.equal(thread.ticket.status, "waiting_for_customer");
    assert.equal(thread.ticket.unread, true);
    assert.equal(thread.entries.length, 2);
    assert.ok(!JSON.stringify(thread).includes("Private note"));
    assert.equal((await read(request("PATCH", "other", thread.readThrough), context)).status, 404);
    assert.equal((await read(request("PATCH", "customer", thread.readThrough), context)).status, 204);
    const response = await reply(request("POST", "customer", { requestId: "request-456", text: "I found the reference." }), context);
    assert.equal((await response.json()).ticket.status, "in_progress");
    await updateSupportTicket(db, "staff", ticket.id, { status: "resolved" });
    assert.equal((await reply(request("POST", "customer", { requestId: "request-789", text: "One more reply" }), context)).status, 409);
    assert.equal(await db.collection("audit_events").countDocuments({ targetId: ticket.id }), 2);
  } finally {
    try { await db.dropDatabase(); }
    finally { await Promise.all([client.close(), closeDatabase()]); }
  }
});
