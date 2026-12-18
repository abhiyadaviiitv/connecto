import { authenticate } from "../../../../../src/server/modules/auth/identity";
import { readHostApplication, submitHostApplication } from "../../../../../src/server/modules/verification/host-application";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../../src/server/shared/http-error";

const headers = { "Cache-Control": "no-store" };

export async function GET(request: Request) {
  try {
    const account = await authenticate(request);
    if (!account || account.role === "admin") throw new HttpError(403, "HOST_APPLICATION_FORBIDDEN", "A linked mobile account is required");
    return Response.json(await readHostApplication(getDatabase(), account.id), { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function POST(request: Request) {
  try {
    const account = await authenticate(request);
    if (!account || account.role !== "customer" || account.accountStatus !== "active") {
      throw new HttpError(403, "HOST_APPLICATION_FORBIDDEN", "An active customer account is required");
    }
    const application = await submitHostApplication(getDatabase(), account.id, await request.json().catch(() => null));
    return Response.json(application, { status: 201, headers });
  } catch (error) {
    return respondToApiError(error);
  }
}
