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

export async function authenticate(request: Request) {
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
  return account;
}

export async function requireCallAccount(request: Request) {
  const account = await authenticate(request);
  if (!account) throw new HttpError(403, "ONBOARDING_REQUIRED", "Complete onboarding before calling");
  if (
    (account.role !== "customer" && account.role !== "host") ||
    account.accountStatus !== "active" || !account.ageVerified
  ) {
    throw new HttpError(403, "CALL_FORBIDDEN", "This account cannot place or receive calls");
  }
  return account;
}
