import { onboardingBrand, scopeBrandMembership } from "../../../src/server/shared/brand-context";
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
    const brandId = onboardingBrand(request);
    const db = getDatabase();
    const brand = await db.collection<{ id: string }>("brands").findOne({
      id: brandId,
      enabled: true,
    });
    if (!brand) throw new HttpError(503, "ONBOARDING_UNAVAILABLE", "Onboarding is unavailable for this brand");

    const sharedBrandIds = (process.env.ONBOARDING_ALLOWED_BRAND_IDS ?? "").split(",").map(id => id.trim()).filter(Boolean);
    const brandIds = await db.collection("brands").distinct<string>("id", {
      id: { $in: [brand.id, ...sharedBrandIds] }, enabled: true,
    });
    const account = await createOnboardingAccount(db, {
      firebaseUid: claims.uid,
      verifiedPhone: typeof claims.phone_number === "string" ? claims.phone_number : undefined,
      displayName: typeof claims.name === "string" ? claims.name.trim() || "Connecto member" : "Connecto member",
      brandIds,
    }, await request.json().catch(() => null), version);
    return Response.json({ account: { ...account, brandIds: scopeBrandMembership(account.brandIds, brandId) }, onboardingRequired: false }, { status: 201, headers });
  } catch (error) {
    return respondToApiError(error);
  }
}
