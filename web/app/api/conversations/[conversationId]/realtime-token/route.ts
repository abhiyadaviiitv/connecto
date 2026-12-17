import { requireCallAccount } from "../../../../../src/server/modules/auth/identity";
import { getActiveConversation } from "../../../../../src/server/modules/chat/conversations";
import { issueConversationSubscription } from "../../../../../src/server/modules/chat/realtime";
import { getDatabase } from "../../../../../src/server/shared/db";
import { respondToApiError } from "../../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request, { params }: { params: Promise<{ conversationId: string }> }) {
  try {
    const actor = await requireCallAccount(request, false);
    const { conversationId } = await params;
    const conversation = await getActiveConversation(getDatabase(), actor, conversationId);
    return Response.json(issueConversationSubscription(conversation.id, actor.id), {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
