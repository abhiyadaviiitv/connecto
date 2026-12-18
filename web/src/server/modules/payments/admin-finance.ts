import { recordAuditEvent } from "../../shared/audit";
import type { ClientSession, Db } from "mongodb";
import { z } from "zod";
import { HttpError } from "../../shared/http-error";
import { applyWalletOperation } from "../wallet/ledger";

const id = z.string().trim().min(1).max(128);
const paise = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const packageInput = z.strictObject({
  id, brandId: id, label: z.string().trim().min(1).max(100),
  pricePaise: paise.min(1), creditPaise: paise.min(1), bonusPaise: paise,
  enabled: z.boolean(), revision: z.iso.datetime().nullable(),
}).refine(({ creditPaise, bonusPaise }) => Number.isSafeInteger(creditPaise + bonusPaise));
const refundInput = z.strictObject({
  orderId: id,
  reason: z.string().trim().min(1).max(500),
});

type Package = Omit<z.infer<typeof packageInput>, "revision"> & { currency: "INR"; createdAt: Date; updatedAt?: Date };
type Order = {
  id: string; brandId: string; userId: string; packageId: string; provider: string;
  currency: "INR"; amountPaise: number; creditPaise: number; bonusPaise: number;
  paidAt?: Date; razorpayKeyId?: string; providerOrderId?: string;
  status: "pending" | "paid" | "failed" | "refunded"; createdAt: Date; refundedAt?: Date; refundReason?: string;
};
export const paymentStatuses = ["pending", "paid", "failed", "refunded"] as const;

async function requireStaff(db: Db, adminId: string, session: ClientSession) {
  const admin = await db.collection("users").findOne({ id: adminId, role: "admin", accountStatus: "active", isDummy: false }, { session });
  if (!admin) throw new HttpError(403, "ADMIN_REQUIRED", "An active staff account is required");
}

export async function listFinance(db: Db, page: number, status?: Order["status"], view?: "packages" | "orders") {
  const skip = (page - 1) * 25;
  const [packages, orders, brands] = await Promise.all([
    view === "orders" ? [] : db.collection<Package>("recharge_packages").find({}, { projection: { _id: 0 } })
      .sort({ brandId: 1, label: 1, id: 1 }).skip(skip).limit(26).toArray(),
    view === "packages" ? [] : db.collection<Order>("payment_orders").find(status ? { status } : {}, { projection: {
      _id: 0, id: 1, brandId: 1, userId: 1, packageId: 1, provider: 1, currency: 1, status: 1,
      amountPaise: 1, creditPaise: 1, bonusPaise: 1, createdAt: 1, refundedAt: 1, refundReason: 1,
      paidAt: 1, razorpayKeyId: 1, providerOrderId: 1,
    } }).sort({ createdAt: -1, id: -1 }).skip(skip).limit(26).toArray(),
    view === "orders" ? [] : db.collection<{ id: string; name: string }>("brands").find({ enabled: true }, { projection: { _id: 0, id: 1, name: 1 } }).sort({ name: 1 }).toArray(),
  ]);
  return { packages, orders, brands };
}

export async function saveRechargePackage(db: Db, adminId: string, input: unknown) {
  const parsed = packageInput.safeParse(input);
  if (!parsed.success) throw new HttpError(400, "INVALID_PACKAGE", "Provide a label, brand, and valid amounts in paise");
  const { revision, ...fields } = parsed.data;
  const packages = db.collection<Package>("recharge_packages");
  return db.client.withSession((session) => session.withTransaction(async () => {
    await requireStaff(db, adminId, session);
    const previous = await packages.findOne({ id: fields.id }, { session });
    if (previous && previous.brandId !== fields.brandId ||
        (previous ? (previous.updatedAt ?? previous.createdAt).toISOString() : null) !== revision) {
      throw new HttpError(409, "PACKAGE_CHANGED", "Reload the latest package before saving");
    }
    const brand = await db.collection("brands").findOne({ id: fields.brandId }, { session });
    if (!brand || (!brand.enabled && (fields.enabled || !previous))) {
      throw new HttpError(400, "PACKAGE_BRAND_UNAVAILABLE", "Select an enabled brand");
    }
    const now = new Date(Math.max(Date.now(), previous ? (previous.updatedAt ?? previous.createdAt).getTime() + 1 : 0));
    if (previous) {
      await packages.updateOne({ id: fields.id }, { $set: { ...fields, updatedAt: now } }, { session });
    } else {
      await packages.insertOne({ ...fields, currency: "INR", createdAt: now, updatedAt: now }, { session });
    }
    await recordAuditEvent(db, session, { actorId: adminId, action: previous ? "recharge_package_updated" : "recharge_package_created",
      targetType: "recharge_package", targetId: fields.id, metadata: { previous, current: fields }, createdAt: now });
  }));
}

export async function refundSandboxRecharge(db: Db, adminId: string, input: unknown) {
  const parsed = refundInput.safeParse(input);
  if (!parsed.success) throw new HttpError(400, "INVALID_REFUND", "Provide the order and a refund reason");
  const { orderId, reason } = parsed.data;
  const orders = db.collection<Order>("payment_orders");
  return db.client.withSession((session) => session.withTransaction(async () => {
    await requireStaff(db, adminId, session);
    const selector = { id: orderId, provider: "sandbox", currency: "INR" as const };
    const order = await orders.findOne(selector, { session });
    if (order?.status === "refunded" && order.refundedAt && order.refundReason === reason) return;
    if (!order || order.status !== "paid") throw new HttpError(409, "REFUND_UNAVAILABLE", "Only paid sandbox recharges can be refunded");

    const wallet = await db.collection("wallets").findOne({ userId: order.userId, currency: "INR" }, { session });
    const credit = wallet && await db.collection("wallet_ledger_entries").findOne({
      walletId: wallet.id, operationId: `recharge:${order.id}`, referenceId: order.id, reason: "recharge",
      paidDeltaPaise: order.creditPaise, promoDeltaPaise: order.bonusPaise,
    }, { session });
    if (!credit) throw new HttpError(409, "REFUND_LEDGER_MISMATCH", "The original wallet credit could not be verified");

    await applyWalletOperation(db, order.userId, {
      operationId: `recharge-refund:${order.id}`, referenceId: order.id, reason: "adjustment",
      paidDeltaPaise: -order.creditPaise, promoDeltaPaise: -order.bonusPaise,
    }, session);
    const now = new Date();
    await orders.updateOne({ ...selector, status: "paid" }, {
      $set: { status: "refunded", refundReason: reason, refundedAt: now, updatedAt: now },
    }, { session });
    await recordAuditEvent(db, session, { actorId: adminId, action: "sandbox_recharge_refunded", targetType: "payment_order", targetId: order.id, metadata: {
      reason, amountPaise: order.amountPaise, creditPaise: order.creditPaise, bonusPaise: order.bonusPaise,
    }, createdAt: now });
  }));
}
