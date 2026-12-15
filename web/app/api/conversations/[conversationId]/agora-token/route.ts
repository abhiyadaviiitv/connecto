import { requireCallAccount } from "../../../../../src/server/modules/auth/identity";
import { issueAgoraChatCredentials } from "../../../../../src/server/modules/chat/agora";
import { getConversation } from "../../../../../src/server/modules/chat/conversations";
import { getDatabase } from "../../../../../src/server/shared/db";
import { respondToApiError } from "../../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request, { params }: { params: Promise<{ conversationId: string }> }) {
  try {
    const actor = await requireCallAccount(request);
    const { conversationId } = await params;
    const conversation = await getConversation(getDatabase(), actor, conversationId);
    const peerId = actor.id === conversation.customerId ? conversation.hostId : conversation.customerId;
    const credentials = await issueAgoraChatCredentials(conversation.brandId, actor.id, peerId);
    return Response.json(credentials, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
