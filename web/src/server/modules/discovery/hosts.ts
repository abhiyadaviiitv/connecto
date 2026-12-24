import type { Db, Document } from "mongodb";
import { authenticate, type Account } from "../auth/identity";
import { hostPresenceWindowMs } from "../availability/host-availability";
import { HttpError } from "../../shared/http-error";

export type HostFilters = {
  page: number;
  name?: string;
  callsOnly?: boolean;
  favoritesOnly?: boolean;
  myInterests?: boolean;
  state?: string;
  district?: string;
  languageId?: string;
  languageIds?: string[];
  gender?: "woman" | "man" | "non_binary" | "self_describe";
  featuredOnly?: boolean;
  random?: boolean;
  categoryId?: string;
  minimumRating?: number;
  availableOnly?: boolean;
  service?: "chat" | "audio" | "video";
  unit?: "minute" | "message";
  minRatePaise?: number;
  maxRatePaise?: number;
};

type HostCard = {
  hostId: string; displayName: string; bio: string;
  location?: { state: string; district: string };
  languages: string[];
};
type HostListing = HostCard & {
  avatarUrl?: string; age: number | null; categories: string[]; featured: boolean;
  rating: number | null; ratingCount: number; status: "offline" | "busy" | "available" | "online";
  rates: { service: string; unit: string; amountPaise: number }[];
  availableServices: string[];
};
type HostDetails = HostCard & { avatarUrl?: string; age: number | null; categories: string[]; rating: number | null; ratingCount: number; brandIds: string[] };

const pageSize = 20;
const rating = { $cond: [{ $gt: ["$ratingCount", 0] }, { $divide: ["$ratingSum", "$ratingCount"] }, null] };
const cardFields = { _id: 0, hostId: "$userId", displayName: "$host.displayName", bio: 1,
  "location.state": 1, "location.district": 1, languages: "$languageCatalog.label" };

export async function requireDiscoveryCustomer(request: Request) {
  const account = await authenticate(request);
  if (!account || account.role !== "customer" || account.accountStatus !== "active") {
    throw new HttpError(403, "DISCOVERY_FORBIDDEN", "An active customer account is required");
  }
  return account;
}

function catalog(from: "languages" | "categories", field: "languageIds" | "categoryIds", as: string) {
  return { $lookup: {
    from, localField: field, foreignField: "id", as,
    pipeline: [{ $match: { enabled: true } }, { $sort: { label: 1, id: 1 } }, { $project: { _id: 0, label: 1 } }],
  } };
}

async function enabledBrands(db: Db, account: Account) {
  return db.collection("brands").distinct<string>("id", { id: { $in: account.brandIds }, enabled: true });
}

export const discoveryFixtureHostId = /^demo_day10_host_\d{2}$/;

export function developmentDiscoveryFixturesEnabled(db: Db) {
  return process.env.NODE_ENV === "development" && db.databaseName === "connecto_dev" &&
    process.env.MONGODB_URI?.startsWith("mongodb://127.0.0.1:27017/") && process.env.CONNECTO_DEV_DISCOVERY_FIXTURES === "true";
}

function visibleHosts(db: Db, account: Account, brandIds: string[]): Document[] {
  const listingScope = developmentDiscoveryFixturesEnabled(db)
    ? { $or: [{ isDummy: false }, { isDummy: true, id: discoveryFixtureHostId }] }
    : { isDummy: false };
  return [
    { $lookup: {
      from: "users", localField: "userId", foreignField: "id", as: "host",
      pipeline: [
        { $match: { role: "host", accountStatus: "active", ageVerified: true, ...listingScope, brandIds: { $in: brandIds } } },
        { $project: { _id: 0, displayName: 1, brandIds: 1, avatarUrl: 1, birthDate: 1 } },
      ],
    } },
    { $unwind: "$host" },
    ...[["blockerId", "blockedId"], ["blockedId", "blockerId"]].flatMap(([hostField, customerField], index) => {
      const as = `blocks${index}`;
      return [{ $lookup: {
        from: "blocks", localField: "userId", foreignField: hostField, as,
        pipeline: [{ $match: { [customerField]: account.id } }, { $limit: 1 }, { $project: { _id: 1 } }],
      } }, { $match: { [`${as}.0`]: { $exists: false } } }];
    }),
  ];
}

