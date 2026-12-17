import { randomUUID } from "node:crypto";
import { MongoServerError } from "mongodb";
import { z } from "zod";
import { authenticate } from "../../../../src/server/modules/auth/identity";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

const registration = z.strictObject({
  installationId: z.string().regex(/^[cdef][\w-]{21}$/),
  brandId: z.string().min(1).max(128),
  active: z.boolean(),
  callActions: z.boolean().default(false),
});

export async function PUT(request: Request) {
  try {
    const account = await authenticate(request);
    if (!account || account.role === "admin" ||
        (account.role === "customer" && account.accountStatus !== "active")) {
      throw new HttpError(403, "NOTIFICATION_ACCOUNT_REQUIRED", "A linked mobile account is required");
    }
    const parsed = registration.safeParse(await request.json().catch(() => null));
    if (!parsed.success) {
      throw new HttpError(400, "INVALID_DEVICE_REGISTRATION", "Invalid Android device registration");
    }
    const { installationId, brandId, active, callActions } = parsed.data;
    const db = getDatabase();
    const devices = db.collection("device_tokens");
    const token = installationId;
    const updatedAt = new Date();
    if (active) {
      if (!account.brandIds.includes(brandId) || !await db.collection("brands").findOne({ id: brandId, enabled: true })) {
        throw new HttpError(403, "NOTIFICATION_BRAND_FORBIDDEN", "This brand is unavailable for notifications");
      }
      const update = {
        $set: { userId: account.id, brandId, platform: "android", active, callActions, updatedAt },
        $setOnInsert: { id: randomUUID(), createdAt: updatedAt },
      };
      try {
        await devices.updateOne({ token }, update, { upsert: true });
      } catch (error) {
        if (!(error instanceof MongoServerError) || error.code !== 11000 || !error.keyPattern?.token) throw error;
        await devices.updateOne({ token }, update);
      }
    } else {
      await devices.updateOne({ token, userId: account.id, brandId }, { $set: { active, updatedAt } });
    }
    return new Response(null, { status: 204 });
  } catch (error) {
    return respondToApiError(error);
  }
}
