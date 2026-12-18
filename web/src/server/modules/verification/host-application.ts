import { randomUUID } from "node:crypto";
import type { Db } from "mongodb";
import { z } from "zod";
import { HttpError } from "../../shared/http-error";

const form = z.strictObject({
  name: z.string().trim().min(2).max(80),
  mobileNumber: z.string().trim().regex(/^\+[1-9]\d{7,14}$/),
  gender: z.enum(["woman", "man", "non_binary", "self_describe", "prefer_not_to_say"]),
  timeSlot: z.enum(["morning", "afternoon", "evening", "late_night"]),
  bio: z.string().trim().min(1).max(500),
  languageIds: z.array(z.string().min(1).max(128)).min(1).max(10)
    .refine((ids) => ids.length === new Set(ids).size),
});

type Application = { userId: string; kind: "host"; status: "pending" | "approved" | "rejected"; reason?: string };

export async function readHostApplication(db: Db, userId: string) {
  const review = await db.collection<Application>("verification_reviews")
    .findOne({ userId, kind: "host" }, { sort: { createdAt: -1 }, projection: { status: 1, reason: 1 } });
  return { status: review?.status ?? "not_applied", reason: review?.status === "rejected" ? review.reason ?? null : null };
}

export async function submitHostApplication(db: Db, userId: string, input: unknown) {
  const parsed = form.safeParse(input);
  if (!parsed.success) throw new HttpError(400, "INVALID_HOST_APPLICATION", "Enter your name, mobile number with country code, gender, preferred time slot, bio, and at least one language");
  const { bio, languageIds, ...applicationDetails } = parsed.data;
  return db.client.withSession((session) => session.withTransaction(async () => {
    const now = new Date();
    const year = now.getUTCFullYear() - 18;
    const month = now.getUTCMonth();
    const day = Math.min(now.getUTCDate(), new Date(Date.UTC(year, month + 1, 0)).getUTCDate());
    // Updating the account serializes submissions and conflicts with concurrent account changes.
    const user = await db.collection("users").findOneAndUpdate({
      id: userId, role: "customer", accountStatus: "active", isDummy: false,
      $or: [{ birthDate: { $lte: new Date(Date.UTC(year, month, day)) } },
        { birthDate: { $exists: false }, ageVerified: true }],
    }, { $set: { updatedAt: now } }, { session, projection: { _id: 1 } });
    if (!user) throw new HttpError(403, "HOST_APPLICATION_INELIGIBLE", "An active customer account with adult age eligibility is required");

    const reviews = db.collection("verification_reviews");
    if (await reviews.findOne({ userId, kind: "host" }, { session })) {
      throw new HttpError(409, "HOST_APPLICATION_EXISTS", "An application already exists for this account");
    }
    if (await db.collection("languages").countDocuments({ id: { $in: languageIds }, enabled: true }, { session }) !== languageIds.length) {
      throw new HttpError(400, "INVALID_LANGUAGES", "Select languages from the current language list");
    }
    const profiles = db.collection("host_profiles");
    if (await profiles.findOne({ userId }, { session })) {
      throw new HttpError(409, "HOST_APPLICATION_EXISTS", "A host profile already exists for this account");
    }
    await profiles.insertOne({
      id: randomUUID(), userId, bio, languageIds, categoryIds: [], approvalStatus: "pending",
      ratingCount: 0, ratingSum: 0, featured: false, createdAt: now,
    }, { session });
    await reviews.insertOne({
      id: randomUUID(), userId, kind: "host", status: "pending", evidenceMediaIds: [], applicationDetails, createdAt: now,
    }, { session });
    return { status: "pending", reason: null };
  }));
}
