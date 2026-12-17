import type { Db, Document } from "mongodb";
import { authenticate, type Account } from "../auth/identity";
import { hostPresenceWindowMs } from "../availability/host-availability";
import { HttpError } from "../../shared/http-error";

export type HostFilters = {
  page: number;
  state?: string;
  district?: string;
  languageId?: string;
  categoryId?: string;
  minimumRating?: number;
  availableOnly?: boolean;
  service?: "chat" | "audio" | "video";
  unit?: "minute" | "message";
  maxRatePaise?: number;
};

type HostCard = {
  hostId: string; displayName: string; bio: string;
  location?: { state: string; district: string };
  languages: string[];
};
type HostDetails = HostCard & { categories: string[]; rating: number | null; ratingCount: number; brandIds: string[] };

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
        { $project: { _id: 0, displayName: 1, brandIds: 1 } },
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

function availability(now: Date, service?: HostFilters["service"]): Document[] {
  const serviceEnabled = service
    ? { [`${service}Enabled`]: true }
    : { $or: [{ chatEnabled: true }, { audioEnabled: true }, { videoEnabled: true }] };
  return [
    { $lookup: { from: "host_availability", localField: "userId", foreignField: "hostId", as: "presence", pipeline: [
      { $match: { online: true, lastSeenAt: { $gte: new Date(now.getTime() - hostPresenceWindowMs) }, ...serviceEnabled } },
      { $project: { _id: 1 } },
    ] } },
    { $match: { "presence.0": { $exists: true } } },
    { $lookup: { from: "host_reservations", localField: "userId", foreignField: "hostId", as: "reservations", pipeline: [
      { $match: { expiresAt: { $gt: now } } }, { $project: { _id: 1 } },
    ] } },
    { $match: { "reservations.0": { $exists: false } } },
  ];
}

const exactText = (value: string) => ({ $regex: `^${value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}$`, $options: "i" });

export async function discoverHosts(db: Db, account: Account, filters: HostFilters) {
  const { page, state, district, languageId, categoryId, minimumRating, availableOnly, service, unit, maxRatePaise } = filters;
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
  if (!brandIds.length || (languageId && !languages.some(({ id }) => id === languageId)) ||
    (categoryId && !categories.some(({ id }) => id === categoryId))) return { hosts: [], nextPage: null, options };

  const rows = await db.collection("host_profiles").aggregate<HostCard>([
    { $match: { approvalStatus: "approved", ...(state ? { "location.state": exactText(state) } : {}),
      ...(district ? { "location.district": exactText(district) } : {}), ...(languageId ? { languageIds: languageId } : {}),
      ...(categoryId ? { categoryIds: categoryId } : {}),
      ...(minimumRating === undefined ? {} : { $expr: { $gte: [rating, minimumRating] } }),
    } },
    { $sort: { featured: -1, id: 1 } },
    ...visibleHosts(db, account, brandIds),
    ...(availableOnly ? availability(new Date(), service) : []),
    ...(service ? [
      { $lookup: { from: "service_rates", localField: "userId", foreignField: "hostId", as: "matchingRates", pipeline: [
        { $match: { service, enabled: true, ...(unit ? { unit } : {}),
          ...(maxRatePaise === undefined ? {} : { amountPaise: { $lte: maxRatePaise } }) } },
        { $project: { _id: 1 } },
      ] } },
      { $match: { "matchingRates.0": { $exists: true } } },
    ] : []),
    { $skip: (page - 1) * pageSize }, { $limit: pageSize + 1 },
    catalog("languages", "languageIds", "languageCatalog"), { $project: cardFields },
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
    { $project: { ...cardFields, categories: "$categoryCatalog.label", rating, ratingCount: 1,
      brandIds: { $setIntersection: ["$host.brandIds", { $literal: brandIds }] } } },
  ]).next();
}
