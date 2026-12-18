import { createHmac, timingSafeEqual } from "node:crypto";
import { z } from "zod";
import { reconcileRazorpayCapture } from "../../../../src/server/modules/payments/razorpay";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

const capture = z.object({
  payload: z.object({ payment: z.object({ entity: z.object({
    id: z.string().regex(/^pay_[A-Za-z0-9]{1,64}$/),
    order_id: z.string().regex(/^order_[A-Za-z0-9]{1,64}$/),
  }) }) }),
});

export async function POST(request: Request) {
  try {
    const secret = process.env.RAZORPAY_WEBHOOK_SECRET?.trim();
    if (!secret) throw new HttpError(503, "RAZORPAY_WEBHOOK_DISABLED", "Razorpay webhook unavailable");
    const signature = request.headers.get("X-Razorpay-Signature") ?? "";
    if (!/^[a-f0-9]{64}$/i.test(signature)) {
      throw new HttpError(401, "INVALID_RAZORPAY_SIGNATURE", "Invalid webhook signature");
    }
    const reader = request.body?.getReader();
    const chunks: Uint8Array[] = [];
    let size = 0;
    if (reader) {
      while (true) {
        const result = await reader.read();
        if (result.done) break;
        size += result.value.byteLength;
        if (size > 128 * 1024) {
          await reader.cancel();
          throw new HttpError(413, "RAZORPAY_WEBHOOK_TOO_LARGE", "Webhook payload too large");
        }
        chunks.push(result.value);
      }
    }
    const raw = Buffer.concat(chunks);
    const expected = createHmac("sha256", secret).update(raw).digest();
    if (!timingSafeEqual(expected, Buffer.from(signature, "hex"))) {
      throw new HttpError(401, "INVALID_RAZORPAY_SIGNATURE", "Invalid webhook signature");
    }
    let body: unknown;
    try { body = JSON.parse(raw.toString("utf8")); }
    catch { throw new HttpError(400, "INVALID_RAZORPAY_WEBHOOK", "Invalid webhook payload"); }
    if (z.object({ event: z.literal("payment.captured") }).safeParse(body).success) {
      const parsed = capture.safeParse(body);
      if (!parsed.success) throw new HttpError(400, "INVALID_RAZORPAY_WEBHOOK", "Invalid captured payment");
      const entity = parsed.data.payload.payment.entity;
      await reconcileRazorpayCapture(getDatabase(), entity.order_id, entity.id);
    }
    return Response.json({ received: true });
  } catch (error) {
    return respondToApiError(error);
  }
}
