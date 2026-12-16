import { randomUUID } from "node:crypto";
import { MongoServerError } from "mongodb";
import { z } from "zod";
import { authenticate } from "../../../../../src/server/modules/auth/identity";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const defaults = { calls: true, messages: true, promotions: false };
const headers = { "Cache-Control": "no-store" };
const patch = z.strictObject({ calls: z.boolean().optional(), messages: z.boolean().optional(), promotions: z.boolean().optional() })
  .refine((fields) => Object.keys(fields).length > 0);
type Preferences = typeof defaults & { userId: string };

async function customerId(request: Request) {
  const account = await authenticate(request);
  if (!account || account.role !== "customer" || account.accountStatus !== "active") {
    throw new HttpError(403, "CUSTOMER_SETTINGS_FORBIDDEN", "An active customer account is required");
  }
  return account.id;
}

function data(preferences: typeof defaults = defaults) {
  return Response.json({ calls: preferences.calls, messages: preferences.messages, promotions: preferences.promotions }, { headers });
}

export async function GET(request: Request) {
  try {
    const userId = await customerId(request);
    const preferences = await getDatabase().collection<Preferences>("notification_preferences").findOne({ userId });
    return data(preferences ?? undefined);
  } catch (error) { return respondToApiError(error); }
}

export async function PATCH(request: Request) {
  try {
    const userId = await customerId(request);
    const parsed = patch.safeParse(await request.json().catch(() => null));
    if (!parsed.success) throw new HttpError(400, "INVALID_NOTIFICATION_PREFERENCES", "Provide one or more notification preferences");
    const changes = parsed.data;
    const collection = getDatabase().collection<Preferences>("notification_preferences");
    const now = new Date();
    const missing = Object.fromEntries(Object.entries(defaults).filter(([key]) => !(key in changes)));
    const update = { $set: { ...changes, updatedAt: now }, $setOnInsert: { ...missing, id: randomUUID(), userId, createdAt: now } };
    const save = (upsert: boolean) => collection.findOneAndUpdate({ userId }, update, { upsert, returnDocument: "after" });
    let preferences;
    try { preferences = await save(true); }
    catch (error) {
      if (!(error instanceof MongoServerError) || error.code !== 11000 || !error.keyPattern?.userId) throw error;
      preferences = await save(false);
    }
    if (!preferences) throw new HttpError(503, "PREFERENCES_UNAVAILABLE", "Could not save notification preferences");
    return data(preferences);
  } catch (error) { return respondToApiError(error); }
}
