import { z } from "zod";
import { verificationRequest, verifyRazorpayOrder } from "../../../../../../src/server/modules/payments/razorpay";
import { requireWalletCustomer } from "../../../../../../src/server/modules/wallet/access";
import { getDatabase } from "../../../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request, { params }: { params: Promise<{ orderId: string }> }) {
  try {
    const actor = await requireWalletCustomer(request);
    const { orderId } = await params;
    if (!z.uuid().safeParse(orderId).success) throw new HttpError(404, "RECHARGE_ORDER_NOT_FOUND", "Recharge order unavailable");
    const payload = verificationRequest.safeParse(await request.json().catch(() => null));
    if (!payload.success) throw new HttpError(400, "INVALID_PAYMENT_RESULT", "Provide a valid payment result");
    const result = await verifyRazorpayOrder(
      getDatabase(), actor, orderId, payload.data,
    );
    return Response.json(result, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
