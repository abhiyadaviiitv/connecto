import { randomUUID } from "node:crypto";
import { MongoServerError } from "mongodb";
import { getDiscoveredHost, requireDiscoveryCustomer } from "../../../../src/server/modules/discovery/hosts";
import { hostPresenceWindowMs } from "../../../../src/server/modules/availability/host-availability";
import { getEnabledHostRates } from "../../../../src/server/modules/pricing/rates";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function GET(request: Request, { params }: { params: Promise<{ hostId: string }> }) {
  try {
    const account = await requireDiscoveryCustomer(request);
    const { hostId } = await params;
    const host = hostId.length <= 128 ? await getDiscoveredHost(getDatabase(), account, hostId) : null;
    if (!host) throw new HttpError(404, "HOST_NOT_FOUND", "Host not found");
    const db = getDatabase();
    const now = new Date();
    const includeFavorite = new URL(request.url).searchParams.get("includeFavorite") === "true";
    const [rates, presence, reservation, reviews, favorite] = await Promise.all([
      getEnabledHostRates(host.hostId),
      db.collection("host_availability").findOne({
        hostId: host.hostId, online: true, lastSeenAt: { $gte: new Date(now.getTime() - hostPresenceWindowMs) },
      }),
      db.collection("host_reservations").findOne({ hostId: host.hostId, expiresAt: { $gt: now } }),
      db.collection("ratings").find({ hostId: host.hostId }, {
        projection: { _id: 0, stars: 1, createdAt: 1 },
      }).sort({ createdAt: -1, _id: -1 }).limit(10).toArray(),
      includeFavorite ? db.collection("favorites").findOne({ customerId: account.id, hostId }, { projection: { _id: 1 } }) : null,
    ]);
    const availableServices = [
      ...(presence?.chatEnabled ? ["chat"] : []),
      ...(!reservation && presence?.audioEnabled ? ["audio"] : []),
      ...(!reservation && presence?.videoEnabled ? ["video"] : []),
    ];
    const brandId = account.brandIds.find((id) => host.brandIds.includes(id));
    const rules = brandId ? await db.collection<{ service: string; billingIncrementSeconds: number }>("rate_rules")
      .find({ brandId, service: { $in: ["audio", "video"] }, unit: "minute" },
        { projection: { _id: 0, service: 1, billingIncrementSeconds: 1 } }).toArray() : [];
    const quotes = rates.map(rate => {
      const increment = rules.find(rule => rule.service === rate.service)?.billingIncrementSeconds;
      return increment && Number.isSafeInteger(increment) && increment > 0
        ? { ...rate, minimumPaidPaise: Math.max(1, Number(BigInt(rate.amountPaise) * BigInt(increment) / 60n)) }
        : rate;
    });
    return Response.json({ ...host, rates: quotes, brandId, availableServices, reviews, ...(includeFavorite ? { favorite: !!favorite } : {}) }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}


async function favorite(request: Request, params: Promise<{ hostId: string }>, save: boolean) {
  try {
    const account = await requireDiscoveryCustomer(request);
    const { hostId } = await params;
    const db = getDatabase();
    if (hostId.length > 128 || (save && !await getDiscoveredHost(db, account, hostId))) {
      throw new HttpError(404, "HOST_NOT_FOUND", "Host not found");
    }
    const collection = db.collection("favorites");
    const filter = { customerId: account.id, hostId };
    if (save) {
      await collection.updateOne(filter, { $setOnInsert: { ...filter, id: randomUUID(), createdAt: new Date() } }, { upsert: true })
        .catch((error: unknown) => {
          if (!(error instanceof MongoServerError && error.code === 11000)) throw error;
        });
    } else {
      await collection.deleteOne(filter);
    }
    return Response.json({ favorite: save }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}

export function PUT(request: Request, { params }: { params: Promise<{ hostId: string }> }) {
  return favorite(request, params, true);
}

export function DELETE(request: Request, { params }: { params: Promise<{ hostId: string }> }) {
  return favorite(request, params, false);
}
