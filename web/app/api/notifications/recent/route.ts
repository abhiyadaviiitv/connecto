import { authenticate } from "../../../../src/server/modules/auth/identity";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function GET(request: Request) {
  try {
    const account = await authenticate(request, false);
    if (!account || !(
      (account.role === "customer" && account.accountStatus === "active") ||
      (account.role === "host" && ["active", "pending"].includes(account.accountStatus))
    )) {
      throw new HttpError(403, "NOTIFICATION_ACCOUNT_REQUIRED", "A linked mobile account is required");
    }
    const notifications = await getDatabase().collection("notifications")
      .find({ userId: account.id }, {
        projection: { _id: 0, id: 1, type: 1, title: 1, body: 1, createdAt: 1 },
      })
      .sort({ createdAt: -1 })
      .limit(50)
      .toArray();
    return Response.json({ notifications }, { headers: { "Cache-Control": "private, no-store" } });
  } catch (error) {
    return respondToApiError(error);
  }
}
