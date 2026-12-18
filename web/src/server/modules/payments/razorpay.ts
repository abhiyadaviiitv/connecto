import { createHash, createHmac, timingSafeEqual } from "node:crypto";
import { MongoServerError, type Db } from "mongodb";
import { z } from "zod";
import type { Account } from "../auth/identity";
import { applyWalletOperation } from "../wallet/ledger";
import { HttpError } from "../../shared/http-error";
import { rechargeSnapshot, sameQuote, type Order, type Quote } from "./recharge";

type RazorpayOrder = Order & { provider: "razorpay"; razorpayKeyId: string; customAmount?: boolean };
export const customRechargeRequest = z.strictObject({ amountPaise: z.number().int().min(100).max(Number.MAX_SAFE_INTEGER) });
type CustomRecharge = z.infer<typeof customRechargeRequest> & { brandId: string };

const paymentId = z.string().regex(/^pay_[A-Za-z0-9]{1,64}$/);
const orderId = z.string().regex(/^order_[A-Za-z0-9]{1,64}$/);
const remoteOrder = z.object({ id: orderId, amount: z.number().int(), currency: z.string(), receipt: z.string() });
const payment = z.object({
  id: paymentId, order_id: orderId, amount: z.number().int(), currency: z.string(),
  status: z.string(), captured: z.boolean(), amount_refunded: z.number().int().nonnegative(),
});
const proofSchema = z.strictObject({
  razorpayOrderId: orderId,
  razorpayPaymentId: paymentId,
  razorpaySignature: z.string().regex(/^[a-f0-9]{64}$/i),
});
export const verificationRequest = z.union([proofSchema, z.strictObject({}).transform(() => undefined)]);
type Proof = z.infer<typeof proofSchema>;

function config(db: Db) {
  const keyId = process.env.RAZORPAY_KEY_ID?.trim();
  const secret = process.env.RAZORPAY_KEY_SECRET?.trim();
  if (!keyId || !secret) return null;
  if (/^rzp_test_[A-Za-z0-9]+$/.test(keyId) &&
      (process.env.NODE_ENV !== "production" || db.databaseName === "connecto_staging")) return { keyId, secret };
  if (/^rzp_live_[A-Za-z0-9]+$/.test(keyId) && process.env.NODE_ENV === "production" &&
      process.env.RAZORPAY_ENABLE_LIVE === "true" && !["connecto_staging", "connecto_dev"].includes(db.databaseName)) {
    return { keyId, secret };
  }
  return null;
}

export function razorpayEnabled(db: Db) {
  return config(db) !== null;
}

function requireConfig(db: Db) {
  const value = config(db);
  if (!value) throw new HttpError(503, "RAZORPAY_DISABLED", "Razorpay checkout is unavailable");
  return value;
}

type Config = ReturnType<typeof requireConfig>;
const unavailable = () => new HttpError(503, "RAZORPAY_UNAVAILABLE", "Could not reach Razorpay. Retry the same order.");
const notFound = () => new HttpError(404, "RECHARGE_ORDER_NOT_FOUND", "Recharge order unavailable");

async function razorpay<T>(config: Config, path: string, schema: z.ZodType<T>, body?: object): Promise<T> {
  try {
    const auth = Buffer.from(`${config.keyId}:${config.secret}`).toString("base64");
    const result = await fetch(`https://api.razorpay.com/v1${path}`, {
      method: body ? "POST" : "GET",
      headers: { Authorization: `Basic ${auth}`, ...(body ? { "Content-Type": "application/json" } : {}) },
      body: body ? JSON.stringify(body) : undefined,
      signal: AbortSignal.timeout(8_000),
      redirect: "error",
    });
    if (!result.ok) throw unavailable();
    return schema.parse(await result.json());
  } catch {
    throw unavailable();
  }
}

function identity(userId: string, key: string) {
  const hash = createHash("sha256").update(JSON.stringify(["razorpay", userId, key])).digest("hex");
  return `${hash.slice(0, 8)}-${hash.slice(8, 12)}-8${hash.slice(13, 16)}-a${hash.slice(17, 20)}-${hash.slice(20, 32)}`;
}

