import { requireWalletCustomer } from "../../../../src/server/modules/wallet/access";
import { getWalletBalance } from "../../../../src/server/modules/wallet/ledger";
import { getDatabase } from "../../../../src/server/shared/db";
import { respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function GET(request: Request) {
  try {
    const actor = await requireWalletCustomer(request);
    return Response.json(await getWalletBalance(getDatabase(), actor.id), {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
