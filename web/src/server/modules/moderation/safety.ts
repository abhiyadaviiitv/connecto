import { randomUUID } from "node:crypto";
import { MongoServerError, type ClientSession, type Db } from "mongodb";
import { z } from "zod";
import type { Account } from "../auth/identity";
import { developmentDiscoveryFixturesEnabled, discoveryFixtureHostId } from "../discovery/hosts";
import { HttpError } from "../../shared/http-error";

export const reportStatuses = ["open", "reviewing", "resolved", "dismissed"] as const;
export const reportStatus = z.enum(reportStatuses);
const targetId = z.string().trim().min(1).max(128);
export const safetyAction = z.discriminatedUnion("action", [
  z.strictObject({ action: z.literal("block"), targetId }),
  z.strictObject({ action: z.literal("report"), targetId, reason: z.string().trim().min(5).max(500) }),
]);
const decisionInput = z.strictObject({
  id: targetId,
  status: z.enum(["reviewing", "resolved", "dismissed"]),
  reason: z.string().trim().min(5).max(500),
});
type Report = {
  id: string; reporterId: string; reportedId: string; reason: string;
  status: z.infer<typeof reportStatus>; createdAt: Date; resolution?: string;
};

function audit(db: Db, session: ClientSession, actorId: string, targetId: string, action: string, reason?: string) {
  return db.collection("audit_events").insertOne({
    id: randomUUID(), actorId, targetId, targetType: "report", action, createdAt: new Date(),
    ...(reason ? { metadata: { reason } } : {}),
  }, { session });
}

export async function applySafetyAction(db: Db, actor: Account, input: z.infer<typeof safetyAction>) {
  if (actor.role === "admin" || actor.accountStatus !== "active") {
    throw new HttpError(403, "SAFETY_FORBIDDEN", "An active mobile account is required");
  }
  const discoveryFixture = actor.role === "customer" &&
    developmentDiscoveryFixturesEnabled(db) && discoveryFixtureHostId.test(input.targetId);
  const target = await db.collection<Account>("users").findOne({
    id: input.targetId,
    ...(discoveryFixture ? { isDummy: { $in: [false, true] } } : { isDummy: false }),
    role: actor.role === "host" ? "customer" : "host",
    accountStatus: { $in: ["active", "suspended"] },
    brandIds: { $in: actor.brandIds },
  }, { projection: { brandIds: 1 } });
  if (!target || !await db.collection("brands").findOne({
    id: { $in: target.brandIds.filter((id) => actor.brandIds.includes(id)) }, enabled: true,
  }, { projection: { _id: 1 } })) {
    throw new HttpError(404, "SAFETY_TARGET_NOT_FOUND", "Account unavailable");
  }
  if (input.action === "block") {
    const blocks = db.collection("blocks");
    const pair = { blockerId: actor.id, blockedId: input.targetId };
    try {
      await blocks.updateOne(pair, { $setOnInsert: { id: randomUUID(), createdAt: new Date(), ...pair } }, { upsert: true });
    } catch (error) {
      if (!(error instanceof MongoServerError) || error.code !== 11000 || !await blocks.findOne(pair)) throw error;
    }
    return;
  }
  await db.client.withSession((session) => session.withTransaction(async () => {
    const id = randomUUID();
    await db.collection<Report>("reports").insertOne({
      id, reporterId: actor.id, reportedId: input.targetId, reason: input.reason, status: "open", createdAt: new Date(),
    }, { session });
    await audit(db, session, actor.id, id, "report_submitted");
  }));
}

export async function listReports(db: Db, status: Report["status"], page: number) {
  const pageSize = 25;
  const rows = await db.collection<Report>("reports").find({ status }, {
    projection: { _id: 0, id: 1, reporterId: 1, reportedId: 1, reason: 1, status: 1, createdAt: 1, resolution: 1 },
  }).sort({ createdAt: -1, id: 1 }).skip((page - 1) * pageSize).limit(pageSize + 1).toArray();
  return { reports: rows.slice(0, pageSize), hasNext: page < 1000 && rows.length > pageSize };
}

export async function decideReport(db: Db, adminId: string, input: unknown) {
  const parsed = decisionInput.safeParse(input);
  if (!parsed.success) throw new HttpError(400, "INVALID_REPORT_DECISION", "Choose a status and provide a review note");
  const { id, status, reason } = parsed.data;
  await db.client.withSession((session) => session.withTransaction(async () => {
    if (!await db.collection("users").findOne({ id: adminId, role: "admin", accountStatus: "active", isDummy: false }, { session })) {
      throw new HttpError(403, "ADMIN_REQUIRED", "An active staff account is required");
    }
    const expected: Report["status"][] = status === "reviewing" ? ["open"] : ["open", "reviewing"];
    const result = await db.collection<Report>("reports").updateOne({ id, status: { $in: expected } }, {
      $set: { status, reviewerId: adminId, resolution: reason, updatedAt: new Date() },
    }, { session });
    if (!result.modifiedCount) throw new HttpError(409, "REPORT_CHANGED", "This report has already been updated");
    await audit(db, session, adminId, id, `report_${status}`, reason);
  }));
}
