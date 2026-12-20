import { randomUUID } from "node:crypto";
import { MongoServerError, type Db } from "mongodb";
import { HttpError } from "../../shared/http-error";
import { validateOnboarding } from "./policy";

type VerifiedApplicant = {
  firebaseUid: string;
  displayName: string;
  verifiedPhone?: string;
  brandIds: string[];
};

// The caller supplies the verified UID and server-assigned brands separately from the request body.
export async function createOnboardingAccount(
  db: Db,
  applicant: VerifiedApplicant,
  input: unknown,
  publishedConsentVersion: string | null,
) {
  const { application, birthDate, consent, contactPhone } = validateOnboarding(input, publishedConsentVersion);
  const createdAt = consent.acceptedAt;
  const identity = { provider: "firebase", providerUid: applicant.firebaseUid };
  const identities = db.collection("auth_identities");
  const alreadyLinked = () => new HttpError(409, "ACCOUNT_ALREADY_LINKED", "This identity already has a Connecto account");
  const account = {
    id: randomUUID(),
    role: application.type,
    accountStatus: application.type === "host" ? "pending" as const : "active" as const,
    ageVerified: false,
    brandIds: applicant.brandIds,
  };

  try {
    await db.client.withSession((session) => session.withTransaction(async () => {
      if (await identities.findOne(identity, { session })) throw alreadyLinked();

      await identities.insertOne({ ...identity, id: randomUUID(), userId: account.id, createdAt }, { session });
      await db.collection("users").insertOne({
        ...account, birthDate,
        ...(applicant.verifiedPhone ? { phone: applicant.verifiedPhone } : {}),
        ...(contactPhone ? { contactPhone } : {}),
        displayName: applicant.displayName, isDummy: false, createdAt,
      }, { session });
      await db.collection("consents").insertMany(consent.policies.map((policy) => ({
        id: randomUUID(), userId: account.id, policy, version: consent.version, acceptedAt: createdAt, createdAt,
      })), { session });

      if (application.type === "host") {
        await db.collection("verification_reviews").insertOne({
          id: randomUUID(), userId: account.id, createdAt, kind: "host",
          status: application.approvalStatus, evidenceMediaIds: [],
        }, { session });
      }
    }));
  } catch (error) {
    if (error instanceof MongoServerError && error.code === 11000 && await identities.findOne(identity)) {
      throw alreadyLinked();
    }
    throw error;
  }
  return account;
}
