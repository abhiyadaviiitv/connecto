import { authenticate } from "../../../../src/server/modules/auth/identity";
import { saveManualPayoutMethod } from "../../../../src/server/modules/withdrawals/payout-methods";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request) {
  try {
    const actor = await authenticate(request);
    if (actor?.role !== "host" || actor.accountStatus !== "active") {
      throw new HttpError(403, "EARNINGS_FORBIDDEN", "An active host account is required");
    }
    const payout = await saveManualPayoutMethod(getDatabase(), actor.id, await request.json().catch(() => null));
    return Response.json(payout, { headers: { "Cache-Control": "no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
