import { randomUUID } from "node:crypto";
import type { Db } from "mongodb";
import { z } from "zod";
import { HttpError } from "../../shared/http-error";
import { paidService } from "./rates";

export const rateChange = z.strictObject({
  hostId: z.string().trim().min(1).max(128),
  service: paidService,
  amountPaise: z.number().int().positive().max(Number.MAX_SAFE_INTEGER),
  rateVersion: z.number().int().positive().max(Number.MAX_SAFE_INTEGER - 1),
});

type Rate = z.infer<typeof rateChange> & { unit: "message" | "minute"; currency: "INR"; enabled: boolean };
type Rule = Pick<Rate, "unit"> & { brandId: string; minPaise: number; maxPaise: number };

export async function listAdminRates(db: Db, page: number) {
  return db.collection<Rate>("service_rates").aggregate<Rate & { hostName: string }>([
    { $sort: { hostId: 1, service: 1 } },
    { $lookup: { from: "users", localField: "hostId", foreignField: "id",
      pipeline: [{ $match: { role: "host", accountStatus: "active", isDummy: false } }, { $project: { _id: 0, displayName: 1 } }],
      as: "host" } },
    { $unwind: "$host" },
    { $skip: (page - 1) * 25 },
    { $limit: 26 },
    { $project: { _id: 0, hostId: 1, service: 1, unit: 1, currency: 1, rateVersion: 1, enabled: 1, amountPaise: 1, hostName: "$host.displayName" } },
  ]).toArray();
}

export async function updateApprovedRate(db: Db, adminId: string, input: unknown) {
  const parsed = rateChange.safeParse(input);
  if (!parsed.success) throw new HttpError(400, "INVALID_RATE", "Enter a positive whole number of paise");
  const { hostId, service, amountPaise, rateVersion } = parsed.data;
  const selector = { hostId, service };
  const rates = db.collection<Rate>("service_rates");

  return db.client.withSession((session) => session.withTransaction(async () => {
    const users = db.collection("users");
    const admin = await users.findOne({ id: adminId, role: "admin", accountStatus: "active", isDummy: false }, { session });
    if (!admin) throw new HttpError(403, "ADMIN_REQUIRED", "An active staff account is required");
    const host = await users.findOne({ id: hostId, role: "host", accountStatus: "active", isDummy: false }, { session });
    const rate = await rates.findOne(selector, { session });
    if (!host || !rate) throw new HttpError(404, "RATE_NOT_FOUND", "This host rate is unavailable");
    if (rate.rateVersion !== rateVersion) throw new HttpError(409, "RATE_CHANGED", "Reload the latest rate and try again");

    const brands = await db.collection("brands").find({ id: { $in: host.brandIds }, enabled: true }, { session }).toArray();
    const rules = await db.collection<Rule>("rate_rules").find(
      { brandId: { $in: brands.map(({ id }) => id) }, service }, { session },
    ).toArray();
    if (!brands.length || rules.length !== brands.length || rules.some(({ unit }) => unit !== rate.unit)) {
      throw new HttpError(409, "RATE_RULE_UNAVAILABLE", "Configure a matching rate rule for every enabled host brand");
    }
    const min = Math.max(...rules.map(({ minPaise }) => minPaise));
    const max = Math.min(...rules.map(({ maxPaise }) => maxPaise));
    if (amountPaise < min || amountPaise > max) {
      throw new HttpError(400, "RATE_OUT_OF_RANGE", "The amount is outside the host’s brand pricing limits");
    }
    if (amountPaise === rate.amountPaise) return { amountPaise, rateVersion };

    const now = new Date();
    await rates.updateOne({ ...selector, rateVersion }, {
      $set: { amountPaise, updatedAt: now }, $inc: { rateVersion: 1 },
    }, { session });
    await db.collection("audit_events").insertOne({
      id: randomUUID(), actorId: adminId, action: "service_rate_updated",
      targetType: "service_rate", targetId: `${hostId}:${service}`, createdAt: now,
      metadata: { previousAmountPaise: rate.amountPaise, amountPaise, previousRateVersion: rateVersion, rateVersion: rateVersion + 1 },
    }, { session });
    return { amountPaise, rateVersion: rateVersion + 1 };
  }));
}
