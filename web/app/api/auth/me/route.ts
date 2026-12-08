import { authenticate } from "../../../../src/server/modules/auth/identity";
import { respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

export async function GET(request: Request) {
  try {
    const account = await authenticate(request);
    return Response.json({ account, onboardingRequired: !account }, {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
