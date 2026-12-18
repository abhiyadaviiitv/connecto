import { randomUUID } from "node:crypto";
import type { Db } from "mongodb";
import { z } from "zod";
import { HttpError } from "../../shared/http-error";
import { deliverNotification } from "../notifications/delivery";

export const reviewStatuses = ["pending", "approved", "rejected"] as const;
export const hostReviewStatus = z.enum(reviewStatuses);
export const hostReviewId = z.string().min(1).max(128);
export const hostReviewDecision = z.strictObject({
  decision: z.enum(["approved", "rejected"]),
  reason: z.string().trim().max(500).optional(),
}).refine(({ decision, reason }) => decision !== "rejected" || !!reason);

type Review = {
  id: string; userId: string; status: z.infer<typeof hostReviewStatus>; createdAt: Date;
  reviewedAt?: Date; reviewerId?: string; reason?: string;
};
type ReviewRow = Review & {
  displayName: string; accountStatus: string; ageVerified: boolean;
  applicationDetails?: { name: string; mobileNumber: string; gender: string; timeSlot: string };
  profile?: { bio: string; languageIds: string[]; location?: { state: string; district: string }; approvalStatus: string };
};

export async function listHostReviews(db: Db, status: Review["status"], page: number) {
  const pageSize = 25;
  const rows = await db.collection("verification_reviews").aggregate<ReviewRow>([
    { $match: { kind: "host", status } },
    { $sort: { createdAt: -1, id: 1 } },
    { $lookup: {
      from: "users", localField: "userId", foreignField: "id", as: "user",
      pipeline: [{ $match: { isDummy: false, $or: [
          { role: "host", ...(status === "pending" ? { accountStatus: "pending" } : {}) },
          { role: "customer", accountStatus: "active" },
        ] } },
        { $project: { _id: 0, displayName: 1, accountStatus: 1, ageVerified: 1 } }],
    } },
    { $unwind: "$user" },
    { $skip: (page - 1) * pageSize },
    { $limit: pageSize + 1 },
    { $lookup: {
      from: "host_profiles", localField: "userId", foreignField: "userId", as: "profiles",
      pipeline: [{ $project: { _id: 0, bio: 1, languageIds: 1, location: 1, approvalStatus: 1 } }],
    } },
    { $project: {
      _id: 0, id: 1, userId: 1, status: 1, createdAt: 1, reviewedAt: 1, reviewerId: 1, reason: 1, applicationDetails: 1,
      displayName: "$user.displayName", accountStatus: "$user.accountStatus", ageVerified: "$user.ageVerified",
      profile: { $first: "$profiles" },
    } },
  ]).toArray();
  return { reviews: rows.slice(0, pageSize), hasNextPage: rows.length > pageSize };
}

export async function decideHostReview(db: Db, adminId: string, reviewId: string, input: unknown) {
  const result = hostReviewDecision.safeParse(input);
  if (!result.success) throw new HttpError(400, "INVALID_HOST_REVIEW", "Choose a decision and provide a reason when rejecting");
  const { decision, reason } = result.data;
  const now = new Date();
  const review = await db.client.withSession((session) => session.withTransaction(async () => {
    if (!await db.collection("users").findOne({ id: adminId, role: "admin", accountStatus: "active", isDummy: false }, { session })) {
      throw new HttpError(403, "ADMIN_REQUIRED", "An active staff account is required");
    }
    const reviews = db.collection<Review>("verification_reviews");
    const review = await reviews.findOne({ id: reviewId, kind: "host" }, { session });
    if (!review) throw new HttpError(404, "HOST_REVIEW_NOT_FOUND", "Host review not found");
    const conflict = () => new HttpError(409, "HOST_REVIEW_CONFLICT", "This application is no longer pending review");
    if (review.status !== "pending") throw conflict();

    const profiles = db.collection("host_profiles");
    const profile = await profiles.findOne({ userId: review.userId }, { session });
    if (profile && profile.approvalStatus !== "pending") throw conflict();
    if (decision === "approved" && !profile) {
      throw new HttpError(409, "HOST_PROFILE_REQUIRED", "The applicant must complete their host profile before approval");
    }
    const updated = await db.collection("users").updateOne({
      id: review.userId, isDummy: false,
      $or: [{ role: "host", accountStatus: "pending" }, { role: "customer", accountStatus: "active" }],
    }, { $set: { updatedAt: now, ...(decision === "approved" ? { role: "host", accountStatus: "active" } : {}) } }, { session });
    if (!updated.matchedCount) throw conflict();
    if (profile) {
      const changed = await profiles.updateOne({ _id: profile._id, approvalStatus: "pending" }, {
        $set: { approvalStatus: decision, updatedAt: now },
      }, { session });
      if (!changed.matchedCount) throw conflict();
    }
    const changes = { status: decision, reviewerId: adminId, reviewedAt: now, updatedAt: now, ...(reason ? { reason } : {}) };
    const decided = await reviews.updateOne({ id: reviewId, status: "pending" }, { $set: changes }, { session });
    if (!decided.matchedCount) throw conflict();
    await db.collection("audit_events").insertOne({
      id: randomUUID(), actorId: adminId, action: `host_review_${decision}`, targetType: "verification_review",
      targetId: reviewId, createdAt: now, metadata: { userId: review.userId, ...(reason ? { reason } : {}) },
    }, { session });
    return { id: reviewId, userId: review.userId, ...changes };
  }));
  try {
    const host = await db.collection<{ brandIds: string[] }>("users").findOne(
      { id: review.userId },
      { projection: { brandIds: 1 } },
    );
    if (host) await deliverNotification(db, review.userId, host.brandIds, "host_review");
  } catch {
    console.warn("Host review notification delivery failed");
  }
  return review;
}
