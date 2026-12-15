import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import test from "node:test";
import { MongoClient } from "mongodb";
import { decideHostReview, listHostReviews } from "../src/server/modules/verification/host-review";
import { schema } from "../src/server/shared/schema";

test("staff host decisions update the profile, account, review, and audit atomically", async () => {
  const client = new MongoClient("mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true", { serverSelectionTimeoutMS: 8_000 });
  const db = client.db(`connecto_test_${randomUUID().replaceAll("-", "")}`);
  const createdAt = new Date();
  try {
    for (const name of ["users", "host_profiles", "verification_reviews", "audit_events"] as const) {
      const { validator, indexes } = schema[name];
      await db.createCollection(name, { validator });
      await db.collection(name).createIndexes(indexes);
    }
    await db.collection("users").insertMany([
      { id: "staff", role: "admin", accountStatus: "active" },
      { id: "host", role: "host", accountStatus: "pending" },
      { id: "incomplete", role: "host", accountStatus: "pending" },
      { id: "rollback", role: "host", accountStatus: "pending" },
    ].map((user) => ({ ...user, displayName: user.id, createdAt, ageVerified: false, isDummy: false, brandIds: [] })));
    await db.collection("verification_reviews").insertMany(["host", "incomplete", "rollback"].map((userId) => ({
      id: `review-${userId}`, userId, kind: "host", status: "pending", createdAt, evidenceMediaIds: ["private-document"],
    })));
    await db.collection("host_profiles").insertMany(["host", "rollback"].map((userId) => ({
      id: `profile-${userId}`, userId, createdAt, bio: "Host bio", languageIds: [], categoryIds: [],
      approvalStatus: "pending", ratingCount: 0, ratingSum: 0, featured: false,
    })));

    const pending = await listHostReviews(db, "pending", 1);
    assert.equal(pending.reviews.length, 3);
    assert.equal(pending.reviews.find(({ userId }) => userId === "host")?.profile?.bio, "Host bio");
    assert.ok(pending.reviews.every((row) => !("evidenceMediaIds" in row)));
    await assert.rejects(decideHostReview(db, "host", "review-host", { decision: "approved" }), { code: "ADMIN_REQUIRED" });
    await assert.rejects(decideHostReview(db, "staff", "review-incomplete", { decision: "approved" }), { code: "HOST_PROFILE_REQUIRED" });
    await assert.rejects(decideHostReview(db, "staff", "review-incomplete", { decision: "rejected", reason: " " }), { code: "INVALID_HOST_REVIEW" });

    const attempts = await Promise.allSettled([
      decideHostReview(db, "staff", "review-host", { decision: "approved" }),
      decideHostReview(db, "staff", "review-host", { decision: "approved" }),
    ]);
    assert.equal(attempts.filter((attempt) => attempt.status === "fulfilled").length, 1);
    for (const attempt of attempts) if (attempt.status === "rejected") assert.equal(attempt.reason.code, "HOST_REVIEW_CONFLICT");
    const account = await db.collection("users").findOne({ id: "host" });
    assert.equal(account?.accountStatus, "active");
    assert.equal(account?.ageVerified, false);
    assert.equal((await db.collection("host_profiles").findOne({ userId: "host" }))?.approvalStatus, "approved");
    const approved = (await listHostReviews(db, "approved", 1)).reviews[0];
    assert.equal(approved.reviewerId, "staff");
    assert.ok(approved.reviewedAt instanceof Date);
    assert.equal(await db.collection("audit_events").countDocuments({ targetId: "review-host", actorId: "staff", action: "host_review_approved" }), 1);

    await decideHostReview(db, "staff", "review-incomplete", { decision: "rejected", reason: "Application incomplete" });
    assert.equal((await db.collection("users").findOne({ id: "incomplete" }))?.accountStatus, "pending");
    assert.equal((await listHostReviews(db, "rejected", 1)).reviews[0].reason, "Application incomplete");

    await db.command({ collMod: "audit_events", validator: { action: "unreachable" } });
    await assert.rejects(decideHostReview(db, "staff", "review-rollback", { decision: "approved" }), { code: 121 });
    assert.equal((await db.collection("users").findOne({ id: "rollback" }))?.accountStatus, "pending");
    assert.equal((await db.collection("host_profiles").findOne({ userId: "rollback" }))?.approvalStatus, "pending");
    assert.equal((await listHostReviews(db, "pending", 1)).reviews[0].id, "review-rollback");
  } finally {
    try { await db.dropDatabase(); } finally { await client.close(); }
  }
});
