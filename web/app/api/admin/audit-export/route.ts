import { getAdminId } from "../../../../src/server/modules/auth/admin";
import { exportAuditCsv } from "../../../../src/server/modules/admin/operations";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function POST(request: Request) {
  try {
    if (request.headers.get("origin") !== new URL(request.url).origin) {
      throw new HttpError(403, "EXPORT_ORIGIN_FORBIDDEN", "Export from the Connecto admin page");
    }
    const adminId = await getAdminId("audit.export");
    if (!adminId || !await getAdminId("audit.read")) {
      throw new HttpError(403, "EXPORT_FORBIDDEN", "Audit export permission is required");
    }
    const form = await request.formData().catch(() => null);
    const reason = form?.get("reason");
    const csv = await exportAuditCsv(getDatabase(), adminId, typeof reason === "string" ? reason : "");
    return new Response(csv, { headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": 'attachment; filename="connecto-audit.csv"',
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    } });
  } catch (error) {
    return respondToApiError(error);
  }
}
