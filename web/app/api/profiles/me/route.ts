import { createHash, randomUUID } from "node:crypto";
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
  categoryIds: z.array(z.string().min(1).max(128)).max(10).refine(ids => new Set(ids).size === ids.length).optional(),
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
type Profile = { categoryIds?: string[]; approvalStatus?: string; languageIds: string[]; bio?: string; location?: z.infer<typeof location> };

async function readProfile(db: Db, account: ProfileAccount, session?: ClientSession) {
  const user = await db.collection<{ displayName: string; avatarUrl?: string; createdAt?: Date }>("users").findOne(account.userFilter, {
    session, projection: { displayName: 1, avatarUrl: 1, createdAt: 1 },
  });
  if (!user) throw new HttpError(403, "PROFILE_FORBIDDEN", "This account cannot access a profile");
  const profile = await db.collection<Profile>(account.collection).findOne({ userId: account.userId }, {
    session, projection: { languageIds: 1, bio: 1, location: 1, approvalStatus: 1, categoryIds: 1 },
  });
  return {
    userId: account.userId, displayName: user.displayName,
    avatarUrl: user.avatarUrl ?? null, memberSince: user.createdAt ?? null,
    ...(account.host ? { approvalStatus: profile?.approvalStatus ?? null } : {}),
    categoryIds: profile?.categoryIds ?? [],
    languageIds: profile?.languageIds ?? [], bio: profile?.bio ?? "", location: profile?.location ?? null,
  };
}

export async function GET(request: Request) {
  try {
    const account = await profileAccount(request);
    const db = getDatabase();
    const includeInterests = new URL(request.url).searchParams.get("includeInterests") === "true";
    const [profile, languages, categories] = await Promise.all([
      readProfile(db, account),
      db.collection("languages").find({ enabled: true }, { projection: { _id: 0, id: 1, label: 1 } })
        .sort({ label: 1, id: 1 }).toArray(),
      includeInterests ? db.collection("categories").find({ enabled: true }, { projection: { _id: 0, id: 1, label: 1 } }).sort({ label: 1, id: 1 }).toArray() : [],
    ]);
    const { categoryIds, ...basic } = profile;
    return Response.json({ ...basic, languages, ...(includeInterests ? { categoryIds, categories } : {}) }, { headers });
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

      if (changes.categoryIds?.length && await db.collection("categories").countDocuments({
        id: { $in: changes.categoryIds }, enabled: true,
      }, { session }) !== changes.categoryIds.length) {
        throw new HttpError(400, "INVALID_INTERESTS", "Select interests from the current list");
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
          ...(changes.categoryIds ? { categoryIds: changes.categoryIds } : {}),
          ...(bio ? { bio } : {}), ...(nextLocation ? { location: nextLocation } : {}),
        },
        $unset: { ...(!bio ? { bio: "" } : {}), ...(!nextLocation ? { location: "" } : {}) },
        $setOnInsert: {
          id: randomUUID(), createdAt: now, userId: account.userId,
          ...(account.host ? { ...(!changes.categoryIds ? { categoryIds: [] } : {}), approvalStatus: "pending", ratingCount: 0, ratingSum: 0, featured: false } : {}),
        },
      }, { session, upsert: true });
      return readProfile(db, account, session);
    }));
    const { categoryIds, ...basic } = profile;
    return Response.json({ ...basic, ...(changes.categoryIds ? { categoryIds } : {}) }, { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}

const maxAvatarBytes = 5 * 1024 * 1024;

async function readAvatar(request: Request) {
  const reader = request.body?.getReader();
  if (!reader) throw new HttpError(400, "INVALID_AVATAR", "Choose a photo to upload");
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > maxAvatarBytes) {
        await reader.cancel();
        throw new HttpError(413, "AVATAR_TOO_LARGE", "Choose a photo smaller than 5 MB");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = Buffer.concat(chunks, size);
  const format = bytes.subarray(0, 3).equals(Buffer.from([0xff, 0xd8, 0xff])) ? "jpeg"
    : bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])) ? "png"
    : bytes.toString("ascii", 0, 4) === "RIFF" && bytes.toString("ascii", 8, 12) === "WEBP" ? "webp"
    : null;
  if (!format) throw new HttpError(400, "INVALID_AVATAR", "Choose a JPEG, PNG, or WebP photo");
  return new Blob([bytes], { type: `image/${format}` });
}

export async function POST(request: Request) {
  try {
    const account = await profileAccount(request);
    const db = getDatabase();
    await readProfile(db, account);
    const cloud = process.env.CLOUDINARY_CLOUD_NAME;
    const key = process.env.CLOUDINARY_API_KEY;
    const secret = process.env.CLOUDINARY_API_SECRET;
    if (!cloud || !/^[a-zA-Z0-9_-]+$/.test(cloud) || !key || !secret) {
      throw new HttpError(503, "AVATAR_UNAVAILABLE", "Photo uploads are currently unavailable");
    }
    const image = await readAvatar(request);
    const id = `connecto/${db.databaseName}/avatars/${randomUUID()}`;
    const timestamp = Math.floor(Date.now() / 1000).toString();
    const signature = createHash("sha256").update(`public_id=${id}&timestamp=${timestamp}${secret}`).digest("hex");
    const form = new FormData();
    form.set("file", image, "avatar");
    form.set("api_key", key);
    form.set("public_id", id);
    form.set("timestamp", timestamp);
    form.set("signature", signature);
    const response = await fetch(`https://api.cloudinary.com/v1_1/${cloud}/image/upload`, {
      method: "POST", body: form, signal: AbortSignal.timeout(20_000),
    }).catch(() => null);
    const uploaded = response?.ok ? await response.json().catch(() => null) : null;
    if (uploaded?.public_id !== id || !/^\d+$/.test(String(uploaded?.version))
        || !["jpg", "png", "webp"].includes(uploaded?.format)) {
      throw new HttpError(502, "AVATAR_UPLOAD_FAILED", "Could not upload that photo. Try another image");
    }
    const avatarUrl = `https://res.cloudinary.com/${cloud}/image/upload/c_fill,g_auto,w_256,h_256,q_auto/v${uploaded.version}/${id}.${uploaded.format}`;
    const updated = await db.collection("users").updateOne(account.userFilter, {
      $set: { avatarUrl, updatedAt: new Date() },
    });
    if (!updated.matchedCount) throw new HttpError(403, "PROFILE_FORBIDDEN", "This account cannot update a profile");
    return Response.json({ avatarUrl }, { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}
