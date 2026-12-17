import { authenticate } from "../../../src/server/modules/auth/identity";
import { applySafetyAction, safetyAction } from "../../../src/server/modules/moderation/safety";
import { getDatabase } from "../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request) {
  try {
    const actor = await authenticate(request);
    if (!actor) throw new HttpError(403, "SAFETY_FORBIDDEN", "An active mobile account is required");
    const input = safetyAction.safeParse(await request.json().catch(() => null));
    if (!input.success) throw new HttpError(400, "INVALID_SAFETY_ACTION", "Provide a valid target and report reason");
    await applySafetyAction(getDatabase(), actor, input.data);
    return new Response(null, { status: 204 });
  } catch (error) {
    if (!(error instanceof HttpError) || error.status >= 500) {
      const code = typeof error === "object" && error !== null && "code" in error ? error.code : undefined;
      console.error("Safety action failed", error instanceof Error ? error.name : "UnknownError", code);
    }
    return respondToApiError(error);
  }
}
