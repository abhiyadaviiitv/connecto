import { after } from "next/server";
import { deliverNotification } from "../../../src/server/modules/notifications/delivery";
import { requireCallAccount } from "../../../src/server/modules/auth/identity";
import { callRequest, getActiveCall, idempotencyKey, requestCall } from "../../../src/server/modules/sessions/calls";
import { apiError } from "../../../src/server/shared/api-error";
import { getDatabase } from "../../../src/server/shared/db";
import { respondToApiError } from "../../../src/server/shared/http-error";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

async function callDisplayName(db: ReturnType<typeof getDatabase>, userId: string) {
  const customer = await db.collection<{ displayName?: string }>("users").findOne(
    { id: userId }, { projection: { displayName: 1 } },
  );
  return customer?.displayName?.trim() || undefined;
}

export async function GET(request: Request) {
  try {
    const actor = await requireCallAccount(request, false);
    const db = getDatabase();
    const call = await getActiveCall(db, actor);
    const callerName = call?.status === "ringing" && actor.role === "host"
      ? await callDisplayName(db, call.customerId)
      : undefined;
    return Response.json({ call: call && callerName ? { ...call, callerName } : call }, {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function POST(request: Request) {
  try {
    const actor = await requireCallAccount(request);
    const body = callRequest.safeParse(await request.json().catch(() => null));
    const key = idempotencyKey.safeParse(request.headers.get("Idempotency-Key"));
    if (!body.success || !key.success) {
      return apiError(400, "INVALID_CALL_REQUEST", "Provide call details and an Idempotency-Key");
    }
    if (process.env.NODE_ENV === "production") {
      return apiError(503, "RTC_BILLING_UNAVAILABLE", "Paid calls are currently unavailable.");
    }
    const { call, created } = await requestCall(getDatabase(), actor, body.data, key.data);
    if (created) after(async () => {
      try {
        const db = getDatabase();
        const callerName = await callDisplayName(db, call.customerId);
        await deliverNotification(db, call.hostId, [], "incoming_call", {
          callId: call.id,
          service: call.service,
          expiresAt: call.ringingExpiresAt.toISOString(),
          expiresAtMs: String(call.ringingExpiresAt.getTime()),
          ...(callerName ? { callerName } : {}),
        });
      } catch (error) {
        console.error("Incoming call push failed", error instanceof Error ? error.name : "UnknownError");
      }
    });
    return Response.json(call, { status: created ? 201 : 200 });
  } catch (error) {
    return respondToApiError(error);
  }
}
