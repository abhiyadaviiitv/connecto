import { developmentConsentEnabled } from "../../../src/server/modules/onboarding/policy";

const drafts: Record<string, string> = {
  terms: `Connecto Terms of Service
Development draft — for testing only

Connecto is an 18+ social conversation platform. Customers can request chat, audio, or video conversations with approved hosts. A host can accept or decline a request. Host applicants must complete onboarding and receive approval before offering sessions.

Use accurate account information and treat other users respectfully. Harassment, threats, impersonation, fraud, and sharing another person’s private information without permission are prohibited. Do not record, screenshot, or redistribute a private conversation without the other participant’s permission. Users can end a conversation and report or block another account where those controls are available.

When paid sessions are enabled, Connecto shows the applicable rate before the customer requests a session. Charges follow the rate agreed for that session. This development build is for testing with test accounts and test funds only.`,
  privacy: `Connecto Privacy Notice
Development draft — for testing only

Connecto uses account information such as your email or phone number to sign you in. During onboarding, it uses your date of birth to check age eligibility and records the policy version and time associated with your acknowledgment or acceptance. Host applicants provide information for their application and review.

Connecto uses Firebase for authentication, MongoDB for app records, and Agora for live audio and video. The Android masked-video prototype processes the camera image on the device before transmitting the processed feed. Session records, messages and attachments you choose to send, reports, and payment records may be handled as part of their respective features. Use fictional profile and applicant information during testing.`,
};

export const dynamic = "force-dynamic";

export async function GET(_request: Request, context: { params: Promise<{ document: string }> }) {
  const { document } = await context.params;
  if (!developmentConsentEnabled() || !Object.hasOwn(drafts, document)) {
    return new Response(null, { status: 404 });
  }
  return new Response(drafts[document], {
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      "Cache-Control": "no-store",
      "X-Robots-Tag": "noindex, nofollow",
    },
  });
}
