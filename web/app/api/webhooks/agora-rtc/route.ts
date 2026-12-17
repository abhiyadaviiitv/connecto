import { allowsTestFinance } from "../../../../src/server/shared/test-finance";
import { createHmac, timingSafeEqual } from "node:crypto";
import { z } from "zod";
import { recordRtcPresence } from "../../../../src/server/modules/sessions/calls";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const event = z.object({
  productId: z.literal(1), eventType: z.union([z.literal(107), z.literal(108)]),
  payload: z.object({
    channelName: z.string().regex(/^call_[a-f\d-]{36}$/i),
    uid: z.union([z.literal(101), z.literal(102)]),
    clientSeq: z.number().int().nonnegative(),
    ts: z.number().int().positive(),
  }),
});

async function readBody(request: Request) {
  const reader = request.body?.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  if (!reader) return Buffer.alloc(0);
  try {
    for (;;) {
      const chunk = await reader.read();
      if (chunk.done) break;
      size += chunk.value.length;
      if (size > 65536) {
        await reader.cancel();
        throw new HttpError(413, "RTC_EVENT_TOO_LARGE", "RTC notification too large");
      }
      chunks.push(chunk.value);
    }
    return Buffer.concat(chunks);
  } finally {
    reader.releaseLock();
  }
}

export async function POST(request: Request) {
  try {
    const secret = process.env.AGORA_RTC_WEBHOOK_SECRET;
    const db = getDatabase();
    if (!secret || !allowsTestFinance(db.databaseName)) {
      throw new HttpError(503, "RTC_EVENTS_DISABLED", "RTC billing notifications are unavailable");
    }
    const signature = request.headers.get("Agora-Signature-V2") ?? "";
    if (!/^[a-f\d]{64}$/i.test(signature)) throw new HttpError(401, "INVALID_RTC_SIGNATURE", "Invalid notification signature");
    const body = await readBody(request);
    const expected = createHmac("sha256", secret).update(body).digest();
    if (!timingSafeEqual(expected, Buffer.from(signature, "hex"))) {
      throw new HttpError(401, "INVALID_RTC_SIGNATURE", "Invalid notification signature");
    }
    let data: unknown;
    try { data = JSON.parse(body.toString("utf8")); }
    catch { throw new HttpError(400, "INVALID_RTC_EVENT", "Invalid notification body"); }
    const result = event.safeParse(data);
    if (result.success) {
      const { channelName, uid, clientSeq, ts } = result.data.payload;
      if (ts * 1000 <= Date.now() + 5000) {
        await recordRtcPresence(db, channelName.slice(5), uid, clientSeq, new Date(ts * 1000), result.data.eventType === 107);
      }
    }
    return Response.json({ received: true });
  } catch (error) {
    return respondToApiError(error);
  }
}
