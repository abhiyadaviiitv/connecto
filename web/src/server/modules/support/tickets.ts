import { randomUUID } from "node:crypto";
import { Binary, MongoServerError, type Db, type Filter } from "mongodb";
import sharp from "sharp";
import { z } from "zod";
import { authenticate } from "../auth/identity";
import { staffPermissionsFor } from "../auth/staff-access";
import { recordAuditEvent } from "../../shared/audit";
import { HttpError } from "../../shared/http-error";

export const supportCategories = {
  recharge: "Recharge related issues",
  safety: "User report or block issues",
  cashback: "Missing cashback or discount",
  takedown: "Content takedown",
  other: "Other issues",
  grievance: "Grievance officer",
} as const;
export const supportStatuses = ["open", "in_progress", "waiting_for_customer", "resolved", "closed"] as const;
type Status = typeof supportStatuses[number];
type Category = keyof typeof supportCategories;
type Ticket = {
  id: string; userId: string; category?: Category; subject: string; description: string;
  status: Status | "processing"; createdAt: Date; updatedAt?: Date; priority?: "normal" | "high";
  assignedAdminId?: string; transactionId?: string; requestId?: string;
  sequence?: number; staffSequence?: number; customerReadSequence?: number; latestMessage?: string;
};
type Message = {
  id: string; ticketId: string; sequence: number; requestId?: string; createdAt: Date;
  author: "customer" | "support" | "internal"; text: string; image?: Binary;
};
const key = z.string().regex(/^[a-zA-Z0-9_-]{8,100}$/);
const ref = z.string().trim().min(1).max(128);
const text = z.string().trim().min(1).max(2000);
const photo = z.string().min(4).max(1_400_000).regex(/^[A-Za-z0-9+/]+={0,2}$/).optional();
const category = z.enum(Object.keys(supportCategories) as [Category, ...Category[]]);
const create = z.strictObject({
  requestId: key, category, subject: z.string().trim().min(3).max(120),
  description: z.string().trim().min(5).max(2000), transactionId: ref.optional(), image: photo,
});
const reply = z.strictObject({ requestId: key, text, image: photo });
const staff = z.strictObject({
  reply: text.optional(), note: text.optional(), status: z.enum(supportStatuses).optional(),
  assignToMe: z.literal(true).optional(), escalate: z.literal(true).optional(),
}).refine((input) => Object.keys(input).length > 0);
const cap = 24;
const tickets = (db: Db) => db.collection<Ticket>("support_tickets");
const messages = (db: Db) => db.collection<Message>("support_ticket_messages");
const missing = () => new HttpError(404, "TICKET_NOT_FOUND", "Support ticket not found.");
const invalid = () => new HttpError(400, "INVALID_SUPPORT_REQUEST", "Check the required fields and attachment.");

export async function requireSupportCustomer(request: Request) {
  const account = await authenticate(request);
  if (!account || account.role !== "customer" || account.accountStatus !== "active") {
    throw new HttpError(403, "SUPPORT_FORBIDDEN", "An active customer account is required.");
  }
  return account.id;
}

export async function supportJson(request: Request) {
  const reader = request.body?.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  if (!reader) throw invalid();
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > 1_420_000) {
      await reader.cancel();
      throw new HttpError(413, "SUPPORT_IMAGE_TOO_LARGE", "Select a smaller image.");
    }
    chunks.push(value);
  }
  try { return JSON.parse(Buffer.concat(chunks).toString("utf8")) as unknown; }
  catch { throw invalid(); }
}

async function imageBytes(encoded?: string) {
  if (!encoded) return undefined;
  try {
    const image = sharp(Buffer.from(encoded, "base64"), { limitInputPixels: 16_000_000 });
    const { format, pages } = await image.metadata();
    if (!format || !["png", "jpeg", "webp"].includes(format) || (pages ?? 1) > 1) throw invalid();
    return new Binary(await image.rotate().resize({
      width: 1440, height: 1440, fit: "inside", withoutEnlargement: true,
    }).jpeg({ quality: 78 }).toBuffer());
  } catch { throw new HttpError(400, "INVALID_SUPPORT_IMAGE", "Choose a JPEG, PNG, or WebP screenshot."); }
}

function summary(ticket: Ticket) {
  const status = ticket.status === "processing" ? "in_progress" : ticket.status;
  return {
    id: ticket.id, category: ticket.category ?? "other", subject: ticket.subject, status,
    createdAt: ticket.createdAt, updatedAt: ticket.updatedAt ?? ticket.createdAt,
    unread: (ticket.staffSequence ?? 0) > (ticket.customerReadSequence ?? 0),
    latestMessage: ticket.latestMessage ?? ticket.description,
  };
}

