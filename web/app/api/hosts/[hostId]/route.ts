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
    const [rates, presence, reservation, reviews] = await Promise.all([
      getEnabledHostRates(host.hostId),
      db.collection("host_availability").findOne({
        hostId: host.hostId, online: true, lastSeenAt: { $gte: new Date(now.getTime() - hostPresenceWindowMs) },
      }),
      db.collection("host_reservations").findOne({ hostId: host.hostId, expiresAt: { $gt: now } }),
      db.collection("ratings").find({ hostId: host.hostId }, {
        projection: { _id: 0, stars: 1, createdAt: 1 },
      }).sort({ createdAt: -1, _id: -1 }).limit(10).toArray(),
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
    return Response.json({ ...host, rates: quotes, brandId, availableServices, reviews }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
