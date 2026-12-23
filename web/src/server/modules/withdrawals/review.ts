import { recordAuditEvent } from "../../shared/audit";
import { randomUUID } from "node:crypto";
import type { ClientSession, Db } from "mongodb";
import { z } from "zod";
import { releaseHold, settleHold } from "../billing/earnings";
import { HttpError } from "../../shared/http-error";
import { manualPayoutProvider } from "./payout-methods";

export const withdrawalStatuses = ["pending", "approved", "rejected", "processing", "paid", "failed"] as const;
export const withdrawalStatus = z.enum(withdrawalStatuses);
type Status = z.infer<typeof withdrawalStatus>;

const demoOperation = /^demo-withdrawal:/;
const demoHostId = "demo-withdrawal-host";
const decisionInput = z.strictObject({
  id: z.string().min(1).max(128),
  status: z.enum(["approved", "rejected", "processing"]),
  reason: z.string().trim().max(500).optional(),
}).refine(({ status, reason }) => status !== "rejected" || !!reason);

type Withdrawal = {
  id: string;
  hostId: string;
  payoutAccountId: string;
  amountPaise: number;
  currency: "INR";
  status: Status;
  operationId: string;
  createdAt: Date;
  reviewedAt?: Date;
  reason?: string;
};

export function withdrawalDemoEnabled(db: Db) {
  return process.env.NODE_ENV !== "production" && db.databaseName === "connecto_dev";
}

export async function listWithdrawals(db: Db, status: Status, page: number, pageSize = 25) {
  const rows = await db.collection<Withdrawal>("withdrawal_requests").find(
    { status },
    { projection: { _id: 0, id: 1, hostId: 1, payoutAccountId: 1, amountPaise: 1, currency: 1, status: 1, operationId: 1, createdAt: 1, reviewedAt: 1, reason: 1 } },
  ).sort({ createdAt: -1, id: 1 }).skip((page - 1) * pageSize).limit(pageSize + 1).toArray();
  const withdrawals = rows.slice(0, pageSize);
  const real = withdrawals.filter(({ operationId }) => !demoOperation.test(operationId));
  const [hosts, payouts] = await Promise.all([
    db.collection("users").find(
      { id: { $in: real.map(({ hostId }) => hostId) }, role: "host" },
      { projection: { _id: 0, id: 1, displayName: 1 } },
    ).toArray(),
    db.collection("payout_accounts").find(
      { id: { $in: real.map(({ payoutAccountId }) => payoutAccountId) } },
      { projection: { _id: 0, id: 1, hostId: 1, maskedLabel: 1, provider: 1 } },
    ).toArray(),
  ]);
  const hostById = new Map(hosts.map(({ id, displayName }) => [id, displayName as string]));
  const payoutById = new Map(payouts.map((payout) => [payout.id, payout]));
  return {
    hasNextPage: rows.length > pageSize,
    withdrawals: withdrawals.map(({ operationId, hostId, payoutAccountId, ...row }) => {
      const demo = demoOperation.test(operationId) && hostId === demoHostId;
      const payout = payoutById.get(payoutAccountId);
      return {
        ...row,
        demo,
        manualPayout: payout?.hostId === hostId && payout.provider === manualPayoutProvider,
        hostName: demo ? "Demo host" : hostById.get(hostId) ?? "Host unavailable",
        payoutLabel: demo ? "Demo bank account" : payout?.hostId === hostId ? String(payout.maskedLabel) : "Payout method unavailable",
      };
    }),
  };
}

async function requireWithdrawalAdmin(db: Db, adminId: string, session: ClientSession, demo = true) {
  if (demo && !withdrawalDemoEnabled(db)) {
    throw new HttpError(403, "WITHDRAWAL_DEMO_DISABLED", "Demo actions are only available in development");
  }
  const staff = await db.collection("users").findOne(
    { id: adminId, role: "admin", accountStatus: "active", isDummy: false },
    { projection: { _id: 1 }, session },
  );
  if (!staff) throw new HttpError(403, "ADMIN_REQUIRED", "An active staff account is required");
}

async function audit(db: Db, session: ClientSession, adminId: string, id: string, action: string, createdAt: Date, reason?: string) {
  await recordAuditEvent(db, session, { actorId: adminId,
    action,
    targetType: "withdrawal_request",
    targetId: id,
    createdAt,
    metadata: { demo: true, ...(reason ? { reason } : {}) },
  });
}

