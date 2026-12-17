import { createHash } from "node:crypto";
import { MongoServerError, type Db } from "mongodb";
import { z } from "zod";
import { recordAuditEvent } from "../../shared/audit";
import { HttpError } from "../../shared/http-error";

export const supportedLocales = ["en", "hi", "bn", "te"] as const;
export const localeInput = z.strictObject({ locale: z.enum(supportedLocales) });

type DeletionRequest = {
  id: string;
  userId: string;
  kind: "delete";
  status: "pending" | "processing" | "completed" | "rejected";
  createdAt: Date;
};

export async function accountPrivacy(db: Db, userId: string) {
  const [account, deletion] = await Promise.all([
    db.collection<{ locale?: string }>("users").findOne({ id: userId }, { projection: { _id: 0, locale: 1 } }),
    findDeletion(db, userId),
  ]);
  return {
    locale: localeInput.safeParse({ locale: account?.locale }).data?.locale ?? "en",
    deletion: deletion ? { status: deletion.status, requestedAt: deletion.createdAt } : null,
  };
}

function findDeletion(db: Db, userId: string) {
  return db.collection<DeletionRequest>("privacy_requests").findOne(
    { userId, kind: "delete" },
    { sort: { createdAt: -1, id: -1 } },
  );
}

export async function requestDeletion(db: Db, userId: string) {
  const latest = await findDeletion(db, userId);
  if (latest && latest.status !== "rejected") return;
  const previousId = latest?.id ?? "";
  const id = createHash("sha256").update(JSON.stringify(["account-deletion", userId, previousId])).digest("hex");
  const createdAt = new Date(Math.max(Date.now(), (latest?.createdAt.getTime() ?? 0) + 1));
  const requests = db.collection<DeletionRequest>("privacy_requests");
  try {
    await requests.updateOne({ id, userId, kind: "delete" }, {
      $setOnInsert: { status: "pending", createdAt },
    }, { upsert: true });
  } catch (error) {
    if (!(error instanceof MongoServerError) || error.code !== 11000 || !await requests.findOne({ id, userId, kind: "delete" })) throw error;
  }
}

const reviewInput = z.strictObject({
  id: z.string().min(1).max(128),
  status: z.enum(["processing", "rejected"]),
  reason: z.string().trim().min(5).max(500),
});

export async function reviewDeletion(db: Db, adminId: string, input: unknown) {
  const parsed = reviewInput.safeParse(input);
  if (!parsed.success) throw new HttpError(400, "INVALID_PRIVACY_REVIEW", "Enter a review reason");
  const { id, status, reason } = parsed.data;
  const from: DeletionRequest["status"][] = status === "processing" ? ["pending"] : ["pending", "processing"];
  await db.client.withSession((session) => session.withTransaction(async () => {
    const now = new Date();
    const result = await db.collection("privacy_requests").updateOne(
      { id, kind: "delete", status: { $in: from } },
      { $set: { status, updatedAt: now } },
      { session },
    );
    if (!result.modifiedCount) throw new HttpError(409, "PRIVACY_REQUEST_CHANGED", "This request was already updated");
    await recordAuditEvent(db, session, {
      actorId: adminId, action: `privacy_deletion_${status}`, targetType: "privacy_request", targetId: id,
      createdAt: now, metadata: { reason },
    });
  }));
}
