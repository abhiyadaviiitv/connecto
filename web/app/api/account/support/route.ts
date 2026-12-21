import { createTicket, listCustomerTickets, requireSupportCustomer, supportJson } from "../../../../src/server/modules/support/tickets";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const headers = { "Cache-Control": "private, no-store" };

export async function GET(request: Request) {
  try {
    const userId = await requireSupportCustomer(request);
    const page = Number(new URL(request.url).searchParams.get("page") ?? 1);
    if (!Number.isInteger(page) || page < 1 || page > 1000) throw new HttpError(400, "INVALID_PAGE", "Choose a valid page.");
    return Response.json(await listCustomerTickets(getDatabase(), userId, page), { headers });
  } catch (error) { return respondToApiError(error); }
}

export async function POST(request: Request) {
  try {
    const userId = await requireSupportCustomer(request);
    return Response.json(await createTicket(getDatabase(), userId, await supportJson(request)), { status: 201, headers });
  } catch (error) { return respondToApiError(error); }
}
