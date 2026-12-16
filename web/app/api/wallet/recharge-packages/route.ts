import { listRechargePackages, sandboxRechargeEnabled } from "../../../../src/server/modules/payments/recharge";
import { requireWalletCustomer } from "../../../../src/server/modules/wallet/access";
import { getDatabase } from "../../../../src/server/shared/db";
import { respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function GET(request: Request) {
  try {
    const actor = await requireWalletCustomer(request);
    const db = getDatabase();
    const packages = await listRechargePackages(db, actor);
    return Response.json({ packages, sandboxEnabled: sandboxRechargeEnabled(db) }, {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
