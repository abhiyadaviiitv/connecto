import { randomUUID } from "node:crypto";
import { MongoServerError, type ClientSession, type Db } from "mongodb";
import { z } from "zod";
import type { Account } from "../auth/identity";
import { HttpError } from "../../shared/http-error";

const identifier = z.string().min(1).max(128);
const service = z.enum(["audio", "video"]);
export const callRequest = z.object({
  hostId: identifier,
  brandId: identifier,
  service,
  rateVersion: z.number().int().positive(),
}).strict();
export const idempotencyKey = z.string().regex(/^[A-Za-z0-9._:-]{1,128}$/);
export const callAction = z.enum(["accept", "decline", "end"]);

type RequestCall = z.infer<typeof callRequest>;
type Action = z.infer<typeof callAction>;
type Status = "ringing" | "accepted" | "connected" | "completed" | "rejected" | "cancelled" | "missed" | "failed";
type Price = {
  amountPaise: number;
  currency: "INR";
  unit: "minute";
  rateVersion: number;
  hostShareBps: number;
  billingIncrementSeconds: number;
};
type Call = Omit<RequestCall, "rateVersion"> & {
  id: string;
  customerId: string;
  idempotencyKey: string;
  status: Status;
  ringingExpiresAt: Date;
  priceSnapshot: Price;
  chargedPaise: number;
  connectedSeconds: number;
  createdAt: Date;
  endedAt?: Date;
  connectedAt?: Date;
  rtcEndedAt?: Date;
  rtcPresence?: Record<string, { sequence: number; at: Date; joined: boolean }>;
  endReason?: string;
};
type Reservation = { id: string; hostId: string; customerId: string; sessionId: string; expiresAt: Date; createdAt: Date };

const ringingMs = 30_000;
const connectionWindowMs = 120_000;
const presenceWindowMs = 120_000;

function calls(db: Db) {
  return db.collection<Call>("interaction_sessions");
}

function reservations(db: Db) {
  return db.collection<Reservation>("host_reservations");
}

function asResponse(call: Call) {
  const { id, brandId, customerId, hostId, service, status, ringingExpiresAt, priceSnapshot, createdAt, endedAt, endReason } = call;
  return { id, brandId, customerId, hostId, service, status, ringingExpiresAt, priceSnapshot, createdAt, endedAt, endReason };
}

async function event(db: Db, session: ClientSession, call: Call, operationId: string, now: Date, actorId?: string) {
  await db.collection("session_events").insertOne({
    id: randomUUID(), sessionId: call.id, type: call.status, operationId,
    ...(actorId ? { actorId } : {}), occurredAt: now, createdAt: now,
  }, { session });
}

async function expire(db: Db, session: ClientSession, reservation: Reservation, now: Date) {
  if (reservation.expiresAt > now) return false;
  const status = await calls(db).findOne({ id: reservation.sessionId }, { session, projection: { status: 1 } });
  if (!status || (status.status !== "ringing" && status.status !== "accepted" && status.status !== "connected")) return false;
  const nextStatus = status.status === "ringing" ? "missed" : status.status === "connected" ? "completed" : "failed";
  const call = await calls(db).findOneAndUpdate(
    { id: reservation.sessionId, status: status.status },
    { $set: { status: nextStatus, endedAt: nextStatus === "completed" ? reservation.expiresAt : now, endReason: "timeout", updatedAt: now } },
    { session, returnDocument: "after" },
  );
  if (!call) return false;
  await reservations(db).deleteOne({ id: reservation.id }, { session });
  await event(db, session, call, "expire", now);
  return true;
}

export async function expireDueCalls(db: Db, now = new Date()) {
  const due = await reservations(db).find(
    { expiresAt: { $lte: now } },
    { sort: { expiresAt: 1 }, limit: 100 },
  ).toArray();
  let expired = 0;
  for (const { id } of due) {
    const didExpire = await db.client.withSession((session) => session.withTransaction(async () => {
      const current = await reservations(db).findOne({ id, expiresAt: { $lte: now } }, { session });
      return current ? expire(db, session, current, now) : false;
    }));
    if (didExpire) expired++;
  }
  return expired;
}