export async function findSupportTickets(db: Db, page: number, filter: Filter<Ticket>) {
  const rows = await tickets(db).find(filter, { projection: { _id: 0 } })
    .sort({ updatedAt: -1, createdAt: -1, id: 1 }).skip((page - 1) * cap).limit(cap + 1).toArray();
  return { rows: rows.slice(0, cap), nextPage: rows.length > cap && page < 1000 ? page + 1 : null };
}

export async function listCustomerTickets(db: Db, userId: string, page: number) {
  const result = await findSupportTickets(db, page, { userId });
  return { tickets: result.rows.map(summary), nextPage: result.nextPage };
}

export async function createTicket(db: Db, userId: string, input: unknown) {
  const parsed = create.safeParse(input);
  if (!parsed.success) throw invalid();
  const { image, requestId, ...data } = parsed.data;
  const selector = { userId, requestId };
  const replay = await tickets(db).findOne(selector);
  if (replay) return summary(replay);
  const screenshot = await imageBytes(image);
  const id = "CT-" + randomUUID().toUpperCase();
  try {
    return await db.client.withSession(session => session.withTransaction(async () => {
      const now = new Date();
      const user = await db.collection("users").findOneAndUpdate({
        id: userId, role: "customer", accountStatus: "active", isDummy: false,
      }, { $set: { updatedAt: now } }, { session, projection: { _id: 1 } });
      if (!user) throw new HttpError(403, "SUPPORT_FORBIDDEN", "An active customer account is required.");
      const existing = await tickets(db).findOne(selector, { session });
      if (existing) return summary(existing);
      const recent = await tickets(db).countDocuments({ userId, createdAt: { $gte: new Date(now.getTime() - 3_600_000) } }, { session, limit: 5 });
      if (recent >= 5) throw new HttpError(429, "SUPPORT_RATE_LIMIT", "You can submit up to five requests per hour.");
      if (data.transactionId && !await ownedSupportPayment(db, userId, data.transactionId, session)) {
        throw new HttpError(400, "INVALID_SUPPORT_TRANSACTION", "Use a recharge order ID from your account.");
      }
      const row: Ticket = { ...data, id, userId, requestId, status: "open",
        createdAt: now, updatedAt: now, sequence: 1, latestMessage: data.description,
        priority: data.category === "grievance" || data.category === "takedown" ? "high" : "normal" };
      await tickets(db).insertOne(row, { session });
      await messages(db).insertOne({ id: randomUUID(), ticketId: id, sequence: 1, author: "customer",
        text: data.description, createdAt: now, ...(screenshot ? { image: screenshot } : {}) }, { session });
      return summary(row);
    }));
  } catch (error) {
    if (error instanceof MongoServerError && error.code === 11000) {
      const existing = await tickets(db).findOne(selector);
      if (existing) return summary(existing);
    }
    throw error;
  }
}

export function ownedSupportPayment(db: Db, userId: string, id: string, session?: import("mongodb").ClientSession) {
  return db.collection("payment_orders").findOne({ id, userId }, {
    session, projection: { _id: 0, id: 1, amountPaise: 1, currency: 1, status: 1, createdAt: 1 },
  });
}

export async function supportThread(db: Db, id: string, userId?: string) {
  const ticket = await tickets(db).findOne({ id, ...(userId === undefined ? {} : { userId }) });
  if (!ticket) throw missing();
  const entries = await messages(db).aggregate([
    { $match: { ticketId: id, ...(userId === undefined ? {} : { author: { $ne: "internal" } }) } },
    { $sort: { sequence: 1 } },
    { $project: { _id: 0, id: 1, author: 1, text: 1, createdAt: 1, sequence: 1,
      attachment: { $eq: [{ $type: "$image" }, "binData"] } } },
  ]).toArray();
  const history = ticket.requestId ? entries : [
    { id: ticket.id + "-original", author: "customer", text: ticket.description,
      createdAt: ticket.createdAt, sequence: 0, attachment: false },
    ...entries,
  ];
  return { ticket: summary(ticket), entries: history, readThrough: ticket.staffSequence ?? 0,
    ...(userId === undefined ? { userId: ticket.userId, priority: ticket.priority ?? "normal",
      assignedAdminId: ticket.assignedAdminId, transactionId: ticket.transactionId } : {}) };
}

