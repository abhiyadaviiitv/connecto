import { ObjectId, type Db, type Filter } from "mongodb";
import { z } from "zod";
import type { Account } from "../auth/identity";

const cursorSchema = z.object({
  createdAt: z.iso.datetime(),
  id: z.string().regex(/^[a-f0-9]{24}$/),
});

export const historyQuery = z.object({
  limit: z.string().regex(/^\d{1,2}$/).transform(Number).pipe(z.number().int().min(1).max(50)).optional(),
  cursor: z.string().max(60).transform((value) => {
    const [createdAt, id, extra] = value.split("|");
    return extra === undefined ? { createdAt, id } : null;
  }).pipe(cursorSchema).optional(),
});

type HistoryRow = {
  _id: ObjectId;
  id: string;
  brandId: string;
  hostId: string;
  customerId: string;
  service: "audio" | "video";
  status: "completed" | "rejected" | "cancelled" | "missed" | "failed";
  createdAt: Date;
  endedAt?: Date;
  endReason?: string;
  connectedSeconds: number;
  chargedPaise: number;
};

export async function getCallHistory(db: Db, account: Account, query: z.output<typeof historyQuery>) {
  const limit = query.limit ?? 20;
  const filter: Filter<HistoryRow> = {
    brandId: { $in: account.brandIds },
    ...(account.role === "host" ? { hostId: account.id } : { customerId: account.id }),
    service: { $in: ["audio", "video"] },
    status: { $in: ["completed", "rejected", "cancelled", "missed", "failed"] },
  };
  if (query.cursor) {
    const createdAt = new Date(query.cursor.createdAt);
    filter.$or = [
      { createdAt: { $lt: createdAt } },
      { createdAt, _id: { $lt: new ObjectId(query.cursor.id) } },
    ];
  }
  const rows = await db.collection<HistoryRow>("interaction_sessions").find(filter, {
    projection: {
      id: 1, brandId: 1, hostId: 1, customerId: 1, service: 1, status: 1,
      createdAt: 1, endedAt: 1, endReason: 1, connectedSeconds: 1, chargedPaise: 1,
    },
    sort: { createdAt: -1, _id: -1 },
    limit: limit + 1,
  }).toArray();
  const page = rows.slice(0, limit);
  const last = page.at(-1);
  return {
    calls: page.map(({ _id, ...call }) => call),
    nextCursor: rows.length > limit && last ? `${last.createdAt.toISOString()}|${last._id.toHexString()}` : null,
  };
}
