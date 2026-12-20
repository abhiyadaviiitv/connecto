import { z } from "zod";
import { HttpError } from "../../shared/http-error";

export const initialConsentVersion = "connecto-consent-v1.0.0";
export const developmentConsentVersion = "connecto-consent-dev-v1";

export function developmentConsentEnabled() {
  return process.env.NODE_ENV === "development" &&
    process.env.MONGODB_DB === "connecto_dev" &&
    process.env.ONBOARDING_CONSENT_VERSION === developmentConsentVersion;
}

const onboardingInput = z.strictObject({
  birthDate: z.iso.date(),
  contactPhone: z.string().trim().regex(/^\+[1-9]\d{6,14}$/).optional(),
  accountType: z.enum(["customer", "host"]),
  consent: z.strictObject({
    version: z.string(),
    termsAccepted: z.literal(true),
    privacyAccepted: z.literal(true),
    processingAccepted: z.literal(true).optional(),
  }),
});

export function ageOnUtcDate(birthDate: Date, now: Date) {
  const month = now.getUTCMonth();
  const birthMonth = birthDate.getUTCMonth();
  const birthdayPassed = month > birthMonth || (month === birthMonth && now.getUTCDate() >= birthDate.getUTCDate());
  return now.getUTCFullYear() - birthDate.getUTCFullYear() - (birthdayPassed ? 0 : 1);
}

export function validateOnboarding(
  input: unknown,
  publishedConsentVersion: string | null,
  now = new Date(),
) {
  if (!publishedConsentVersion) {
    throw new HttpError(503, "CONSENT_UNAVAILABLE", "The consent policy is unavailable");
  }

  const result = onboardingInput.safeParse(input);
  if (!result.success) {
    throw new HttpError(400, "INVALID_ONBOARDING", "Provide a valid birth date and all required consents");
  }

  const { birthDate, accountType, consent, contactPhone } = result.data;
  if (consent.version !== publishedConsentVersion) {
    throw new HttpError(409, "CONSENT_VERSION_CHANGED", "Review the current consent policy before continuing");
  }
  const development = publishedConsentVersion === developmentConsentVersion;
  if (!development && !consent.processingAccepted) {
    throw new HttpError(400, "INVALID_ONBOARDING", "Accept the required personal information processing consent");
  }

  const date = new Date(birthDate + "T00:00:00.000Z");
  const age = ageOnUtcDate(date, now);

  if (date.getUTCFullYear() === 0 || age < 0) {
    throw new HttpError(400, "INVALID_BIRTH_DATE", "Provide a valid birth date");
  }
  if (age < 18) {
    throw new HttpError(403, "MINIMUM_AGE_REQUIRED", "You must be at least 18 to continue");
  }

  return {
    birthDate: date, contactPhone,
    application: accountType === "host"
      ? { type: "host", approvalStatus: "pending" } as const
      : { type: "customer" } as const,
    consent: {
      version: publishedConsentVersion,
      policies: development
        ? ["terms_of_service", "privacy_notice"] as const
        : ["terms_of_service", "privacy_policy", "personal_information_processing"] as const,
      acceptedAt: now,
    },
  };
}
