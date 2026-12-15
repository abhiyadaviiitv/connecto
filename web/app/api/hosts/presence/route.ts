import { requireCallAccount } from "../../../../src/server/modules/auth/identity";
import { apiError } from "../../../../src/server/shared/api-error";
import { getDatabase } from "../../../../src/server/shared/db";
import { respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request) {
  try {
    const account = await requireCallAccount(request);
    if (account.role !== "host") {
      return apiError(403, "CALL_FORBIDDEN", "Only hosts can refresh their presence");
    }
    const result = await getDatabase().collection("host_availability").updateOne(
      { hostId: account.id, online: true },
      { $currentDate: { lastSeenAt: true } },
    );
    if (result.matchedCount === 0) {
      return apiError(409, "HOST_UNAVAILABLE", "Turn on host availability before receiving calls");
    }
    return Response.json({ online: true }, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