function replay(existing: Call, request: RequestCall) {
  if (
    existing.hostId !== request.hostId || existing.brandId !== request.brandId ||
    existing.service !== request.service || existing.priceSnapshot.rateVersion !== request.rateVersion
  ) {
    throw new HttpError(409, "IDEMPOTENCY_CONFLICT", "This key was used for a different call request");
  }
  return { call: asResponse(existing), created: false };
}

async function capturePrice(db: Db, session: ClientSession, request: RequestCall, now: Date): Promise<Price> {
  const { hostId, brandId, service } = request;
  const rate = await db.collection<Pick<Price, "amountPaise" | "rateVersion">>("service_rates")
    .findOne({ hostId, service, currency: "INR", unit: "minute", enabled: true }, { session });
  if (!rate || rate.rateVersion !== request.rateVersion) {
    throw new HttpError(409, "RATE_CHANGED", "Refresh the host rate before requesting a call");
  }
  const rule = await db.collection<{ billingIncrementSeconds: number; minPaise: number; maxPaise: number }>("rate_rules")
    .findOne({ brandId, service, unit: "minute" }, { session });
  const share = await db.collection<{ hostShareBps: number }>("revenue_share_rules")
    .findOne({ brandId, service, effectiveAt: { $lte: now } }, { session, sort: { effectiveAt: -1 } });
  if (!rule || !share || rate.amountPaise < rule.minPaise || rate.amountPaise > rule.maxPaise) {
    throw new HttpError(409, "RATE_UNAVAILABLE", "This rate is unavailable for the selected brand");
  }
  return {
    amountPaise: rate.amountPaise, rateVersion: rate.rateVersion,
    currency: "INR", unit: "minute",
    hostShareBps: share.hostShareBps, billingIncrementSeconds: rule.billingIncrementSeconds,
  };
}

export async function requestCall(db: Db, actor: Account, request: RequestCall, key: string) {
  if (actor.role !== "customer" || actor.id === request.hostId || !actor.brandIds.includes(request.brandId)) {
    throw new HttpError(403, "CALL_FORBIDDEN", "You cannot request this call");
  }
  const lookup = { customerId: actor.id, idempotencyKey: key };
  const { hostId, brandId, service } = request;
  try {
    return await db.client.withSession((session) => session.withTransaction(async () => {
      const now = new Date();
      const existing = await calls(db).findOne(lookup, { session });
      if (existing) return replay(existing, request);

      const host = await db.collection("users").findOne(
        { id: hostId, role: "host", accountStatus: "active", ageVerified: true, brandIds: brandId },
        { session },
      );
      const profile = await db.collection("host_profiles").findOne({ userId: hostId, approvalStatus: "approved" }, { session });
      const brand = await db.collection("brands").findOne({ id: brandId, enabled: true }, { session });
      const block = await db.collection("blocks").findOne({
        $or: [{ blockerId: actor.id, blockedId: hostId }, { blockerId: hostId, blockedId: actor.id }],
      }, { session });
      if (!host || !profile || !brand || block) {
        throw new HttpError(404, "HOST_NOT_FOUND", "Host not found");
      }
      const available = await db.collection("host_availability").findOne({
        hostId, online: true, [service === "audio" ? "audioEnabled" : "videoEnabled"]: true,
        lastSeenAt: { $gte: new Date(now.getTime() - presenceWindowMs) },
      }, { session });
      if (!available) throw new HttpError(409, "HOST_UNAVAILABLE", "The host is unavailable for this call");
      const priceSnapshot = await capturePrice(db, session, request, now);

      const stale = await reservations(db).find({
        $or: [{ hostId }, { customerId: actor.id }], expiresAt: { $lte: now },
      }, { session }).toArray();
      for (const reservation of stale) await expire(db, session, reservation, now);

      const call: Call = {
        ...lookup, id: randomUUID(), hostId, brandId, service, status: "ringing", priceSnapshot,
        chargedPaise: 0, connectedSeconds: 0, createdAt: now,
        ringingExpiresAt: new Date(now.getTime() + ringingMs),
      };
      await reservations(db).insertOne({
        id: call.id, customerId: actor.id, hostId, sessionId: call.id,
        createdAt: now, expiresAt: call.ringingExpiresAt,
      }, { session });
      await calls(db).insertOne(call, { session });
      await event(db, session, call, "request", now, actor.id);
      return { call: asResponse(call), created: true };
    }));
  } catch (error) {
    if (!(error instanceof MongoServerError) || error.code !== 11000) throw error;
    const existing = await calls(db).findOne(lookup);
    if (existing) return replay(existing, request);
    throw new HttpError(409, "CALL_BUSY", "The host or customer already has an active call");
  }
}