function presenceLookup(now: Date, service?: HostFilters["service"]): Document {
  return { $lookup: {
    from: "host_availability", localField: "userId", foreignField: "hostId", as: "presence",
    pipeline: [
      { $match: { online: true, lastSeenAt: { $gte: new Date(now.getTime() - hostPresenceWindowMs) },
        ...(service ? { [`${service}Enabled`]: true } : {}) } },
      { $project: { _id: 0, chatEnabled: 1, audioEnabled: 1, videoEnabled: 1 } },
    ],
  } };
}

function reservationLookup(now: Date): Document {
  return { $lookup: {
    from: "host_reservations", localField: "userId", foreignField: "hostId", as: "reservations",
    pipeline: [{ $match: { expiresAt: { $gt: now } } }, { $project: { _id: 1 } }],
  } };
}

function listingFields(now: Date): Document {
  const present = { $gt: [{ $size: "$presence" }, 0] };
  const services = { $or: ["chat", "audio", "video"].map(
    (service) => ({ $eq: [{ $first: `$presence.${service}Enabled` }, true] }),
  ) };
  const years = { $subtract: [
    { $subtract: [{ $year: now }, { $year: "$host.birthDate" }] },
    { $cond: [
      { $gt: [
        { $dateToString: { date: "$host.birthDate", format: "%m%d" } },
        { $dateToString: { date: now, format: "%m%d" } },
      ] }, 1, 0,
    ] },
  ] };
  return {
    ...cardFields, avatarUrl: { $ifNull: ["$host.avatarUrl", "$avatarUrl"] },
    age: { $cond: [
      { $eq: [{ $type: "$host.birthDate" }, "date"] },
      { $let: { vars: { years }, in: { $cond: [{ $gte: ["$$years", 18] }, "$$years", null] } } },
      null,
    ] },
    categories: "$categoryCatalog.label", featured: 1, rating, ratingCount: 1, rates: 1,
    availableServices: { $cond: [
      { $gt: [{ $size: "$reservations" }, 0] },
      [],
      { $concatArrays: ["chat", "audio", "video"].map((service) => ({
        $cond: [{ $eq: [{ $first: "$presence." + service + "Enabled" }, true] }, [service], []],
      })) },
    ] },
    status: { $cond: [present,
      { $cond: [{ $gt: [{ $size: "$reservations" }, 0] }, "busy", { $cond: [services, "available", "online"] }] },
      "offline",
    ] },
  };
}

const exactText = (value: string) => ({ $regex: `^${value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}$`, $options: "i" });

