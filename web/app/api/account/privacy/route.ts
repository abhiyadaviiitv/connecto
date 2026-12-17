import { authenticate } from "../../../../src/server/modules/auth/identity";
import { accountPrivacy, localeInput, requestDeletion } from "../../../../src/server/modules/privacy/account-privacy";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

async function mobileAccountId(request: Request) {
  const account = await authenticate(request);
  if (!account || account.role === "admin") {
    throw new HttpError(403, "PRIVACY_FORBIDDEN", "A linked mobile account is required");
  }
  return account.id;
}

const noStore = { headers: { "Cache-Control": "no-store" } };

export async function GET(request: Request) {
  try {
    return Response.json(await accountPrivacy(getDatabase(), await mobileAccountId(request)), noStore);
  } catch (error) { return respondToApiError(error); }
}

export async function PATCH(request: Request) {
  try {
    const id = await mobileAccountId(request);
    const parsed = localeInput.safeParse(await request.json().catch(() => null));
    if (!parsed.success) throw new HttpError(400, "INVALID_LOCALE", "Choose a supported language");
    const db = getDatabase();
    await db.collection("users").updateOne({ id }, { $set: { locale: parsed.data.locale, updatedAt: new Date() } });
    return Response.json(await accountPrivacy(db, id), noStore);
  } catch (error) { return respondToApiError(error); }
}

export async function POST(request: Request) {
  try {
    const id = await mobileAccountId(request);
    const db = getDatabase();
    await requestDeletion(db, id);
    return Response.json(await accountPrivacy(db, id), noStore);
  } catch (error) { return respondToApiError(error); }
}