function summarize(order: RazorpayOrder, keyId: string) {
  const { id, packageId, currency, amountPaise, creditPaise, bonusPaise, status, createdAt, paidAt } = order;
  return {
    id, packageId, currency, amountPaise, creditPaise, bonusPaise, status, createdAt, paidAt, sandbox: false,
    provider: "razorpay",
    customAmount: order.customAmount === true,
    checkout: status === "pending" && orderId.safeParse(order.providerOrderId).success
      ? { keyId, orderId: order.providerOrderId }
      : null,
  };
}

async function initialize(db: Db, order: RazorpayOrder, credentials: Config) {
  if (order.razorpayKeyId !== credentials.keyId) {
    throw new HttpError(503, "RAZORPAY_ACCOUNT_CHANGED", "Contact support to reconcile this order.");
  }
  if (orderId.safeParse(order.providerOrderId).success || order.status !== "pending") return order;
  const lookup = async () => {
    const result = await razorpay(credentials, `/orders?receipt=${encodeURIComponent(order.id)}&count=2`,
      z.object({ items: z.array(remoteOrder) }));
    return result.items.find(item => item.receipt === order.id);
  };
  let remote = await lookup();
  if (!remote) {
    try {
      remote = await razorpay(credentials, "/orders", remoteOrder, {
        amount: order.amountPaise, currency: order.currency, receipt: order.id, partial_payment: false,
      });
    } catch {
      remote = await lookup();
      if (!remote) throw unavailable();
    }
  }
  if (remote.receipt !== order.id || remote.amount !== order.amountPaise || remote.currency !== order.currency) {
    throw new HttpError(409, "RAZORPAY_ORDER_MISMATCH", "Razorpay order does not match this recharge.");
  }
  const orders = db.collection<RazorpayOrder>("payment_orders");
  const selector = { id: order.id, provider: "razorpay" as const };
  const updated = await orders.findOneAndUpdate({ ...selector, providerOrderId: order.providerOrderId },
    { $set: { providerOrderId: remote.id, updatedAt: new Date() } }, { returnDocument: "after" });
  const current = updated ?? await orders.findOne(selector);
  if (!current || current.providerOrderId !== remote.id) throw unavailable();
  return current;
}

export async function createRazorpayOrder(db: Db, actor: Account, quote: Quote | CustomRecharge, key: string) {
  const credentials = requireConfig(db);
  const id = identity(actor.id, key);
  const orders = db.collection<RazorpayOrder>("payment_orders");
  const selector = { id, provider: "razorpay" as const, userId: actor.id };
  let order: RazorpayOrder | null = await orders.findOne(selector);
  let created = false;
  if (!order) {
    const selected = "packageId" in quote ? await rechargeSnapshot(db, actor, quote) : {
      amountPaise: quote.amountPaise, creditPaise: quote.amountPaise, bonusPaise: 0,
      packageId: "custom", brandId: quote.brandId, currency: "INR" as const, customAmount: true,
    };
    if (!("packageId" in quote) && (!actor.brandIds.includes(quote.brandId) ||
        !await db.collection("brands").findOne({ id: quote.brandId, enabled: true }))) throw notFound();
    if (selected.amountPaise < 100) {
      throw new HttpError(400, "RECHARGE_AMOUNT_TOO_LOW", "Razorpay payments start at ₹1.00.");
    }
    const first: RazorpayOrder = {
      ...selector, ...selected, razorpayKeyId: credentials.keyId, providerOrderId: `init_${id}`,
      status: "pending", createdAt: new Date(),
    };
    try {
      await orders.insertOne(first);
      order = first;
      created = true;
    } catch (error) {
      if (!(error instanceof MongoServerError) || error.code !== 11000) throw error;
      order = await orders.findOne(selector);
      if (!order) throw error;
    }
  }
  if (!actor.brandIds.includes(order.brandId)) throw notFound();
  const sameRequest = "packageId" in quote
    ? !order.customAmount && order.packageId === quote.packageId && sameQuote(order, quote)
    : order.customAmount === true && order.brandId === quote.brandId && order.amountPaise === quote.amountPaise;
  if (!sameRequest) {
    throw new HttpError(409, "RECHARGE_KEY_CONFLICT", "This request ID was already used for another order");
  }
  return { order: summarize(await initialize(db, order, credentials), credentials.keyId), created };
}

export async function listRazorpayOrders(db: Db, actor: Account) {
  const { keyId } = requireConfig(db);
  const orders = await db.collection<RazorpayOrder>("payment_orders").find({
    provider: "razorpay", userId: actor.id, brandId: { $in: actor.brandIds }, razorpayKeyId: keyId,
  }).sort({ createdAt: -1, id: -1 }).limit(20).toArray();
  return orders.map(order => summarize(order, keyId));
}

