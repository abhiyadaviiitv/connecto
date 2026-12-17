import { after } from "next/server";
import { deliverNotification } from "../../../../../src/server/modules/notifications/delivery";
import { requireCallAccount } from "../../../../../src/server/modules/auth/identity";
import { imageLimit, readMessageImage, readMessages, sendMessage } from "../../../../../src/server/modules/chat/messages";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../../src/server/shared/http-error";

export const runtime = "nodejs";
type Context = { params: Promise<{ conversationId: string }> };
const headers = { "Cache-Control": "no-store" };
const bodyLimit = Math.ceil(imageLimit / 3) * 4 + 4096;

async function readBoundedJson(request: Request) {
  const reader = request.body?.getReader();
  if (!reader) throw new HttpError(400, "INVALID_CHAT_MESSAGE", "Provide a chat message");
  const chunks: Uint8Array[] = [];
  let bytes = 0;
  try {
    for (;;) {
      const chunk = await reader.read();
      if (chunk.done) break;
      bytes += chunk.value.length;
      if (bytes > bodyLimit) {
        await reader.cancel();
        throw new HttpError(413, "CHAT_MESSAGE_TOO_LARGE", "The chat attachment is too large");
      }
      chunks.push(chunk.value);
    }
  } finally {
    reader.releaseLock();
  }
  try {
    return JSON.parse(Buffer.concat(chunks).toString("utf8")) as unknown;
  } catch {
    throw new HttpError(400, "INVALID_CHAT_MESSAGE", "Provide a valid chat message");
  }
}

export async function GET(request: Request, { params }: Context) {
  try {
    const actor = await requireCallAccount(request, false);
    const { conversationId } = await params;
    const query = new URL(request.url).searchParams;
    const image = query.get("image");
    if (image) {
      const bytes = await readMessageImage(getDatabase(), actor, conversationId, image);
      return new Response(bytes, { headers: { ...headers, "Content-Type": "image/jpeg", "X-Content-Type-Options": "nosniff" } });
    }
    const cursor = query.get("before");
    const before = cursor === null ? undefined : Number(cursor);
    if (before !== undefined && (!Number.isSafeInteger(before) || before < 1)) {
      throw new HttpError(400, "INVALID_CHAT_CURSOR", "Invalid chat history cursor");
    }
    return Response.json(await readMessages(getDatabase(), actor, conversationId, before), { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function POST(request: Request, { params }: Context) {
  try {
    const actor = await requireCallAccount(request, false);
    const { conversationId } = await params;
    const db = getDatabase();
    const data = await sendMessage(db, actor, conversationId, await readBoundedJson(request), recipientId => {
      after(async () => {
        try {
          await deliverNotification(db, recipientId, [], "new_message", { conversationId });
        } catch (error) {
          console.error("Chat push failed", error instanceof Error ? error.name : "UnknownError");
        }
      });
    });
    return Response.json(data, { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}
