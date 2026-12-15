import assert from "node:assert/strict";
import test from "node:test";
import { developmentConsentVersion, initialConsentVersion, validateOnboarding } from "../src/server/modules/onboarding/policy";

const now = new Date("2026-12-08T12:00:00Z");
const consent = {
  version: initialConsentVersion,
  termsAccepted: true,
  privacyAccepted: true,
  processingAccepted: true,
};
const input = { birthDate: "2008-12-08", accountType: "customer", consent };

test("development consent records Terms and Privacy Notice with a distinct version and timestamp", () => {
  const draft = { ...input, consent: { version: developmentConsentVersion, termsAccepted: true, privacyAccepted: true } };
  assert.deepEqual(validateOnboarding(draft, developmentConsentVersion, now).consent, {
    version: developmentConsentVersion,
    policies: ["terms_of_service", "privacy_notice"],
    acceptedAt: now,
  });
  for (const field of ["termsAccepted", "privacyAccepted"]) {
    assert.throws(() => validateOnboarding({ ...draft, consent: { ...draft.consent, [field]: false } }, developmentConsentVersion, now), {
      code: "INVALID_ONBOARDING",
    });
  }
});

test("an applicant is eligible on their eighteenth birthday", () => {
  const result = validateOnboarding(input, initialConsentVersion, now);
  assert.equal(result.birthDate.toISOString(), "2008-12-08T00:00:00.000Z");
  assert.deepEqual(result.application, { type: "customer" });
  assert.deepEqual(result.consent, {
    version: initialConsentVersion,
    policies: ["terms_of_service", "privacy_policy", "personal_information_processing"],
    acceptedAt: now,
  });
});

test("underage customers and hosts are rejected", () => {
  for (const accountType of ["customer", "host"]) {
    assert.throws(
      () => validateOnboarding({ ...input, birthDate: "2008-12-09", accountType }, initialConsentVersion, now),
      { code: "MINIMUM_AGE_REQUIRED" },
    );
  }
});

test("invalid and future birth dates are rejected", () => {
  assert.throws(() => validateOnboarding({ ...input, birthDate: "2007-02-29" }, initialConsentVersion, now), {
    code: "INVALID_ONBOARDING",
  });
  assert.throws(() => validateOnboarding({ ...input, birthDate: "2026-12-09" }, initialConsentVersion, now), {
    code: "INVALID_BIRTH_DATE",
  });
});

test("all three consents must match the published policy", () => {
  for (const field of ["termsAccepted", "privacyAccepted", "processingAccepted"]) {
    assert.throws(() => validateOnboarding({ ...input, consent: { ...consent, [field]: false } }, initialConsentVersion, now), {
      code: "INVALID_ONBOARDING",
    });
  }
  assert.throws(() => validateOnboarding(input, "connecto-consent-v2.0.0", now), {
    code: "CONSENT_VERSION_CHANGED",
  });
  assert.throws(() => validateOnboarding(input, null, now), { code: "CONSENT_UNAVAILABLE" });
});

test("host applications start pending and clients cannot submit approval", () => {
  const host = { ...input, accountType: "host" };
  assert.deepEqual(validateOnboarding(host, initialConsentVersion, now).application, {
    type: "host", approvalStatus: "pending",
  });
  assert.throws(() => validateOnboarding({ ...host, approvalStatus: "approved" }, initialConsentVersion, now), {
    code: "INVALID_ONBOARDING",
  });
});
