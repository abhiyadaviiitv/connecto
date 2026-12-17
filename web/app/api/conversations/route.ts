import { requireCallAccount } from "../../../src/server/modules/auth/identity";
import { conversationRequest, listConversations, openConversation } from "../../../src/server/modules/chat/conversations";
import { apiError } from "../../../src/server/shared/api-error";
import { getDatabase } from "../../../src/server/shared/db";
import { respondToApiError } from "../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function GET(request: Request) {
  try {
    const actor = await requireCallAccount(request, false);
    const conversations = await listConversations(getDatabase(), actor);
    return Response.json({ conversations }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function POST(request: Request) {
  try {
    const actor = await requireCallAccount(request, false);
    const input = conversationRequest.safeParse(await request.json().catch(() => null));
    if (!input.success) return apiError(400, "INVALID_CONVERSATION", "Provide a host and brand");
    const { conversation, created } = await openConversation(getDatabase(), actor, input.data);
    return Response.json(conversation, {
      status: created ? 201 : 200,
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