export async function discoverHosts(db: Db, account: Account, filters: HostFilters) {
  const { page, state, district, languageId, languageIds, categoryId, minimumRating, availableOnly, service, unit,
    minRatePaise, maxRatePaise, gender, featuredOnly, random, name, callsOnly, favoritesOnly, myInterests } = filters;
  const selectedLanguages = languageIds ?? (languageId ? [languageId] : []);
  const [brandIds, languages, categories] = await Promise.all([
    enabledBrands(db, account),
    db.collection("languages").find({ enabled: true }, { projection: { _id: 0, id: 1, label: 1 } }).sort({ label: 1, id: 1 }).toArray(),
    db.collection("categories").find({ enabled: true }, { projection: { _id: 0, id: 1, label: 1 } }).sort({ label: 1, id: 1 }).toArray(),
  ]);
  const locations = brandIds.length ? await db.collection("host_profiles").aggregate<{ state: string; district: string }>([
    { $match: { approvalStatus: "approved", "location.state": { $type: "string" }, "location.district": { $type: "string" } } },
    ...visibleHosts(db, account, brandIds),
    { $group: { _id: { state: "$location.state", district: "$location.district" } } },
    { $project: { _id: 0, state: "$_id.state", district: "$_id.district" } },
    { $sort: { state: 1, district: 1 } },
  ]).toArray() : [];
  const options = { languages, categories, locations };
  if (!brandIds.length || selectedLanguages.some(selected => !languages.some(({ id }) => id === selected)) ||
    (categoryId && !categories.some(({ id }) => id === categoryId))) return { hosts: [], nextPage: null, options };

  const [saved, preferences] = await Promise.all([
    favoritesOnly ? db.collection("favorites").distinct("hostId", { customerId: account.id }) : null,
    myInterests ? db.collection<{ categoryIds?: string[] }>("customer_profiles").findOne({ userId: account.id }, { projection: { categoryIds: 1 } }) : null,
  ]);
  const interests = (preferences?.categoryIds ?? []).filter(id => categories.some(category => category.id === id));
  if (myInterests && !interests.length) return { hosts: [], nextPage: null, options };
  const now = new Date();
  const rows = await db.collection("host_profiles").aggregate<HostListing>([
    { $match: { approvalStatus: "approved", ...(state ? { "location.state": exactText(state) } : {}),
      ...(district ? { "location.district": exactText(district) } : {}), ...(selectedLanguages.length ? { languageIds: { $in: selectedLanguages } } : {}),
      ...(featuredOnly ? { featured: true } : {}),
      ...(saved ? { userId: { $in: saved } } : {}),
      ...(categoryId && myInterests ? { categoryIds: { $all: [categoryId], $in: interests } }
        : categoryId ? { categoryIds: categoryId } : myInterests ? { categoryIds: { $in: interests } } : {}),
      ...(minimumRating === undefined ? {} : { $expr: { $gte: [rating, minimumRating] } }),
    } },
    { $sort: { featured: -1, id: 1 } },
    ...visibleHosts(db, account, brandIds),
    ...(name ? [{ $match: { "host.displayName": { ...exactText(name), $regex: exactText(name).$regex.slice(1, -1) } } }] : []),
    ...(gender ? [
      { $lookup: { from: "verification_reviews", localField: "userId", foreignField: "userId", as: "matchGender",
        pipeline: [{ $match: { kind: "host", status: "approved", "applicationDetails.gender": gender } },
          { $limit: 1 }, { $project: { _id: 1 } }] } },
      { $match: { "matchGender.0": { $exists: true } } },
    ] : []),
    ...(availableOnly || callsOnly ? [
      presenceLookup(now, service),
      { $match: { presence: { $elemMatch: { $or: [...(callsOnly ? [] : [{ chatEnabled: true }]), { audioEnabled: true }, { videoEnabled: true }] } } } },
      reservationLookup(now), { $match: { "reservations.0": { $exists: false } } },
    ] : []),
    ...(service ? [
      { $lookup: { from: "service_rates", localField: "userId", foreignField: "hostId", as: "matchingRates", pipeline: [
        { $match: { service, enabled: true, ...(unit ? { unit } : {}),
          ...(minRatePaise === undefined && maxRatePaise === undefined ? {} : { amountPaise: {
            ...(minRatePaise === undefined ? {} : { $gte: minRatePaise }),
            ...(maxRatePaise === undefined ? {} : { $lte: maxRatePaise }),
          } }) } },
        { $project: { _id: 1 } },
      ] } },
      { $match: { "matchingRates.0": { $exists: true } } },
    ] : []),
    ...(random ? [{ $sample: { size: 1 } }] : [{ $skip: (page - 1) * pageSize }, { $limit: pageSize + 1 }]),
    catalog("languages", "languageIds", "languageCatalog"),
    catalog("categories", "categoryIds", "categoryCatalog"),
    ...(!availableOnly && !callsOnly ? [presenceLookup(now), reservationLookup(now)] : []),
    { $lookup: { from: "service_rates", localField: "userId", foreignField: "hostId", as: "rates", pipeline: [
      { $match: { enabled: true } }, { $sort: { service: 1 } },
      { $project: { _id: 0, service: 1, unit: 1, amountPaise: 1 } },
    ] } },
    { $project: listingFields(now) },
  ]).toArray();
  return { hosts: rows.slice(0, pageSize), nextPage: rows.length > pageSize && page < 1000 ? page + 1 : null, options };
}

export async function getDiscoveredHost(db: Db, account: Account, hostId: string) {
  const brandIds = await enabledBrands(db, account);
  if (!brandIds.length) return null;
  return db.collection("host_profiles").aggregate<HostDetails>([
    { $match: { userId: hostId, approvalStatus: "approved" } },
    ...visibleHosts(db, account, brandIds),
    catalog("languages", "languageIds", "languageCatalog"), catalog("categories", "categoryIds", "categoryCatalog"),
    { $project: { ...cardFields, avatarUrl: { $ifNull: ["$host.avatarUrl", "$avatarUrl"] },
      age: listingFields(new Date()).age, categories: "$categoryCatalog.label", rating, ratingCount: 1,
      brandIds: { $setIntersection: ["$host.brandIds", { $literal: brandIds }] } } },
  ]).next();
}
