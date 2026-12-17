import { randomUUID } from "node:crypto";
import { MongoServerError, type Db } from "mongodb";
import { z } from "zod";
import { hasInteractionAgeEligibility, type Account } from "../auth/identity";
import { HttpError } from "../../shared/http-error";

const identifier = z.string().min(1).max(128);
export const conversationRequest = z.object({ hostId: identifier, brandId: identifier }).strict();
type Conversation = {
  id: string;
  brandId: string;
  customerId: string;
  hostId: string;
  createdAt: Date;
  endedAt?: Date;
  endedBy?: string;
};

const unavailable = () => new HttpError(404, "CONVERSATION_NOT_FOUND", "Conversation unavailable");

async function checkParticipants(db: Db, { brandId, customerId, hostId }: Omit<Conversation, "id" | "createdAt">) {
  const users = db.collection("users");
  const eligible = { brandIds: brandId, accountStatus: "active", isDummy: false } as const;
  const [brand, customer, host, profile, block] = await Promise.all([
    db.collection("brands").findOne({ id: brandId, enabled: true }),
    db.collection<Account>("users").findOne({ ...eligible, id: customerId, role: "customer" }),
    users.findOne({ ...eligible, id: hostId, role: "host", ageVerified: true }),
    db.collection("host_profiles").findOne({ userId: hostId, approvalStatus: "approved" }),
    db.collection("blocks").findOne({ $or: [
      { blockerId: customerId, blockedId: hostId },
      { blockerId: hostId, blockedId: customerId },
    ] }),
  ]);
  if (!brand || !customer || !host || !profile || block || !await hasInteractionAgeEligibility(db, customer)) {
    throw unavailable();
  }
  return { displayName: host.displayName, brandIds: host.brandIds as string[] };
}

function profileName(value: unknown) {
  return typeof value === "string" && value.trim() ? value.trim() : "Connecto member";
}

function summarize({ id, brandId, customerId, hostId, createdAt, endedAt, endedBy }: Conversation) {
  return { id, brandId, customerId, hostId, createdAt, endedAt, endedBy };
}

export async function openConversation(db: Db, actor: Account, request: z.infer<typeof conversationRequest>) {
  if (actor.role !== "customer" || !actor.brandIds.includes(request.brandId)) {
    throw new HttpError(403, "CHAT_FORBIDDEN", "Only an eligible customer can open a conversation");
  }
  const pair = { ...request, customerId: actor.id };
  const host = await checkParticipants(db, pair);
  const peerDisplayName = profileName(host.displayName);
  const conversations = db.collection<Conversation>("conversations");
  const sharedBrands = await db.collection("brands").distinct<string>("id", {
    id: { $in: actor.brandIds.filter(id => host.brandIds.includes(id)) }, enabled: true,
  });
  const participants = { customerId: actor.id, hostId: request.hostId };
  const prior = await conversations.findOne(
    { ...participants, brandId: { $in: sharedBrands } },
    { sort: { endedAt: 1, createdAt: 1, id: 1 } },
  );
  if (prior) return { conversation: { ...summarize(prior), peerDisplayName }, created: false };

  const brandId = sharedBrands.sort()[0];
  if (!brandId) throw unavailable();
  const storedPair = { ...participants, brandId };
  const record = { ...storedPair, id: randomUUID(), createdAt: new Date() };
  try {
    const result = await conversations.updateOne(storedPair, { $setOnInsert: record }, { upsert: true });
    if (result.upsertedCount === 1) return { conversation: { ...summarize(record), peerDisplayName }, created: true };
  } catch (error) {
    if (!(error instanceof MongoServerError) || error.code !== 11000) throw error;
  }
  const existing = await conversations.findOne(storedPair);
  if (!existing) throw unavailable();
  return { conversation: { ...summarize(existing), peerDisplayName }, created: false };
}

export async function getConversation(db: Db, actor: Account, id: string) {
  if (actor.role !== "customer" && actor.role !== "host") throw unavailable();
  const row = await db.collection<Conversation>("conversations").findOne({
    id, brandId: { $in: actor.brandIds },
    ...(actor.role === "customer" ? { customerId: actor.id } : { hostId: actor.id }),
  });
  if (!row) throw unavailable();
  await checkParticipants(db, row);
  return summarize(row);
}

export async function listConversations(db: Db, actor: Account) {
  if (actor.role !== "customer" && actor.role !== "host") return [];
  const rows = await db.collection<Conversation>("conversations").find({
    brandId: { $in: actor.brandIds },
    ...(actor.role === "customer" ? { customerId: actor.id } : { hostId: actor.id }),
  }).sort({ createdAt: -1 }).limit(50).toArray();
  if (rows.length === 0) return [];
  const peerIds = [...new Set(rows.map((row) => actor.role === "host" ? row.customerId : row.hostId))];
  const profiles = await db.collection<{ id: string; displayName?: string; brandIds: string[] }>("users")
    .find({ id: { $in: peerIds } }, { projection: { _id: 0, id: 1, displayName: 1, brandIds: 1 } })
    .toArray();
  const profilesById = new Map(profiles.map((profile) => [profile.id, profile]));
  return rows.map((row) => {
    const profile = profilesById.get(actor.role === "host" ? row.customerId : row.hostId);
    const name = profile?.brandIds?.includes(row.brandId) ? profile.displayName : undefined;
    return { ...summarize(row), peerDisplayName: profileName(name) };
  });
}

export async function getActiveConversation(db: Db, actor: Account, id: string) {
  const conversation = await getConversation(db, actor, id);
  if (conversation.endedAt) {
    throw new HttpError(409, "CONVERSATION_ENDED", "This conversation has ended");
  }
  return conversation;
}

export async function endConversation(db: Db, actor: Account, id: string) {
  const conversation = await getConversation(db, actor, id);
  if (conversation.endedAt) return conversation;

  const conversations = db.collection<Conversation>("conversations");
  const ended = await conversations.findOneAndUpdate(
    { id, brandId: conversation.brandId, customerId: conversation.customerId,
      hostId: conversation.hostId, endedAt: { $exists: false } },
    { $set: { endedAt: new Date(), endedBy: actor.id } },
    { returnDocument: "after" },
  );
  return ended ? summarize(ended) : getConversation(db, actor, id);
}