async function getParticipantCall(db: Db, session: ClientSession, actor: Account, callId: string, now: Date) {
  const filter = {
    id: callId, service: { $in: ["audio", "video"] as Array<Call["service"]> },
    brandId: { $in: actor.brandIds },
    ...(actor.role === "customer" ? { customerId: actor.id } : { hostId: actor.id }),
  };
  const call = await calls(db).findOne(filter, { session });
  if (!call || actor.role === "admin") throw new HttpError(404, "CALL_NOT_FOUND", "Call not found");
  const reservation = await reservations(db).findOne({ sessionId: callId }, { session });
  if (!reservation || reservation.expiresAt > now) return call;
  await expire(db, session, reservation, now);
  return await calls(db).findOne(filter, { session }) ?? call;
}

export async function getCall(db: Db, actor: Account, callId: string) {
  return db.client.withSession((session) => session.withTransaction(async () =>
    asResponse(await getParticipantCall(db, session, actor, callId, new Date())),
  ));
}

export async function getRtcRoomAccess(db: Db, actor: Account, callId: string) {
  const access = await db.client.withSession((session) => session.withTransaction(async () => {
    const now = new Date();
    const call = await getParticipantCall(db, session, actor, callId, now);
    if (call.status !== "accepted" && call.status !== "connected") return null;

    const reservation = await reservations(db).findOne({
      sessionId: call.id, hostId: call.hostId, customerId: call.customerId,
      expiresAt: { $gt: now },
    }, { session });
    if (!reservation) return null;

    const approvedHost = await db.collection("host_profiles").findOne(
      { userId: call.hostId, approvalStatus: "approved" }, { session, projection: { _id: 1 } },
    );
    if (!approvedHost) throw new HttpError(403, "CALL_FORBIDDEN", "Host approval is required");

    return {
      channel: `call_${call.id}`,
      uid: actor.role === "host" ? 102 : 101,
      deadline: reservation.expiresAt,
    };
  }));
  // Throw after the transaction so an expired call's state change is committed.
  if (!access) {
    throw new HttpError(409, "INVALID_CALL_STATE", "The call must be accepted and within its connection window");
  }
  return access;
}

export async function getActiveCall(db: Db, actor: Account) {
  return db.client.withSession((session) => session.withTransaction(async () => {
    const reservation = await reservations(db).findOne(
      actor.role === "host" ? { hostId: actor.id } : { customerId: actor.id },
      { session },
    );
    if (!reservation) return null;
    const call = await getParticipantCall(db, session, actor, reservation.sessionId, new Date());
    return call.status === "ringing" || call.status === "accepted" || call.status === "connected" ? asResponse(call) : null;
  }));
}

