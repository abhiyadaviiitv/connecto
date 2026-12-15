import { availabilityPatch, readHostAvailability, refreshHostPresence, requireAvailabilityHost, updateHostAvailability } from "../../../../../src/server/modules/availability/host-availability";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const headers = { "Cache-Control": "no-store" };

export async function GET(request: Request) {
  try {
    const account = await requireAvailabilityHost(request);
    return Response.json(await readHostAvailability(getDatabase(), account), { headers });
  } catch (error) { return respondToApiError(error); }
}

export async function PATCH(request: Request) {
  try {
    const account = await requireAvailabilityHost(request);
    const changes = availabilityPatch.safeParse(await request.json().catch(() => null));
    if (!changes.success) throw new HttpError(400, "INVALID_AVAILABILITY", "Provide one or more availability switches");
    return Response.json(await updateHostAvailability(getDatabase(), account, changes.data), { headers });
  } catch (error) { return respondToApiError(error); }
}

export async function POST(request: Request) {
  try {
    const account = await requireAvailabilityHost(request);
    return Response.json(await refreshHostPresence(getDatabase(), account), { headers });
  } catch (error) { return respondToApiError(error); }
}
