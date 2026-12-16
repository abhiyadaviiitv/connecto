import type { Db } from "mongodb";

type Totals = { entries: number; charges: number; host: number; platform: number; mismatches: number };

export async function reconcileCallCharges(db: Db): Promise<Totals> {
  const [totals] = await db.collection("billing_entries").aggregate<Totals>([
    { $group: {
      _id: null,
      entries: { $sum: 1 },
      charges: { $sum: "$customerChargePaise" },
      host: { $sum: "$hostCreditPaise" },
      platform: { $sum: "$platformPaise" },
      mismatches: { $sum: { $cond: [
        { $eq: ["$customerChargePaise", { $add: ["$hostCreditPaise", "$platformPaise"] }] }, 0, 1,
      ] } },
    } },
    { $project: { _id: 0 } },
  ]).toArray();
  return totals ?? { entries: 0, charges: 0, host: 0, platform: 0, mismatches: 0 };
}
