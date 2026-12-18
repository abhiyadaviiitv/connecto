import { createHash, randomUUID } from "node:crypto";
import { MongoServerError, type Db } from "mongodb";
import { z } from "zod";
import type { Account } from "../auth/identity";
import { applyWalletOperation } from "../wallet/ledger";
import { HttpError } from "../../shared/http-error";

const amount = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
export const rechargeRequest = z.strictObject({
  packageId: z.string().trim().min(1).max(128),
  pricePaise: amount.min(1),
  creditPaise: amount.min(1),
  bonusPaise: amount,
});

export type Quote = z.infer<typeof rechargeRequest>;
type Package = {
  id: string; brandId: string; label: string; currency: "INR";
  pricePaise: number; creditPaise: number; bonusPaise: number; enabled: boolean;
};
export type Order = {
  id: string; userId: string; brandId: string; packageId: string;
  amountPaise: number; creditPaise: number; bonusPaise: number; currency: "INR";
  provider: "sandbox" | "razorpay"; providerOrderId: string;
  status: "pending" | "paid" | "failed" | "refunded"; createdAt: Date;
  paidAt?: Date; providerPaymentId?: string;
};

function unavailable() {
  return new HttpError(404, "RECHARGE_PACKAGE_UNAVAILABLE", "This recharge package is unavailable");
}

export function sandboxRechargeEnabled(db: Db) {
  return process.env.NODE_ENV === "development" && db.databaseName === "connecto_dev" &&
    process.env.CONNECTO_SANDBOX_RECHARGE === "true";
}

export async function listRechargePackages(db: Db, actor: Account) {
  const brands = await db.collection("brands").distinct<string>("id", {
    id: { $in: actor.brandIds }, enabled: true,
  });
  return db.collection<Package>("recharge_packages").find(
    { brandId: { $in: brands }, enabled: true, currency: "INR" },
    { projection: { _id: 0, id: 1, brandId: 1, label: 1, currency: 1, pricePaise: 1, creditPaise: 1, bonusPaise: 1 } },
  ).sort({ pricePaise: 1, id: 1 }).toArray();
}

export function sameQuote(order: Pick<Order, "amountPaise" | "creditPaise" | "bonusPaise">, quote: Quote) {
  return order.amountPaise === quote.pricePaise && order.creditPaise === quote.creditPaise &&
    order.bonusPaise === quote.bonusPaise;
}

export async function rechargeSnapshot(db: Db, actor: Account, quote: Quote) {
  const selected = await db.collection<Package>("recharge_packages").findOne({
    id: quote.packageId, brandId: { $in: actor.brandIds }, enabled: true, currency: "INR",
  });
  if (!selected || !await db.collection("brands").findOne({ id: selected.brandId, enabled: true })) throw unavailable();

  const snapshot = { amountPaise: selected.pricePaise, creditPaise: selected.creditPaise, bonusPaise: selected.bonusPaise };
  if (!sameQuote(snapshot, quote)) {
    throw new HttpError(409, "RECHARGE_PRICE_CHANGED", "The recharge package changed. Refresh and review the amount");
  }

  return { ...snapshot, brandId: selected.brandId, packageId: selected.id, currency: selected.currency };
}

function summarize({ id, packageId, currency, amountPaise, creditPaise, bonusPaise, status, createdAt, paidAt }: Order) {
  return { id, packageId, currency, amountPaise, creditPaise, bonusPaise, status, createdAt, paidAt, sandbox: true };
}

export async function createSandboxOrder(db: Db, actor: Account, quote: Quote, key: string) {
  const provider = "sandbox" as const;
  const providerOrderId = createHash("sha256").update(JSON.stringify([actor.id, key])).digest("hex");
  const orders = db.collection<Order>("payment_orders");
  const selector = { provider, providerOrderId, userId: actor.id };

  const replay = (existing: Order) => {
    if (!actor.brandIds.includes(existing.brandId)) throw unavailable();
    if (existing.packageId !== quote.packageId || !sameQuote(existing, quote)) {
      throw new HttpError(409, "RECHARGE_KEY_CONFLICT", "This request ID was already used for another order");
    }
    return { order: summarize(existing), created: false };
  };

  const existing = await orders.findOne(selector);
  if (existing) return replay(existing);

  const snapshot = await rechargeSnapshot(db, actor, quote);

  const order: Order = {
    ...selector, ...snapshot, id: randomUUID(), status: "pending", createdAt: new Date(),
  };
  try {
    await orders.insertOne({ ...order });
    return { order: summarize(order), created: true };
  } catch (error) {
    if (!(error instanceof MongoServerError) || error.code !== 11000) throw error;
    const winner = await orders.findOne(selector);
    if (!winner) throw error;
    return replay(winner);
  }
}

export async function latestSandboxOrder(db: Db, actor: Account) {
  const order = await db.collection<Order>("payment_orders").findOne(
    { userId: actor.id, brandId: { $in: actor.brandIds }, provider: "sandbox" },
    { sort: { createdAt: -1, id: -1 } },
  );
  return order ? summarize(order) : null;
}

export async function completeSandboxOrder(db: Db, actor: Account, orderId: string, outcome: "paid" | "failed") {
  const orders = db.collection<Order>("payment_orders");
  const selector = {
    id: orderId, userId: actor.id, brandId: { $in: actor.brandIds },
    currency: "INR" as const, provider: "sandbox" as const,
  };
  const now = new Date();
  const complete = () => db.client.withSession((session) => session.withTransaction(async () => {
    const order = await orders.findOne(selector, { session });
    if (!order || !await db.collection("brands").findOne({ id: order.brandId, enabled: true }, { session })) {
      throw new HttpError(404, "RECHARGE_ORDER_NOT_FOUND", "Recharge order unavailable");
    }
    if (order.status === outcome) return summarize(order);
    if (order.status !== "pending") {
      throw new HttpError(409, "RECHARGE_RESULT_CONFLICT", "This recharge order already has a different result");
    }

    const result = outcome === "paid"
      ? { status: outcome, paidAt: now, providerPaymentId: `sandbox_${order.providerOrderId}` }
      : { status: outcome };
    const settled = await orders.findOneAndUpdate(
      { ...selector, status: "pending" }, { $set: { ...result, updatedAt: now } },
      { session, returnDocument: "after" },
    );
    if (!settled) throw new HttpError(409, "RECHARGE_RESULT_CONFLICT", "This recharge order already has a result");

    if (outcome === "paid") {
      await applyWalletOperation(db, order.userId, {
        operationId: `recharge:${order.id}`,
        referenceId: order.id,
        reason: "recharge",
        paidDeltaPaise: order.creditPaise,
        promoDeltaPaise: order.bonusPaise,
      }, session);
    }
    return summarize(settled);
  }));
  try {
    return await complete();
  } catch (error) {
    if (!(error instanceof MongoServerError) || error.code !== 11000) throw error;
    return complete();
  }
}
