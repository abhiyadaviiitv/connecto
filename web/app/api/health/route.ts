import "server-only";
import { checkDatabase } from "../../../src/server/modules/health/service";
import { apiError } from "../../../src/server/shared/api-error";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export async function GET() {
  try {
    await checkDatabase();
    return Response.json({ status: "ok" });
  } catch {
    return apiError(503, "DATABASE_UNAVAILABLE", "Database unavailable");
  }
}
