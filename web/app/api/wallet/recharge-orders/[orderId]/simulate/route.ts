import { z } from "zod";
import { completeSandboxOrder, sandboxRechargeEnabled } from "../../../../../../src/server/modules/payments/recharge";
import { requireWalletCustomer } from "../../../../../../src/server/modules/wallet/access";
import { getDatabase } from "../../../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const requestSchema = z.strictObject({ outcome: z.enum(["paid", "failed"]) });

export async function POST(request: Request, { params }: { params: Promise<{ orderId: string }> }) {
  try {
    const actor = await requireWalletCustomer(request);
    const db = getDatabase();
    if (!sandboxRechargeEnabled(db)) {
      throw new HttpError(503, "RECHARGE_SANDBOX_DISABLED", "Sandbox recharge is unavailable");
    }
    const { orderId } = await params;
    if (!z.uuid().safeParse(orderId).success) throw new HttpError(404, "RECHARGE_ORDER_NOT_FOUND", "Recharge order unavailable");
    const result = requestSchema.safeParse(await request.json().catch(() => null));
    if (!result.success) throw new HttpError(400, "INVALID_SANDBOX_RESULT", "Choose a sandbox payment result");
    const order = await completeSandboxOrder(db, actor, orderId, result.data.outcome);
    return Response.json(order, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
