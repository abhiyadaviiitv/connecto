import "dotenv/config";
import { developmentConsentVersion } from "../src/server/modules/onboarding/policy";
import { readEnvironment } from "../src/server/shared/env";

const failures: string[] = [];
try {
  const { MONGODB_DB } = readEnvironment();
  if (MONGODB_DB === "connecto_dev" || MONGODB_DB.startsWith("ct_release_")) {
    failures.push("Use the designated release database instead of a development or rehearsal database.");
  }
} catch {
  failures.push("Set MONGODB_URI and a valid MONGODB_DB.");
}

for (const name of [
  "FIREBASE_PROJECT_ID", "AGORA_APP_ID", "AGORA_APP_CERTIFICATE", "AGORA_CHAT_REST_HOST",
  "AGORA_RTC_WEBHOOK_SECRET", "ONBOARDING_BRAND_ID", "ONBOARDING_CONSENT_VERSION",
]) {
  if (!process.env[name]?.trim()) failures.push(`Set ${name}.`);
}
for (const name of ["ONBOARDING_TERMS_URL", "ONBOARDING_PRIVACY_URL"]) {
  const url = URL.parse(process.env[name] ?? "");
  if (url?.protocol !== "https:" || url.username || url.password || url.pathname.startsWith("/dev-policies/")) {
    failures.push(`Set ${name} to the published HTTPS policy.`);
  }
}
for (const name of ["CONNECTO_SANDBOX_RECHARGE", "CONNECTO_DEV_DISCOVERY_FIXTURES"]) {
  if (process.env[name] === "true") failures.push(`Disable ${name}.`);
}
for (const name of ["CONNECTO_DEV_STAFF_FIREBASE_API_KEY", "FIREBASE_AUTH_EMULATOR_HOST"]) {
  if (process.env[name]) failures.push(`Remove ${name} from the release environment.`);
}
if (process.env.ONBOARDING_CONSENT_VERSION === developmentConsentVersion) {
  failures.push("Use the version of the approved release policies.");
}

if (failures.length) {
  for (const failure of failures) console.error(failure);
  process.exitCode = 1;
} else {
  console.info("Release configuration checks passed. Provider connectivity and release acceptance are separate checks.");
}
