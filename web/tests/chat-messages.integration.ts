import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import sharp from "sharp";
import type { Account } from "../src/server/modules/auth/identity";
import { endConversation, listConversations, openConversation } from "../src/server/modules/chat/conversations";
import { readMessageImage, readMessages, sendMessage } from "../src/server/modules/chat/messages";
import { schema } from "../src/server/shared/schema";

test("chat messages and images are private, idempotent, and read-only after ending", async () => {
  const client = new MongoClient(process.env.CHAT_TEST_MONGODB_URI ??
    "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 5_000 });
  const name = `ct_chat_${randomUUID().replaceAll("-", "").slice(0, 28)}`;
  const db = client.db(name);
  const now = new Date();
  const actor = (id: string, role: Account["role"]): Account =>
    ({ id, role, accountStatus: "active", ageVerified: true, brandIds: ["brand"] });
  const customer = actor("customer", "customer");
  const host = actor("host", "host");
  const outsider = actor("outsider", "customer");
  try {
    for (const name of ["users", "brands", "host_profiles", "blocks", "conversations", "messages"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    await db.collection("brands").insertOne({ id: "brand", name: "Demo", slug: "demo", enabled: true, theme: {}, createdAt: now });
    await db.collection("users").insertMany([customer, host, outsider].map((user) =>
      ({ ...user, displayName: user.id, isDummy: false, createdAt: now })));
    await db.collection("host_profiles").insertOne({
      id: "profile", userId: host.id, bio: "Test host", languageIds: [], categoryIds: [],
      approvalStatus: "approved", ratingCount: 0, ratingSum: 0, featured: false, createdAt: now,
    });
    const { conversation } = await openConversation(db, customer, { brandId: "brand", hostId: host.id });
    const id = conversation.id;
    await db.collection("brands").insertOne({ id: "other-brand", name: "Other", slug: "other", enabled: true, theme: {}, createdAt: now });
    customer.brandIds.push("other-brand");
    host.brandIds.push("other-brand");
    await db.collection("users").updateMany({ id: { $in: [customer.id, host.id] } }, { $addToSet: { brandIds: "other-brand" } });
    assert.equal((await openConversation(db, customer, { brandId: "other-brand", hostId: host.id })).conversation.id, id);
    assert.equal((await listConversations(db, host))[0]?.id, id);
    const draft = { type: "text", clientMessageId: randomUUID(), text: "Hello" };
    const recipients: string[] = [];
    const onCreated = (recipient: string) => { recipients.push(recipient); };
    const [first, retry] = await Promise.all([
      sendMessage(db, customer, id, draft, onCreated),
      sendMessage(db, customer, id, draft, onCreated),
    ]);
    assert.deepEqual(recipients, [host.id]);
    assert.equal(retry.id, first.id);
    assert.equal((await readMessages(db, customer, id)).messages[0].clientMessageId, draft.clientMessageId);
    assert.equal((await readMessages(db, host, id)).messages[0].clientMessageId, undefined);
    await assert.rejects(sendMessage(db, customer, id, { ...draft, text: "Different text" }), { code: "MESSAGE_ID_CONFLICT" });
    await assert.rejects(readMessages(db, outsider, id), { code: "CONVERSATION_NOT_FOUND" });

    const image = await sharp({ create: { width: 2, height: 2, channels: 3, background: "#e08545" } }).png().toBuffer();
    await assert.rejects(sendMessage(db, host, id, { type: "image", clientMessageId: randomUUID(), image: "AAAA" }), { code: "INVALID_CHAT_IMAGE" });
    const sent = await sendMessage(db, host, id, { type: "image", clientMessageId: randomUUID(), image: image.toString("base64") });
    assert.equal((await sharp(await readMessageImage(db, customer, id, sent.id)).metadata()).format, "jpeg");
    await assert.rejects(readMessageImage(db, outsider, id, sent.id), { code: "CONVERSATION_NOT_FOUND" });
    assert.equal((await readMessages(db, host, id)).messages.length, 2);

    await endConversation(db, host, id);
    await assert.rejects(sendMessage(db, customer, id, { ...draft, clientMessageId: randomUUID() }), { code: "CONVERSATION_ENDED" });
    assert.ok((await readMessages(db, customer, id)).endedAt);
    assert.equal((await readMessageImage(db, customer, id, sent.id)).length > 0, true);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