export async function updateCall(db: Db, actor: Account, callId: string, action: Action) {
  return db.client.withSession((session) => session.withTransaction(async () => {
    const now = new Date();
    const call = await getParticipantCall(db, session, actor, callId, now);
    if (action !== "end" && actor.role !== "host") {
      throw new HttpError(403, "CALL_FORBIDDEN", "Only the host can answer a call");
    }
    const previous = await db.collection("session_events").findOne(
      { sessionId: callId, operationId: action, actorId: actor.id }, { session },
    );
    if (previous || call.status === "missed" || call.status === "failed" || (action === "end" && call.status === "completed")) return asResponse(call);
    const canEnd = call.status === "connected" || call.status === "accepted" || (call.status === "ringing" && actor.role === "customer");
    if (action === "end" ? !canEnd : call.status !== "ringing") {
      throw new HttpError(409, "INVALID_CALL_STATE", "This action is unavailable in the current call state");
    }
    const status = action === "accept" ? "accepted" : action === "decline" ? "rejected" : call.status === "connected" ? "completed" : "cancelled";
    const terminalFields = status === "accepted" ? {} : { endedAt: now, endReason: action };
    const updated = await calls(db).findOneAndUpdate(
      { id: callId, status: call.status },
      { $set: { status, ...terminalFields, updatedAt: now } },
      { session, returnDocument: "after" },
    );
    if (!updated) throw new HttpError(409, "INVALID_CALL_STATE", "The call state changed");
    if (status === "accepted") {
      const result = await reservations(db).updateOne(
        { sessionId: callId }, { $set: { expiresAt: new Date(now.getTime() + connectionWindowMs) } }, { session },
      );
      if (!result.matchedCount) throw new HttpError(409, "INVALID_CALL_STATE", "The call reservation is unavailable");
    } else {
      await reservations(db).deleteOne({ sessionId: callId }, { session });
    }
    await event(db, session, updated, action, now, actor.id);
    return asResponse(updated);
  }));
}

export async function recordRtcPresence(
  db: Db, id: string, uid: 101 | 102, sequence: number, at: Date, joined: boolean,
) {
  return db.client.withSession((session) => session.withTransaction(async () => {
    const call = await calls(db).findOne({ id, status: { $in: ["accepted", "connected", "completed"] } }, { session });
    if (!call || at < call.createdAt || call.rtcEndedAt) return;
    if (call.status === "completed" && (joined || !call.connectedAt)) return;

    const prior = call.rtcPresence?.[uid];
    if (prior && prior.sequence >= sequence) return;
    const presence: NonNullable<Call["rtcPresence"]> = { ...call.rtcPresence, [uid]: { sequence, at, joined } };
    if (!joined && call.connectedAt) {
      const confirmedEnd = new Date(Math.min(at.getTime(), call.endedAt?.getTime() ?? at.getTime()));
      const bothLeft = presence[101]?.joined === false && presence[102]?.joined === false;
      await calls(db).updateOne({ id }, {
        $set: { status: "completed", endedAt: confirmedEnd, ...(bothLeft ? { rtcEndedAt: confirmedEnd } : {}), endReason: call.endReason ?? "rtc_left", rtcPresence: presence },
      }, { session });
      await reservations(db).deleteOne({ sessionId: id }, { session });
      return;
    }

    const customer = presence[101];
    const host = presence[102];
    if (call.status === "accepted" && customer?.joined && host?.joined) {
      const connectedAt = new Date(Math.max(customer.at.getTime(), host.at.getTime()));
      const reservation = await reservations(db).findOne({ sessionId: id, expiresAt: { $gt: connectedAt } }, { session });
      if (!reservation) return;
      const nextDueAt = new Date(connectedAt.getTime() + call.priceSnapshot.billingIncrementSeconds * 1000);
      await calls(db).updateOne({ id }, { $set: { status: "connected", rtcPresence: presence, connectedAt, nextDueAt } }, { session });
      return;
    }
    await calls(db).updateOne({ id }, { $set: { rtcPresence: presence } }, { session });
  }));
}
