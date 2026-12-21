import { markSupportRead, replyToSupport, requireSupportCustomer, supportImage, supportJson, supportThread } from "../../../../../src/server/modules/support/tickets";
import { getDatabase } from "../../../../../src/server/shared/db";
import { respondToApiError } from "../../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const headers = { "Cache-Control": "private, no-store" };
type Context = { params: Promise<{ ticketId: string }> };

export async function GET(request: Request, { params }: Context) {
  try {
    const userId = await requireSupportCustomer(request);
    const { ticketId } = await params;
    const image = new URL(request.url).searchParams.get("image");
    const db = getDatabase();
    if (image) return await supportImage(db, ticketId, image, userId);
    return Response.json(await supportThread(db, ticketId, userId), { headers });
  } catch (error) { return respondToApiError(error); }
}

export async function POST(request: Request, { params }: Context) {
  try {
    const userId = await requireSupportCustomer(request);
    const { ticketId } = await params;
    const db = getDatabase();
    await replyToSupport(db, userId, ticketId, await supportJson(request));
    return Response.json(await supportThread(db, ticketId, userId), { headers });
  } catch (error) { return respondToApiError(error); }
}

export async function PATCH(request: Request, { params }: Context) {
  try {
    const userId = await requireSupportCustomer(request);
    const { ticketId } = await params;
    await markSupportRead(getDatabase(), userId, ticketId, await supportJson(request));
    return new Response(null, { status: 204, headers });
  } catch (error) { return respondToApiError(error); }
}
