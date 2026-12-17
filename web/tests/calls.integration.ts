import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import type { Account } from "../src/server/modules/auth/identity";
import { expireDueCalls, getActiveCall, getCall, getRtcRoomAccess, requestCall, updateCall } from "../src/server/modules/sessions/calls";
import { listAdminRates, updateApprovedRate } from "../src/server/modules/pricing/admin-rates";
import { getEnabledHostRates } from "../src/server/modules/pricing/rates";
import { schema } from "../src/server/shared/schema";
import { getCallHistory, historyQuery } from "../src/server/modules/sessions/history";

test("call requests, ownership, expiry, and reservation races", async () => {
  const client = new MongoClient(process.env.CALLS_TEST_MONGODB_URI ?? "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", {
    serverSelectionTimeoutMS: 3_000,
  });
  const db = client.db(`ct_calls_${randomUUID().replaceAll("-", "").slice(0, 24)}`);
  const brandId = "brand";
  const hostId = "host";
  const actor = (id: string, role: Account["role"]): Account =>
    ({ id, role, accountStatus: "active", ageVerified: true, brandIds: [brandId] });
  const customer = actor("customer", "customer");
  const other = actor("other", "customer");
  const host = actor(hostId, "host");
  const request = { hostId, brandId, service: "video" as const, rateVersion: 1 };
  const now = new Date();
  try {
    for (const name of [
      "users", "host_profiles", "brands", "blocks", "host_availability", "service_rates",
      "rate_rules", "revenue_share_rules", "interaction_sessions", "host_reservations", "session_events", "audit_events",
    ] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    await db.collection("brands").insertOne({ id: brandId, name: "Demo", slug: "demo", enabled: true, theme: {}, createdAt: now });
    await db.collection("users").insertOne({ ...host, displayName: "Host", isDummy: false, createdAt: now });
    await db.collection("host_profiles").insertOne({
      id: "host-profile", userId: hostId, bio: "Test host", languageIds: [], categoryIds: [],
      approvalStatus: "approved", ratingCount: 0, ratingSum: 0, featured: false, createdAt: now,
    });
    await db.collection("host_availability").insertOne({
      id: "availability", hostId, online: true, chatEnabled: false, audioEnabled: false,
      videoEnabled: true, lastSeenAt: now, createdAt: now,
    });
    await db.collection("service_rates").insertOne({
      ...request, amountPaise: 700, currency: "INR", unit: "minute", enabled: true, updatedAt: now,
    });
    await db.collection("rate_rules").insertOne({
      id: "rate-rule", brandId, service: "video", minPaise: 100, maxPaise: 1500,
      hostEditable: true, unit: "minute", billingIncrementSeconds: 60, createdAt: now,
    });
    await db.collection("revenue_share_rules").insertOne({
      id: "share-rule", brandId, service: "video", hostShareBps: 5000, effectiveAt: now, createdAt: now,
    });

    await assert.rejects(requestCall(db, host, request, "host-request"), { code: "CALL_FORBIDDEN" });
    const attempts = await Promise.allSettled([
      requestCall(db, customer, request, "first"),
      requestCall(db, other, request, "second"),
    ]);
    const winnerIndex = attempts.findIndex((attempt) => attempt.status === "fulfilled");
    assert.equal(attempts.filter((attempt) => attempt.status === "fulfilled").length, 1);
    assert.equal(attempts.filter((attempt) => attempt.status === "rejected" &&
      attempt.reason.code === "CALL_BUSY").length, 1);
    const winner = winnerIndex === 0 ? customer : other;
    const loser = winnerIndex === 0 ? other : customer;
    const key = winnerIndex === 0 ? "first" : "second";

    const { call, created } = await requestCall(db, winner, request, key);
    assert.equal(created, false);
    assert.equal(call.status, "ringing");
    assert.equal((await getActiveCall(db, host))?.id, call.id);
    assert.equal(await getActiveCall(db, loser), null);
    assert.equal(call.priceSnapshot.amountPaise, 700);
    await assert.rejects(requestCall(db, winner, { ...request, rateVersion: 2 }, key), { code: "IDEMPOTENCY_CONFLICT" });
    await assert.rejects(getCall(db, loser, call.id), { code: "CALL_NOT_FOUND" });
    await assert.rejects(getRtcRoomAccess(db, winner, call.id), { code: "INVALID_CALL_STATE" });
    await assert.rejects(updateCall(db, winner, call.id, "accept"), { code: "CALL_FORBIDDEN" });
    assert.equal((await updateCall(db, host, call.id, "accept")).status, "accepted");
    assert.equal((await updateCall(db, host, call.id, "accept")).status, "accepted");
    const customerAccess = await getRtcRoomAccess(db, winner, call.id);
    const hostAccess = await getRtcRoomAccess(db, host, call.id);
    assert.equal(customerAccess.channel, hostAccess.channel);
    assert.notEqual(customerAccess.uid, hostAccess.uid);
    assert.ok(customerAccess.deadline.getTime() > Date.now());
    await assert.rejects(getRtcRoomAccess(db, loser, call.id), { code: "CALL_NOT_FOUND" });
    assert.equal((await updateCall(db, winner, call.id, "end")).status, "cancelled");
    await assert.rejects(getRtcRoomAccess(db, winner, call.id), { code: "INVALID_CALL_STATE" });
    assert.equal(await db.collection("host_reservations").countDocuments(), 0);
    assert.equal(await getActiveCall(db, host), null);

    const otherBrand = "other-brand";
    await db.collection("brands").insertOne({ id: otherBrand, name: "Other", slug: "other", enabled: true, theme: {}, createdAt: now });
    await db.collection("users").updateOne({ id: hostId }, { $addToSet: { brandIds: otherBrand } });
    await db.collection("rate_rules").insertOne({
      id: "other-video", brandId: otherBrand, service: "video", minPaise: 100, maxPaise: 1500,
      hostEditable: true, unit: "minute", billingIncrementSeconds: 60, createdAt: now,
    });
    const audioRequest = { hostId, brandId: otherBrand, service: "audio" as const, rateVersion: 1 };
    await db.collection("service_rates").insertOne({
      hostId, service: "audio", rateVersion: 1, amountPaise: 500, currency: "INR", unit: "minute", enabled: true, updatedAt: now,
    });
    await db.collection("rate_rules").insertOne({
      id: "other-audio", brandId: otherBrand, service: "audio", minPaise: 100, maxPaise: 1500,
      hostEditable: true, unit: "minute", billingIncrementSeconds: 60, createdAt: now,
    });
    await db.collection("revenue_share_rules").insertOne({
      id: "other-audio", brandId: otherBrand, service: "audio", hostShareBps: 5000, effectiveAt: now, createdAt: now,
    });
    await db.collection("host_availability").updateOne({ hostId }, { $set: { audioEnabled: true, lastSeenAt: new Date() } });
    const caller = { ...winner, brandIds: [otherBrand] };
    const sharedHost = { ...host, brandIds: [brandId, otherBrand] };
    const audio = await requestCall(db, caller, audioRequest, "cross-brand-audio");
    assert.equal(audio.call.priceSnapshot.amountPaise, 500);
    assert.equal((await getActiveCall(db, sharedHost))?.id, audio.call.id);
    await assert.rejects(getCall(db, { ...sharedHost, id: "other-host" }, audio.call.id), { code: "CALL_NOT_FOUND" });
    assert.equal((await updateCall(db, sharedHost, audio.call.id, "accept")).status, "accepted");
    const [crossCustomerRoom, crossHostRoom] = await Promise.all([
      getRtcRoomAccess(db, caller, audio.call.id), getRtcRoomAccess(db, sharedHost, audio.call.id),
    ]);
    assert.equal(crossCustomerRoom.channel, crossHostRoom.channel);
    await updateCall(db, caller, audio.call.id, "end");
    const declined = await requestCall(db, loser, request, "declined");
    assert.equal((await updateCall(db, host, declined.call.id, "decline")).status, "rejected");

    const timedOut = await requestCall(db, winner, request, "timed-out");
    await db.collection("host_reservations").updateOne(
      { sessionId: timedOut.call.id }, { $set: { expiresAt: new Date(Date.now() - 1000) } },
    );
    const next = await requestCall(db, loser, request, "after-timeout");
    assert.equal(next.call.status, "ringing");
    assert.equal((await getCall(db, winner, timedOut.call.id)).status, "missed");
    assert.equal((await updateCall(db, loser, next.call.id, "end")).status, "cancelled");
    const missed = await requestCall(db, winner, request, "worker-missed");
    const afterDeadline = new Date(missed.call.ringingExpiresAt.getTime() + 1);
    const sweep = await Promise.all([expireDueCalls(db, afterDeadline), expireDueCalls(db, afterDeadline)]);
    assert.equal(sweep[0] + sweep[1], 1);
    assert.equal(await db.collection("session_events").countDocuments({ sessionId: missed.call.id, operationId: "expire" }), 1);
    assert.equal((await getCall(db, winner, missed.call.id)).status, "missed");

    const accepted = await requestCall(db, loser, request, "worker-accepted");
    await updateCall(db, host, accepted.call.id, "accept");
    assert.equal(await expireDueCalls(db, new Date(accepted.call.ringingExpiresAt.getTime() + 1)), 0);
    assert.equal(await expireDueCalls(db, new Date(Date.now() + 125_000)), 1);
    assert.equal((await getCall(db, loser, accepted.call.id)).status, "failed");
    assert.equal(await db.collection("host_reservations").countDocuments(), 0);
    assert.equal(await db.collection("interaction_sessions").countDocuments({ chargedPaise: { $ne: 0 } }), 0);

    // A fresh page boundary must work even when calls have the same timestamp.
    await db.collection("interaction_sessions").updateMany({}, { $set: { createdAt: now } });
    const hostHistory = await getCallHistory(db, host, {});
    assert.ok(hostHistory.calls.some((row) => row.status === "missed"));
    assert.ok(hostHistory.calls.every((row) => row.hostId === host.id));
    assert.equal(await getCallHistory(db, { ...host, brandIds: [] }, {}).then((page) => page.calls.length), 0);
    const first = await getCallHistory(db, loser, { limit: 1 });
    assert.ok(first.nextCursor);
    const second = await getCallHistory(db, loser, historyQuery.parse({ cursor: first.nextCursor }));
    assert.ok(second.calls.length > 0);
    assert.ok(second.calls.every((row) => row.customerId === loser.id && row.id !== first.calls[0].id));
    assert.ok(!historyQuery.safeParse({ cursor: "broken", limit: "51" }).success);
    await db.collection("users").insertOne({ ...actor("admin", "admin"), displayName: "Admin", isDummy: false, createdAt: now });
    const revision = { hostId, service: "video", amountPaise: 850, rateVersion: 1 };
    await assert.rejects(updateApprovedRate(db, winner.id, revision), { code: "ADMIN_REQUIRED" });
    await assert.rejects(updateApprovedRate(db, "admin", { ...revision, amountPaise: 1501 }), { code: "RATE_OUT_OF_RANGE" });
    assert.equal((await listAdminRates(db, 1)).find(rate => rate.service === "video")?.amountPaise, 700);
    const updates = await Promise.allSettled([
      updateApprovedRate(db, "admin", revision), updateApprovedRate(db, "admin", revision),
    ]);
    assert.equal(updates.filter(result => result.status === "fulfilled").length, 1);
    assert.ok(updates.some(result => result.status === "rejected" && result.reason.code === "RATE_CHANGED"));
    assert.equal((await listAdminRates(db, 1)).find(rate => rate.service === "video")?.amountPaise, 850);
    assert.equal((await getEnabledHostRates(hostId, db)).find(rate => rate.service === "video")?.amountPaise, 850);
    assert.equal((await getCall(db, winner, call.id)).priceSnapshot.amountPaise, 700);
    await assert.rejects(requestCall(db, winner, request, "stale-rate"), { code: "RATE_CHANGED" });
    const priced = await requestCall(db, winner, { ...request, rateVersion: 2 }, "new-rate");
    assert.equal(priced.call.priceSnapshot.amountPaise, 850);
    assert.equal(priced.call.priceSnapshot.rateVersion, 2);
    assert.equal(await db.collection("audit_events").countDocuments({ action: "service_rate_updated", actorId: "admin" }), 1);
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
