import { randomUUID } from "node:crypto";
import { MongoServerError, type ClientSession, type Db } from "mongodb";
import { z } from "zod";
import { authenticate, type Account } from "../auth/identity";
import { HttpError } from "../../shared/http-error";

export const hostPresenceWindowMs = 120_000;
export const availabilityPatch = z.strictObject({
  online: z.boolean().optional(),
  chatEnabled: z.boolean().optional(),
  audioEnabled: z.boolean().optional(),
  videoEnabled: z.boolean().optional(),
}).refine((value) => Object.keys(value).length > 0);

type Preferences = Required<z.infer<typeof availabilityPatch>>;
type Presence = Preferences & { lastSeenAt: Date };
const defaults: Preferences = { online: false, chatEnabled: false, audioEnabled: false, videoEnabled: false };

export async function requireAvailabilityHost(request: Request) {
  const account = await authenticate(request);
  if (!account || account.role !== "host" || account.accountStatus !== "active") {
    throw new HttpError(403, "HOST_AVAILABILITY_FORBIDDEN", "An active host account is required");
  }
  return account;
}

async function eligibleHost(db: Db, account: Account, session?: ClientSession) {
  const user = await db.collection<{ ageVerified: boolean }>("users").findOne({
    id: account.id, role: "host", accountStatus: "active", isDummy: false,
  }, { session, projection: { ageVerified: 1 } });
  const approved = user && await db.collection("host_profiles").findOne({
    userId: account.id, approvalStatus: "approved",
  }, { session, projection: { _id: 1 } });
  if (!user || !approved) {
    throw new HttpError(403, "HOST_AVAILABILITY_FORBIDDEN", "An approved host profile is required");
  }
  return user.ageVerified;
}

async function availabilityState(db: Db, hostId: string, canGoOnline: boolean, now: Date, session?: ClientSession) {
  const presence = await db.collection<Presence>("host_availability").findOne({ hostId }, { session });
  const { online, chatEnabled, audioEnabled, videoEnabled } = presence ?? defaults;
  const present = canGoOnline && online && !!presence && presence.lastSeenAt.getTime() >= now.getTime() - hostPresenceWindowMs;
  const reserved = present && await db.collection("host_reservations").findOne({ hostId, expiresAt: { $gt: now } }, { session, projection: { _id: 1 } });
  const status = !present ? "offline" : reserved ? "busy" : chatEnabled || audioEnabled || videoEnabled ? "available" : "online";
  return { online, chatEnabled, audioEnabled, videoEnabled, canGoOnline, status };
}

export async function readHostAvailability(db: Db, account: Account) {
  return availabilityState(db, account.id, await eligibleHost(db, account), new Date());
}

export async function updateHostAvailability(db: Db, account: Account, changes: z.infer<typeof availabilityPatch>) {
  const write = () => db.client.withSession((session) => session.withTransaction(async () => {
    const canGoOnline = await eligibleHost(db, account, session);
    if (changes.online === true && !canGoOnline) {
      throw new HttpError(403, "HOST_AGE_VERIFICATION_REQUIRED", "Complete age verification before going online");
    }
    const now = new Date();
    const collection = db.collection<Presence>("host_availability");
    const existing = await collection.findOne({ hostId: account.id }, { session });
    if (existing) {
      await collection.updateOne({ _id: existing._id }, { $set: {
        ...changes, updatedAt: now, ...(changes.online !== undefined ? { lastSeenAt: now } : {}),
      } }, { session });
    } else {
      // A first preference save starts offline unless the host explicitly goes online.
      await db.collection("host_availability").insertOne({
        id: randomUUID(), hostId: account.id, ...defaults, ...changes, createdAt: now, lastSeenAt: now,
      }, { session });
    }
    return availabilityState(db, account.id, canGoOnline, now, session);
  }));
  try {
    return await write();
  } catch (error) {
    // Another device can insert the first settings row between our read and insert.
    if (error instanceof MongoServerError && error.code === 11000 && error.keyPattern?.hostId) return write();
    throw error;
  }
}

export async function refreshHostPresence(db: Db, account: Account) {
  const canGoOnline = await eligibleHost(db, account);
  const now = new Date();
  if (canGoOnline) {
    await db.collection("host_availability").updateOne({ hostId: account.id, online: true }, { $max: { lastSeenAt: now } });
  }
  return availabilityState(db, account.id, canGoOnline, now);
}
