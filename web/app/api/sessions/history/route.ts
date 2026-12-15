import { requireCallAccount } from "../../../../src/server/modules/auth/identity";
import { getCallHistory, historyQuery } from "../../../../src/server/modules/sessions/history";
import { apiError } from "../../../../src/server/shared/api-error";
import { getDatabase } from "../../../../src/server/shared/db";
import { respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function GET(request: Request) {
  try {
    const account = await requireCallAccount(request);
    const params = new URL(request.url).searchParams;
    const query = historyQuery.safeParse({
      limit: params.get("limit") ?? undefined,
      cursor: params.get("cursor") ?? undefined,
    });
    if (!query.success) return apiError(400, "INVALID_HISTORY_QUERY", "Provide a valid history limit and cursor");
    return Response.json(await getCallHistory(getDatabase(), account, query.data), {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
