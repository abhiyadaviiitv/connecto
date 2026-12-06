import "server-only";
import { getEnabledHostRates } from "../../../../../src/server/modules/pricing/rates";
import { apiError } from "../../../../../src/server/shared/api-error";
import { getDatabase } from "../../../../../src/server/shared/db";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export async function GET(
  _request: Request,
  { params }: { params: Promise<{ hostId: string }> },
) {
  const { hostId } = await params;
  if (
    process.env.NODE_ENV !== "development" ||
    process.env.MONGODB_DB !== "connecto_dev" ||
    !/^demo_host_[a-z0-9_]+$/.test(hostId)
  ) {
    return apiError(404, "HOST_NOT_FOUND", "Host not found");
  }

  try {
    const host = await getDatabase().collection("users").findOne(
      { id: hostId, role: "host", isDummy: true, accountStatus: "active", ageVerified: true },
      { projection: { _id: 1 } },
    );
    if (!host) return apiError(404, "HOST_NOT_FOUND", "Host not found");

    return Response.json({ rates: await getEnabledHostRates(hostId) });
  } catch {
    return apiError(503, "PRICING_UNAVAILABLE", "Pricing unavailable");
  }
}
