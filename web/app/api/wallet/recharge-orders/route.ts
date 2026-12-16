import { createSandboxOrder, latestSandboxOrder, rechargeRequest, sandboxRechargeEnabled } from "../../../../src/server/modules/payments/recharge";
import { requireWalletCustomer } from "../../../../src/server/modules/wallet/access";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request) {
  try {
    const actor = await requireWalletCustomer(request);
    const db = getDatabase();
    if (!sandboxRechargeEnabled(db)) {
      throw new HttpError(503, "RECHARGE_SANDBOX_DISABLED", "Sandbox recharge is unavailable");
    }
    const key = request.headers.get("Idempotency-Key");
    if (!key || !/^[A-Za-z0-9_-]{8,128}$/.test(key)) {
      throw new HttpError(400, "INVALID_IDEMPOTENCY_KEY", "Provide a valid recharge request ID");
    }
    const payload = rechargeRequest.safeParse(await request.json().catch(() => null));
    if (!payload.success) throw new HttpError(400, "INVALID_RECHARGE_REQUEST", "Choose a recharge package and its displayed amounts");
    const { order, created } = await createSandboxOrder(db, actor, payload.data, key);
    return Response.json(order, { status: created ? 201 : 200, headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function GET(request: Request) {
  try {
    const actor = await requireWalletCustomer(request);
    const db = getDatabase();
    const order = sandboxRechargeEnabled(db) ? await latestSandboxOrder(db, actor) : null;
    return Response.json({ order }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
