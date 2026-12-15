import type { Db } from "mongodb";

type HostCard = {
  hostId: string;
  displayName: string;
  bio: string;
  location?: { state: string; district: string };
  languages: string[];
};

export async function discoverHosts(db: Db, customerBrandIds: string[], page: number) {
  const pageSize = 20;
  const brands = await db.collection<{ id: string }>("brands").find(
    { id: { $in: customerBrandIds }, enabled: true }, { projection: { _id: 0, id: 1 } },
  ).toArray();
  if (!brands.length) return { hosts: [], nextPage: null };

  const rows = await db.collection("host_profiles").aggregate<HostCard>([
    { $match: { approvalStatus: "approved" } },
    { $sort: { featured: -1, id: 1 } },
    { $lookup: {
      from: "users", localField: "userId", foreignField: "id", as: "host",
      pipeline: [
        { $match: { role: "host", accountStatus: "active", ageVerified: true, isDummy: false,
          brandIds: { $in: brands.map(({ id }) => id) } } },
        { $project: { _id: 0, displayName: 1 } },
      ],
    } },
    { $unwind: "$host" },
    { $skip: (page - 1) * pageSize },
    { $limit: pageSize + 1 },
    { $lookup: {
      from: "languages", localField: "languageIds", foreignField: "id", as: "languageCatalog",
      pipeline: [{ $match: { enabled: true } }, { $sort: { label: 1, id: 1 } }, { $project: { _id: 0, label: 1 } }],
    } },
    { $project: {
      _id: 0, hostId: "$userId", displayName: "$host.displayName", bio: 1,
      "location.state": 1, "location.district": 1,
      languages: "$languageCatalog.label",
    } },
  ]).toArray();
  return { hosts: rows.slice(0, pageSize), nextPage: rows.length > pageSize && page < 1000 ? page + 1 : null };
}
