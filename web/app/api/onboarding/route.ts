import { verifyFirebaseIdentity } from "../../../src/server/modules/auth/identity";
import { developmentConsentEnabled, developmentConsentVersion, initialConsentVersion } from "../../../src/server/modules/onboarding/policy";
import { createOnboardingAccount } from "../../../src/server/modules/onboarding/service";
import { getDatabase } from "../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../src/server/shared/http-error";

export const runtime = "nodejs";
const headers = { "Cache-Control": "no-store" };

function publishedPolicy() {
  const version = process.env.ONBOARDING_CONSENT_VERSION;
  const terms = URL.parse(process.env.ONBOARDING_TERMS_URL ?? "");
  const privacy = URL.parse(process.env.ONBOARDING_PRIVACY_URL ?? "");
  const allowed = version === initialConsentVersion || (version === developmentConsentVersion && developmentConsentEnabled());
  if (!allowed || terms?.protocol !== "https:" || privacy?.protocol !== "https:" ||
    terms.username || terms.password || privacy.username || privacy.password) {
    throw new HttpError(503, "CONSENT_UNAVAILABLE", "Onboarding is unavailable until its policies are published");
  }
  return { version, termsUrl: terms.href, privacyUrl: privacy.href };
}

export function GET() {
  try {
    return Response.json(publishedPolicy(), { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function POST(request: Request) {
  try {
    const claims = await verifyFirebaseIdentity(request);
    const { version } = publishedPolicy();
    const brandId = process.env.ONBOARDING_BRAND_ID?.trim();
    if (!brandId) throw new HttpError(503, "ONBOARDING_UNAVAILABLE", "Onboarding is unavailable for this brand");
    const db = getDatabase();
    const brand = await db.collection<{ id: string }>("brands").findOne({
      id: brandId,
      enabled: true,
    });
    if (!brand) throw new HttpError(503, "ONBOARDING_UNAVAILABLE", "Onboarding is unavailable for this brand");

    const account = await createOnboardingAccount(db, {
      firebaseUid: claims.uid,
      displayName: typeof claims.name === "string" ? claims.name.trim() || "Connecto member" : "Connecto member",
      brandIds: [brand.id],
    }, await request.json().catch(() => null), version);
    return Response.json({ account, onboardingRequired: false }, { status: 201, headers });
  } catch (error) {
    return respondToApiError(error);
  }
}
