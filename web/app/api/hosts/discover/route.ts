import { z } from "zod";
import { authenticate } from "../../../../src/server/modules/auth/identity";
import { discoverHosts } from "../../../../src/server/modules/discovery/hosts";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const pageNumber = z.coerce.number().int().min(1).max(1000);

export async function GET(request: Request) {
  try {
    const account = await authenticate(request);
    if (!account || account.role !== "customer" || account.accountStatus !== "active") {
      throw new HttpError(403, "DISCOVERY_FORBIDDEN", "An active customer account is required");
    }
    const page = pageNumber.safeParse(new URL(request.url).searchParams.get("page") ?? "1");
    if (!page.success) throw new HttpError(400, "INVALID_PAGE", "Choose a valid page");
    return Response.json(await discoverHosts(getDatabase(), account.brandIds, page.data), {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
