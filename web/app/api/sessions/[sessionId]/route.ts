import { z } from "zod";
import { requireCallAccount } from "../../../../src/server/modules/auth/identity";
import { callAction, getCall, updateCall } from "../../../../src/server/modules/sessions/calls";
import { apiError } from "../../../../src/server/shared/api-error";
import { getDatabase } from "../../../../src/server/shared/db";
import { respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

type Context = { params: Promise<{ sessionId: string }> };

export async function GET(request: Request, { params }: Context) {
  try {
    const actor = await requireCallAccount(request, false);
    const { sessionId } = await params;
    return Response.json(await getCall(getDatabase(), actor, sessionId), {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}

const actionBody = z.object({ action: callAction }).strict();

export async function PATCH(request: Request, { params }: Context) {
  try {
    const actor = await requireCallAccount(request, false);
    const { sessionId } = await params;
    const body = actionBody.safeParse(await request.json().catch(() => null));
    if (!body.success) return apiError(400, "INVALID_CALL_ACTION", "Provide a valid call action");
    return Response.json(await updateCall(getDatabase(), actor, sessionId, body.data.action));
  } catch (error) {
    return respondToApiError(error);
  }
}
