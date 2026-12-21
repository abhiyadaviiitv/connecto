import { getAdminId } from "../../../../../src/server/modules/auth/admin";
import { supportImage } from "../../../../../src/server/modules/support/tickets";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../../src/server/shared/http-error";

export const runtime = "nodejs";

export async function GET(request: Request, { params }: { params: Promise<{ ticketId: string }> }) {
  try {
    if (!await getAdminId("support.manage")) throw new HttpError(403, "SUPPORT_FORBIDDEN", "Staff support permission is required.");
    const { ticketId } = await params;
    return await supportImage(getDatabase(), ticketId, new URL(request.url).searchParams.get("image") ?? "");
  } catch (error) { return respondToApiError(error); }
}
