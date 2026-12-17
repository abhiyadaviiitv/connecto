import { requireCallAccount } from "../../../../../src/server/modules/auth/identity";
import { getActiveConversation } from "../../../../../src/server/modules/chat/conversations";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request, { params }: { params: Promise<{ conversationId: string }> }) {
  try {
    const actor = await requireCallAccount(request, false);
    const { conversationId } = await params;
    await getActiveConversation(getDatabase(), actor, conversationId);
    throw new HttpError(410, "CHAT_CLIENT_UPDATE_REQUIRED", "Update Connecto to use chat");
  } catch (error) {
    return respondToApiError(error);
  }
}
