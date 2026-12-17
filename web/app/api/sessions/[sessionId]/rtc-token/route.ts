import { requireCallAccount } from "../../../../../src/server/modules/auth/identity";
import { getRtcRoomAccess } from "../../../../../src/server/modules/sessions/calls";
import { issueRtcToken } from "../../../../../src/server/modules/sessions/rtc";
import { getDatabase } from "../../../../../src/server/shared/db";
import { respondToApiError } from "../../../../../src/server/shared/http-error";

export const runtime = "nodejs";

type Context = { params: Promise<{ sessionId: string }> };

export async function POST(request: Request, { params }: Context) {
  try {
    const actor = await requireCallAccount(request, false);
    const { sessionId } = await params;
    const access = await getRtcRoomAccess(getDatabase(), actor, sessionId);
    return Response.json(issueRtcToken(access), {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
