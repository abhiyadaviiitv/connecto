import { authenticate } from "../../../../src/server/modules/auth/identity";
import { getWalletBalance } from "../../../../src/server/modules/wallet/ledger";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function GET(request: Request) {
  try {
    const actor = await authenticate(request);
    if (actor?.role !== "customer" || actor.accountStatus !== "active") {
      throw new HttpError(403, "WALLET_FORBIDDEN", "An active customer account is required");
    }
    return Response.json(await getWalletBalance(getDatabase(), actor.id), {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
