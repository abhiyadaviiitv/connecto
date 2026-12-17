import { z } from "zod";
import { getAdminId } from "../../../../src/server/modules/auth/admin";
import { decideHostReview, hostReviewId, hostReviewStatus, listHostReviews } from "../../../../src/server/modules/verification/host-review";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const headers = { "Cache-Control": "no-store" };
const query = z.object({ status: hostReviewStatus, page: z.coerce.number().int().min(1).max(1000) });
const decisionBody = z.strictObject({ reviewId: hostReviewId, decision: z.unknown(), reason: z.unknown().optional() });

export async function GET(request: Request) {
  try {
    if (!await getAdminId("hosts.review")) throw new HttpError(403, "ADMIN_REQUIRED", "Host review permission is required");
    const { searchParams } = new URL(request.url);
    const parsed = query.safeParse({ status: searchParams.get("status") ?? "pending", page: searchParams.get("page") ?? "1" });
    if (!parsed.success) throw new HttpError(400, "INVALID_REVIEW_QUERY", "Choose a valid status and page");
    return Response.json(await listHostReviews(getDatabase(), parsed.data.status, parsed.data.page), { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function PATCH(request: Request) {
  try {
    const adminId = await getAdminId("hosts.review");
    if (!adminId) throw new HttpError(403, "ADMIN_REQUIRED", "An active staff account is required");
    if (request.headers.get("content-type")?.split(";")[0].trim().toLowerCase() !== "application/json") {
      throw new HttpError(415, "JSON_REQUIRED", "Send the review decision as JSON");
    }
    const parsed = decisionBody.safeParse(await request.json().catch(() => null));
    if (!parsed.success) throw new HttpError(400, "INVALID_HOST_REVIEW", "Provide a valid review decision");
    const { reviewId, ...decision } = parsed.data;
    return Response.json(await decideHostReview(getDatabase(), adminId, reviewId, decision), { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}
