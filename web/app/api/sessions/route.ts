import { requireCallAccount } from "../../../src/server/modules/auth/identity";
import { callRequest, getActiveCall, idempotencyKey, requestCall } from "../../../src/server/modules/sessions/calls";
import { apiError } from "../../../src/server/shared/api-error";
import { getDatabase } from "../../../src/server/shared/db";
import { respondToApiError } from "../../../src/server/shared/http-error";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  try {
    const actor = await requireCallAccount(request);
    return Response.json({ call: await getActiveCall(getDatabase(), actor) }, {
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
    const { call, created } = await requestCall(getDatabase(), actor, body.data, key.data);
    return Response.json(call, { status: created ? 201 : 200 });
  } catch (error) {
    return respondToApiError(error);
  }
}