export async function markSupportRead(db: Db, userId: string, id: string, through: unknown) {
  const parsed = z.number().int().min(1).max(200).safeParse(through);
  if (!parsed.success) throw invalid();
  const found = await tickets(db).updateOne(
    { id, userId, staffSequence: { $gte: parsed.data } }, { $max: { customerReadSequence: parsed.data } },
  );
  if (!found.matchedCount) throw missing();
}

export async function replyToSupport(db: Db, userId: string, id: string, input: unknown) {
  const parsed = reply.safeParse(input);
  if (!parsed.success) throw invalid();
  const filter = { id, userId };
  if (!await tickets(db).findOne(filter, { projection: { _id: 1 } })) throw missing();
  const screenshot = await imageBytes(parsed.data.image);
  await db.client.withSession(session => session.withTransaction(async () => {
    const ticket = await tickets(db).findOne(filter, { session });
    if (!ticket) throw missing();
    const requestId = parsed.data.requestId;
    if (await messages(db).findOne({ ticketId: id, requestId }, { session })) return;
    if (ticket.status === "closed" || ticket.status === "resolved") {
      throw new HttpError(409, "TICKET_FINISHED", "This ticket is no longer accepting replies.");
    }
    const sequence = (ticket.sequence ?? 0) + 1;
    if (sequence > 200) throw new HttpError(409, "TICKET_FULL", "This ticket has reached its message limit.");
    const now = new Date();
    const body = parsed.data.text;
    await tickets(db).updateOne(filter, { $set: { sequence, updatedAt: now, latestMessage: body,
      ...(ticket.status === "waiting_for_customer" ? { status: "in_progress" as const } : {}) } }, { session });
    await messages(db).insertOne({ id: randomUUID(), ticketId: id, sequence, requestId,
      author: "customer", text: body, createdAt: now, ...(screenshot ? { image: screenshot } : {}) }, { session });
  }));
}

export async function updateSupportTicket(db: Db, adminId: string, id: string, input: unknown) {
  const parsed = staff.safeParse(input);
  if (!parsed.success) throw invalid();
  const { reply: response, note, status, assignToMe, escalate } = parsed.data;
  await db.client.withSession(session => session.withTransaction(async () => {
    const admin = await db.collection("users").findOne({ id: adminId, role: "admin", accountStatus: "active", isDummy: false }, { session });
    if (!admin || !(await staffPermissionsFor(db, adminId)).includes("support.manage")) {
      throw new HttpError(403, "SUPPORT_FORBIDDEN", "Staff support permission is required.");
    }
    const ticket = await tickets(db).findOne({ id }, { session });
    if (!ticket) throw missing();
    if (response && (status ?? ticket.status) === "closed") {
      throw new HttpError(409, "TICKET_FINISHED", "Reopen this ticket before sending a reply.");
    }
    const now = new Date();
    const added: Message[] = [];
    let sequence = ticket.sequence ?? 0;
    if (response) added.push({ id: randomUUID(), ticketId: id, sequence: ++sequence, author: "support", text: response, createdAt: now });
    if (note) added.push({ id: randomUUID(), ticketId: id, sequence: ++sequence, author: "internal", text: note, createdAt: now });
    if (sequence > 200) throw new HttpError(409, "TICKET_FULL", "This ticket has reached its message limit.");
    await tickets(db).updateOne({ id }, { $set: {
      sequence, updatedAt: now, ...(status ? { status } : {}),
      ...(assignToMe ? { assignedAdminId: adminId } : {}), ...(escalate ? { priority: "high" as const } : {}),
      ...(response ? { latestMessage: response, staffSequence: added[0].sequence } : {}),
    } }, { session });
    if (added.length) await messages(db).insertMany(added, { session });
    await recordAuditEvent(db, session, { actorId: adminId, action: "support_ticket_updated",
      targetType: "support_ticket", targetId: id, createdAt: now,
      metadata: { status: status ?? ticket.status, reply: !!response, note: !!note, assigned: !!assignToMe, escalated: !!escalate } });
  }));
}

export async function supportImage(db: Db, id: string, messageId: string, userId?: string) {
  if (!await tickets(db).findOne({ id, ...(userId === undefined ? {} : { userId }) })) throw missing();
  const message = await messages(db).findOne({ ticketId: id, id: messageId, author: { $ne: "internal" } }, { projection: { image: 1 } });
  if (!message?.image) throw missing();
  return new Response(new Uint8Array(message.image.buffer), { headers: {
    "Content-Type": "image/jpeg", "Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff",
  } });
}
