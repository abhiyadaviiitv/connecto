import type { Db } from "mongodb";

export async function previewMessageRetention(db: Db, cutoff: Date) {
  if (!Number.isFinite(cutoff.getTime())) throw new RangeError("Invalid retention cutoff");

  const [totals] = await db.collection("messages").aggregate<{ messages: number; images: number }>([
    { $match: { createdAt: { $lt: cutoff } } },
    { $group: {
      _id: null,
      messages: { $sum: 1 },
      images: { $sum: { $cond: [{ $eq: ["$type", "image"] }, 1, 0] } },
    } },
    { $project: { _id: 0 } },
  ]).toArray();
  return totals ?? { messages: 0, images: 0 };
}
