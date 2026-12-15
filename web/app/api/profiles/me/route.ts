import { randomUUID } from "node:crypto";
import type { ClientSession, Db } from "mongodb";
import { z } from "zod";
import { authenticate } from "../../../../src/server/modules/auth/identity";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const headers = { "Cache-Control": "no-store" };
const location = z.strictObject({ state: z.string().trim().min(1).max(100), district: z.string().trim().min(1).max(100) });
const profilePatch = z.strictObject({
  displayName: z.string().trim().min(1).max(80).optional(),
  bio: z.string().trim().max(500).optional(),
  location: location.nullable().optional(),
  languageIds: z.array(z.string().min(1).max(128)).max(10)
    .refine((ids) => new Set(ids).size === ids.length).optional(),
}).refine((fields) => Object.keys(fields).length > 0);

async function profileAccount(request: Request) {
  const account = await authenticate(request);
  if (!account || (account.role !== "customer" && account.role !== "host")) {
    throw new HttpError(403, "PROFILE_FORBIDDEN", "A linked customer or host account is required");
  }
  return {
    userId: account.id,
    host: account.role === "host",
    collection: account.role === "host" ? "host_profiles" : "customer_profiles",
    userFilter: { id: account.id, role: account.role, isDummy: false, accountStatus: { $in: ["active", "pending"] } },
  };
}

type ProfileAccount = Awaited<ReturnType<typeof profileAccount>>;
type Profile = { languageIds: string[]; bio?: string; location?: z.infer<typeof location> };

async function readProfile(db: Db, account: ProfileAccount, session?: ClientSession) {
  const user = await db.collection<{ displayName: string }>("users").findOne(account.userFilter, {
    session, projection: { displayName: 1 },
  });
  if (!user) throw new HttpError(403, "PROFILE_FORBIDDEN", "This account cannot access a profile");
  const profile = await db.collection<Profile>(account.collection).findOne({ userId: account.userId }, {
    session, projection: { languageIds: 1, bio: 1, location: 1 },
  });
  return {
    userId: account.userId, displayName: user.displayName,
    languageIds: profile?.languageIds ?? [], bio: profile?.bio ?? "", location: profile?.location ?? null,
  };
}

export async function GET(request: Request) {
  try {
    const account = await profileAccount(request);
    const db = getDatabase();
    const [profile, languages] = await Promise.all([
      readProfile(db, account),
      db.collection("languages").find({ enabled: true }, { projection: { _id: 0, id: 1, label: 1 } })
        .sort({ label: 1, id: 1 }).toArray(),
    ]);
    return Response.json({ ...profile, languages }, { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function PATCH(request: Request) {
  try {
    const account = await profileAccount(request);
    const parsed = profilePatch.safeParse(await request.json().catch(() => null));
    if (!parsed.success) throw new HttpError(400, "INVALID_PROFILE", "Check the profile fields and try again");
    const changes = parsed.data;
    const db = getDatabase();
    const profile = await db.client.withSession((session) => session.withTransaction(async () => {
      const current = await readProfile(db, account, session);
      const bio = changes.bio ?? current.bio;
      if (account.host && !bio) throw new HttpError(400, "HOST_BIO_REQUIRED", "Enter a bio for your host profile");
      const newLanguages = changes.languageIds?.filter((id) => !current.languageIds.includes(id)) ?? [];
      if (newLanguages.length && await db.collection("languages").countDocuments({
        id: { $in: newLanguages }, enabled: true,
      }, { session }) !== newLanguages.length) {
        throw new HttpError(400, "INVALID_LANGUAGES", "Select languages from the current language list");
      }

      const now = new Date();
      // Update the account in the same transaction so suspension and role changes cannot race the profile write.
      const updated = await db.collection("users").updateOne(account.userFilter, {
        $set: { displayName: changes.displayName ?? current.displayName, updatedAt: now },
      }, { session });
      if (!updated.matchedCount) throw new HttpError(403, "PROFILE_FORBIDDEN", "This account cannot access a profile");

      const nextLocation = changes.location === undefined ? current.location : changes.location;
      await db.collection(account.collection).updateOne({ userId: account.userId }, {
        $set: {
          languageIds: changes.languageIds ?? current.languageIds, updatedAt: now,
          ...(bio ? { bio } : {}), ...(nextLocation ? { location: nextLocation } : {}),
        },
        $unset: { ...(!bio ? { bio: "" } : {}), ...(!nextLocation ? { location: "" } : {}) },
        $setOnInsert: {
          id: randomUUID(), createdAt: now, userId: account.userId,
          ...(account.host ? { categoryIds: [], approvalStatus: "pending", ratingCount: 0, ratingSum: 0, featured: false } : {}),
        },
      }, { session, upsert: true });
      return readProfile(db, account, session);
    }));
    return Response.json(profile, { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}