function assertProof(order: RazorpayOrder, proof: Proof, secret: string) {
  const expected = createHmac("sha256", secret).update(`${order.providerOrderId}|${proof.razorpayPaymentId}`).digest();
  if (order.providerOrderId !== proof.razorpayOrderId ||
      !timingSafeEqual(expected, Buffer.from(proof.razorpaySignature, "hex"))) {
    throw new HttpError(400, "INVALID_RAZORPAY_SIGNATURE", "Could not verify the payment signature.");
  }
}

export async function verifyRazorpayOrder(db: Db, actor: Account, id: string, proof?: Proof) {
  const credentials = requireConfig(db);
  const row = await db.collection<RazorpayOrder>("payment_orders").findOne({
    id, provider: "razorpay", userId: actor.id, brandId: { $in: actor.brandIds },
  });
  if (!row) throw notFound();
  const order = await initialize(db, row, credentials);
  if (proof) assertProof(order, proof, credentials.secret);
  return reconcile(db, order, credentials, proof?.razorpayPaymentId);
}

export async function refreshRazorpayOrder(db: Db, id: string) {
  const credentials = requireConfig(db);
  const row = await db.collection<RazorpayOrder>("payment_orders").findOne({
    id, provider: "razorpay", razorpayKeyId: credentials.keyId,
  });
  if (!row || !orderId.safeParse(row.providerOrderId).success) throw notFound();
  return reconcile(db, row, credentials);
}

export async function reconcileRazorpayCapture(db: Db, gatewayOrderId: string, gatewayPaymentId: string) {
  const row = await db.collection<RazorpayOrder>("payment_orders").findOne({
    provider: "razorpay", providerOrderId: gatewayOrderId,
  });
  if (!row || row.status !== "pending") return;
  const credentials = requireConfig(db);
  const order = await initialize(db, row, credentials);
  await reconcile(db, order, credentials, gatewayPaymentId);
}

async function reconcile(db: Db, order: RazorpayOrder, credentials: Config, gatewayPaymentId?: string) {
  const orders = db.collection<RazorpayOrder>("payment_orders");
  const selector = { id: order.id, provider: "razorpay" as const, userId: order.userId };
  if (order.status !== "pending") return summarize(order, credentials.keyId);

  const valid = (p: z.infer<typeof payment>) => p.order_id === order.providerOrderId &&
    p.amount === order.amountPaise && p.currency === order.currency;
  const captured = (p: z.infer<typeof payment>) =>
    valid(p) && p.status === "captured" && p.captured && p.amount_refunded === 0;
  let confirmed: z.infer<typeof payment> | undefined;
  if (gatewayPaymentId) {
    const details = await razorpay(credentials, `/payments/${gatewayPaymentId}`, payment);
    if (details.id !== gatewayPaymentId || !valid(details)) {
      throw new HttpError(409, "RAZORPAY_PAYMENT_MISMATCH", "Payment does not match this recharge.");
    }
    if (captured(details)) confirmed = details;
  } else {
    const payments = await razorpay(credentials, `/orders/${order.providerOrderId}/payments`,
      z.object({ items: z.array(payment) }));
    confirmed = payments.items.find(captured);
  }
  if (!confirmed) return summarize(order, credentials.keyId);
  const providerPaymentId = confirmed.id;

  const settle = () => db.client.withSession(session => session.withTransaction(async () => {
    const now = new Date();
    const settled = await orders.findOneAndUpdate(
      { ...selector, providerOrderId: order.providerOrderId, status: "pending" },
      { $set: { status: "paid", paidAt: now, updatedAt: now, providerPaymentId } },
      { session, returnDocument: "after" },
    );
    if (!settled) {
      const current = await orders.findOne(selector, { session });
      if (!current) throw notFound();
      return summarize(current, credentials.keyId);
    }
    await applyWalletOperation(db, settled.userId, {
      operationId: `recharge:${settled.id}`, referenceId: settled.id, reason: "recharge",
      paidDeltaPaise: settled.creditPaise, promoDeltaPaise: settled.bonusPaise,
    }, session);
    return summarize(settled, credentials.keyId);
  }));
  try {
    return await settle();
  } catch (error) {
    if (!(error instanceof MongoServerError) || error.code !== 11000) throw error;
    return settle();
  }
}