export async function addDemoWithdrawal(db: Db, adminId: string) {
  return db.client.withSession((session) => session.withTransaction(async () => {
    await requireWithdrawalAdmin(db, adminId, session);
    const id = randomUUID();
    const createdAt = new Date();
    await db.collection<Withdrawal>("withdrawal_requests").insertOne({
      id,
      hostId: demoHostId,
      payoutAccountId: "demo-bank",
      amountPaise: 50025,
      currency: "INR",
      status: "pending",
      operationId: `demo-withdrawal:${id}`,
      createdAt,
    }, { session });
    await audit(db, session, adminId, id, "withdrawal_demo_created", createdAt);
    return id;
  }));
}

export async function decideDemoWithdrawal(db: Db, adminId: string, input: unknown) {
  const parsed = decisionInput.safeParse(input);
  if (!parsed.success) throw new HttpError(400, "INVALID_WITHDRAWAL_DECISION", "Choose a decision and provide a reason when rejecting");
  const { id, status, reason } = parsed.data;
  return db.client.withSession((session) => session.withTransaction(async () => {
    await requireWithdrawalAdmin(db, adminId, session);
    const now = new Date();
    const result = await db.collection<Withdrawal>("withdrawal_requests").updateOne(
      { id, hostId: demoHostId, operationId: demoOperation, status: status === "processing" ? "approved" : "pending" },
      { $set: { status, updatedAt: now, ...(status !== "processing" ? { reviewerId: adminId, reviewedAt: now, ...(reason ? { reason } : {}) } : {}) } },
      { session },
    );
    if (!result.modifiedCount) {
      throw new HttpError(409, "WITHDRAWAL_CONFLICT", "This demo request is unavailable for that action");
    }
    await audit(db, session, adminId, id, `withdrawal_demo_${status}`, now, reason);
  }));
}

const realDecision = z.strictObject({
  id: z.string().min(1).max(128),
  status: z.enum(["approved", "rejected", "processing", "paid"]),
  reason: z.string().trim().max(500).optional(),
  payoutReference: z.string().trim().max(128).optional(),
  payoutVerified: z.boolean().optional(),
}).refine(({ status, reason, payoutReference }) =>
  (status !== "rejected" || !!reason) && (status !== "paid" || !!payoutReference));

export async function decideWithdrawal(db: Db, adminId: string, input: unknown) {
  const parsed = realDecision.safeParse(input);
  if (!parsed.success) throw new HttpError(400, "INVALID_WITHDRAWAL_DECISION", "Provide the required decision details");
  const { id, status, reason, payoutReference, payoutVerified } = parsed.data;
  const from = { approved: "pending", rejected: "pending", processing: "approved", paid: "processing" };
  return db.client.withSession((session) => session.withTransaction(async () => {
    await requireWithdrawalAdmin(db, adminId, session, false);
    const now = new Date();
    const result = await db.collection<Withdrawal>("withdrawal_requests").findOneAndUpdate(
      { id, operationId: { $not: demoOperation }, status: from[status] as Status },
      { $set: { status, updatedAt: now, reviewerId: adminId, reviewedAt: now,
        ...(reason ? { reason } : {}), ...(status === "paid" ? { providerPayoutId: payoutReference } : {}) } },
      { session, projection: { hostId: 1, payoutAccountId: 1 } },
    );
    if (!result) throw new HttpError(409, "WITHDRAWAL_CONFLICT", "This withdrawal has changed");
    if (status === "approved") {
      const payouts = db.collection("payout_accounts");
      const payout = await payouts.findOne({ id: result.payoutAccountId, hostId: result.hostId }, { session,
        projection: { provider: 1, status: 1, encryptedDetails: 1 },
      });
      if (payout?.provider === manualPayoutProvider) {
        if (!payoutVerified) {
          throw new HttpError(400, "PAYOUT_DETAILS_CONFIRMATION_REQUIRED", "Verify the payout destination before approval");
        }
        if (!payout.encryptedDetails || !["pending", "approved"].includes(String(payout.status))) {
          throw new HttpError(409, "PAYOUT_DETAILS_UNAVAILABLE", "Payout details are unavailable");
        }
        if (payout.status === "pending") {
          await payouts.updateOne({ _id: payout._id, status: "pending" }, { $set: { status: "approved", updatedAt: now } }, { session });
        }
      }
    }
    if (status === "rejected") await releaseHold(db, session, id);
    if (status === "paid") await settleHold(db, session, id, payoutReference!);
    await recordAuditEvent(db, session, { actorId: adminId, action: `withdrawal_${status}`,
      targetType: "withdrawal_request", targetId: id, createdAt: now,
      metadata: { ...(reason ? { reason } : {}), ...(status === "paid" ? { payoutReference } : {}) },
    });
    return result.hostId;
  }));
}