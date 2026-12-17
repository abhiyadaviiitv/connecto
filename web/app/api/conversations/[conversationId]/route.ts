import { requireCallAccount } from "../../../../src/server/modules/auth/identity";
import { endConversation, getConversation } from "../../../../src/server/modules/chat/conversations";
import { apiError } from "../../../../src/server/shared/api-error";
import { getDatabase } from "../../../../src/server/shared/db";
import { respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

type Context = { params: Promise<{ conversationId: string }> };
const headers = { "Cache-Control": "no-store" };

export async function GET(request: Request, { params }: Context) {
  try {
    const actor = await requireCallAccount(request, false);
    const { conversationId } = await params;
    const data = await getConversation(getDatabase(), actor, conversationId);
    return Response.json(data, { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function PATCH(request: Request, { params }: Context) {
  try {
    const actor = await requireCallAccount(request, false);
    const body: unknown = await request.json().catch(() => null);
    if (!body || typeof body !== "object" || !("action" in body) || body.action !== "end") {
      return apiError(400, "INVALID_CHAT_ACTION", "Provide a valid chat action");
    }
    const { conversationId } = await params;
    const data = await endConversation(getDatabase(), actor, conversationId);
    return Response.json(data, { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}
