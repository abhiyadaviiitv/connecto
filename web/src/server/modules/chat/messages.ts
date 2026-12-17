import { createHash, randomUUID } from "node:crypto";
import { Binary, type Db } from "mongodb";
import sharp from "sharp";
import { z } from "zod";
import type { Account } from "../auth/identity";
import { HttpError } from "../../shared/http-error";
import { getActiveConversation, getConversation } from "./conversations";

export const imageLimit = 2 * 1024 * 1024;
const pageSize = 30;
const inputSchema = z.discriminatedUnion("type", [
  z.strictObject({ type: z.literal("text"), clientMessageId: z.uuid(), text: z.string().trim().min(1).max(1000) }),
  z.strictObject({ type: z.literal("image"), clientMessageId: z.uuid(), image: z.base64().max(Math.ceil(imageLimit / 3) * 4) }),
]);

type Message = {
  id: string; conversationId: string; sessionId: string; senderId: string;
  clientMessageId: string; type: "text" | "image"; text?: string; imageBytes?: Binary;
  payloadHash: string; sequence: number; createdAt: Date; deliveryStatus: "sent";
};

const messageFields = { _id: 0, id: 1, senderId: 1, clientMessageId: 1, type: 1, text: 1, sequence: 1, createdAt: 1 };
const ended = () => new HttpError(409, "CONVERSATION_ENDED", "This conversation has ended");

function present(message: Message, actor: Account) {
  const { id, type, text, sequence, createdAt } = message;
  const mine = message.senderId === actor.id;
  return { id, type, text, sequence, createdAt, mine, ...(mine ? { clientMessageId: message.clientMessageId } : {}) };
}

async function prepareImage(data: string) {
  const bytes = Buffer.from(data, "base64");
  if (!bytes.length || bytes.length > imageLimit) {
    throw new HttpError(413, "IMAGE_TOO_LARGE", "Choose an image smaller than 2 MB");
  }
  try {
    const image = sharp(bytes, { limitInputPixels: 16_000_000 });
    const metadata = await image.metadata();
    if (!["jpeg", "png", "webp"].includes(metadata.format) || (metadata.pages ?? 1) > 1) {
      throw new Error("Unsupported format");
    }
    const result = await image.autoOrient().resize(1600, 1600, { fit: "inside", withoutEnlargement: true }).jpeg({ quality: 80 }).toBuffer();
    if (result.length > imageLimit) throw new Error("Image exceeds limit after encoding");
    return new Binary(result);
  } catch {
    throw new HttpError(415, "INVALID_CHAT_IMAGE", "Choose a valid JPEG, PNG, or WebP image");
  }
}

export async function sendMessage(db: Db, actor: Account, conversationId: string, value: unknown, onCreated?: (recipientId: string) => void) {
  const conversation = await getActiveConversation(db, actor, conversationId);
  const input = inputSchema.safeParse(value);
  if (!input.success) throw new HttpError(400, "INVALID_CHAT_MESSAGE", "Provide a valid text message or image");
  const data = input.data;
  const content = data.type === "text" ? data.text : data.image;
  const payloadHash = createHash("sha256").update(data.type).update(":").update(content).digest("hex");
  const imageBytes = data.type === "image" ? await prepareImage(data.image) : undefined;
  const messages = db.collection<Message>("messages");
  const result = await db.client.withSession((session) => session.withTransaction(async () => {
    const existing = await messages.findOne({ senderId: actor.id, clientMessageId: data.clientMessageId }, { session });
    if (existing) {
      if (existing.conversationId !== conversationId || existing.payloadHash !== payloadHash) {
        throw new HttpError(409, "MESSAGE_ID_CONFLICT", "This message ID was already used");
      }
      return { message: present(existing, actor), created: false };
    }
    // Writing the same document that endConversation updates orders sends against closure.
    const sequence = await db.collection<{ id: string; messageSequence: number }>("conversations").findOneAndUpdate(
      { id: conversation.id, endedAt: { $exists: false } },
      { $inc: { messageSequence: 1 } },
      { returnDocument: "after", projection: { messageSequence: 1 }, session },
    );
    if (!sequence) throw ended();
    const message: Message = {
      id: randomUUID(), conversationId, sessionId: conversationId, senderId: actor.id,
      clientMessageId: data.clientMessageId, type: data.type, payloadHash,
      sequence: sequence.messageSequence, createdAt: new Date(), deliveryStatus: "sent",
      ...(data.type === "text" ? { text: data.text } : { imageBytes }),
    };
    await messages.insertOne(message, { session });
    return { message: present(message, actor), created: true };
  }));
  if (result.created) onCreated?.(actor.id === conversation.customerId ? conversation.hostId : conversation.customerId);
  return result.message;
}

export async function readMessages(db: Db, actor: Account, id: string, before?: number) {
  const conversation = await getConversation(db, actor, id);
  const rows = await db.collection<Message>("messages").find({
    conversationId: id, sequence: before === undefined ? { $exists: true } : { $lt: before },
  }, { projection: messageFields }).sort({ sequence: -1 }).limit(pageSize + 1).toArray();
  const page = rows.slice(0, pageSize);
  return {
    endedAt: conversation.endedAt ?? null,
    nextBefore: rows.length > pageSize ? page.at(-1)?.sequence : null,
    messages: page.map((row) => present(row, actor)),
  };
}

export async function readMessageImage(db: Db, actor: Account, id: string, messageId: string) {
  await getConversation(db, actor, id);
  const message = await db.collection<Message>("messages").findOne(
    { conversationId: id, id: messageId, type: "image" }, { projection: { imageBytes: 1 } },
  );
  if (!message?.imageBytes) throw new HttpError(404, "CHAT_IMAGE_NOT_FOUND", "Image unavailable");
  return Uint8Array.from(message.imageBytes.value());
}
