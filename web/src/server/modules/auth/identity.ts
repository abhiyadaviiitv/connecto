import { requestedBrand, scopeBrandMembership } from "../../shared/brand-context";
import type { Db } from "mongodb";
import { developmentConsentEnabled, developmentConsentVersion } from "../onboarding/policy";
import { getDatabase } from "../../shared/db";
import { HttpError } from "../../shared/http-error";
import { firebaseAuth } from "./firebase";

export type Account = {
  id: string;
  role: "customer" | "host" | "admin";
  accountStatus: "active" | "pending" | "suspended" | "deleted";
  ageVerified: boolean;
  brandIds: string[];
};

export async function verifyFirebaseIdentity(request: Request) {
  const token = /^Bearer ([^\s]+)$/i.exec(request.headers.get("authorization") ?? "")?.[1];
  if (!token) throw new HttpError(401, "UNAUTHENTICATED", "A bearer token is required");
  const auth = firebaseAuth();
  const claims = await auth.verifyIdToken(token, true).catch((error: unknown) => {
    const code = typeof error === "object" && error !== null && "code" in error
      ? error.code : null;
    if (typeof code === "string" && [
      "auth/argument-error", "auth/invalid-argument", "auth/invalid-id-token",
      "auth/id-token-expired", "auth/id-token-revoked", "auth/user-disabled",
      "auth/user-not-found",
    ].includes(code)) {
      throw new HttpError(401, "UNAUTHENTICATED", "The bearer token is invalid or expired");
    }
    throw new HttpError(503, "AUTH_UNAVAILABLE", "Authentication is unavailable");
  });
  if (!claims.email_verified && !claims.phone_number) {
    throw new HttpError(403, "VERIFICATION_REQUIRED", "Verify your email or phone before continuing");
  }
  return claims;
}

export async function authenticate(request: Request, scopeToRequestedBrand = true) {
  const claims = await verifyFirebaseIdentity(request);
  const database = getDatabase();
  const identity = await database.collection<{ userId: string }>("auth_identities")
    .findOne({ provider: "firebase", providerUid: claims.uid });
  if (!identity) return null;
  const account = await database.collection<Account>("users").findOne(
    { id: identity.userId, isDummy: false },
    { projection: { _id: 0, id: 1, role: 1, accountStatus: 1, ageVerified: 1, brandIds: 1 } },
  );
  if (!account || ["suspended", "deleted"].includes(account.accountStatus)) {
    throw new HttpError(403, "ACCOUNT_UNAVAILABLE", "This account is unavailable");
  }
  const brandId = requestedBrand(request);
  const brandIds = scopeBrandMembership(account.brandIds, brandId);
  if (brandId && !await database.collection("brands").findOne({ id: brandId, enabled: true }, { projection: { _id: 1 } })) {
    throw new HttpError(403, "BRAND_UNAVAILABLE", "This brand is unavailable");
  }
  return { ...account, brandIds: scopeToRequestedBrand ? brandIds : account.brandIds };
}

export async function hasInteractionAgeEligibility(db: Db, account: Pick<Account, "id" | "role" | "ageVerified">) {
  if (account.ageVerified) return true;
  if (account.role !== "customer" || db.databaseName !== "connecto_dev" || !developmentConsentEnabled()) return false;

  const now = new Date();
  const birthYear = now.getUTCFullYear() - 18;
  const month = now.getUTCMonth();
  const lastDay = new Date(Date.UTC(birthYear, month + 1, 0)).getUTCDate();
  const adultDate = new Date(Date.UTC(birthYear, month, Math.min(now.getUTCDate(), lastDay)));
  const [adult, policies] = await Promise.all([
    db.collection("users").findOne(
      { id: account.id, birthDate: { $type: "date", $lte: adultDate } },
      { projection: { _id: 1 } },
    ),
    db.collection("consents").distinct("policy", {
      userId: account.id,
      version: developmentConsentVersion,
      policy: { $in: ["terms_of_service", "privacy_notice"] },
    }),
  ]);
  return adult !== null && policies.length === 2;
}
export async function requireCallAccount(request: Request, scopeToRequestedBrand = true) {
  const account = await authenticate(request, scopeToRequestedBrand);
  if (!account) throw new HttpError(403, "ONBOARDING_REQUIRED", "Complete onboarding before calling");
  if (
    (account.role !== "customer" && account.role !== "host") ||
    account.accountStatus !== "active"
  ) {
    throw new HttpError(403, "CALL_FORBIDDEN", "This account cannot place or receive calls");
  }
  if (!await hasInteractionAgeEligibility(getDatabase(), account)) {
    throw new HttpError(403, "AGE_VERIFICATION_REQUIRED", "Complete age verification to call or chat");
  }
  return account;
}
