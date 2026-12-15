import { getDiscoveredHost, requireDiscoveryCustomer } from "../../../../src/server/modules/discovery/hosts";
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
    const rates = await getEnabledHostRates(host.hostId);
    return Response.json({ ...host, rates }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
