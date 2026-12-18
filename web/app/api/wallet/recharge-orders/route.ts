import { customRechargeRequest, createRazorpayOrder, listRazorpayOrders, razorpayEnabled } from "../../../../src/server/modules/payments/razorpay";
import { createSandboxOrder, latestSandboxOrder, rechargeRequest, sandboxRechargeEnabled } from "../../../../src/server/modules/payments/recharge";
import { requireWalletCustomer } from "../../../../src/server/modules/wallet/access";
import { requestedBrand } from "../../../../src/server/shared/brand-context";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request) {
  try {
    const actor = await requireWalletCustomer(request);
    const db = getDatabase();
    const useRazorpay = razorpayEnabled(db);
    if (!useRazorpay && !sandboxRechargeEnabled(db)) {
      throw new HttpError(503, "RECHARGE_UNAVAILABLE", "Wallet recharge is unavailable");
    }
    const key = request.headers.get("Idempotency-Key");
    if (!key || !/^[A-Za-z0-9_-]{8,128}$/.test(key)) {
      throw new HttpError(400, "INVALID_IDEMPOTENCY_KEY", "Provide a valid recharge request ID");
    }
    const body: unknown = await request.json().catch(() => null);
    const custom = customRechargeRequest.safeParse(body);
    const packageQuote = rechargeRequest.safeParse(body);
    if (!custom.success && !packageQuote.success) {
      throw new HttpError(400, "INVALID_RECHARGE_REQUEST", "Choose a recharge package or enter an amount of at least INR 1.00.");
    }
    let result;
    if (custom.success) {
      if (!useRazorpay) throw new HttpError(503, "CUSTOM_RECHARGE_UNAVAILABLE", "Custom recharge requires Razorpay.");
      const brandId = requestedBrand(request) ?? (actor.brandIds.length === 1 ? actor.brandIds[0] : undefined);
      if (!brandId) throw new HttpError(400, "RECHARGE_BRAND_REQUIRED", "Select a brand to recharge.");
      result = await createRazorpayOrder(db, actor, { ...custom.data, brandId }, key);
    } else if (packageQuote.success) {
      const create = useRazorpay ? createRazorpayOrder : createSandboxOrder;
      result = await create(db, actor, packageQuote.data, key);
    } else {
      throw new HttpError(400, "INVALID_RECHARGE_REQUEST", "Choose a valid recharge package.");
    }
    const { order, created } = result;
    return Response.json(order, { status: created ? 201 : 200, headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function GET(request: Request) {
  try {
    const actor = await requireWalletCustomer(request);
    const db = getDatabase();
    const razorpayOrders = razorpayEnabled(db) ? await listRazorpayOrders(db, actor) : [];
    const order = razorpayOrders[0] ?? (sandboxRechargeEnabled(db) ? await latestSandboxOrder(db, actor) : null);
    return Response.json({ order, pendingOrders: razorpayOrders.filter(item => item.status === "pending") }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
