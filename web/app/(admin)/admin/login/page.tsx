import { AdminBrand, AdminIcon } from "../admin-ui";
import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import { z } from "zod";
import { linkedAdminId } from "../../../../src/server/modules/auth/admin";
import { firebaseAuth } from "../../../../src/server/modules/auth/firebase";
import { staffMfaRequired } from "../../../../src/server/modules/auth/staff-access";
import { recordAuditEvent } from "../../../../src/server/shared/audit";
import { getDatabase } from "../../../../src/server/shared/db";

function developmentLoginEnabled(host: string | null) {
  return process.env.NODE_ENV === "development" && process.env.MONGODB_DB === "connecto_dev" &&
    !!process.env.CONNECTO_DEV_STAFF_FIREBASE_API_KEY && /^(localhost|127\.0\.0\.1)(:\d+)?$/.test(host ?? "");
}

const credentials = z.object({
  email: z.email().max(254),
  password: z.string().min(1).max(4096),
  code: z.string().trim().regex(/^(?:\d{6})?$/),
});
const sessionLifetime = 60 * 60 * 1000;
const firstFactorResponse = z.object({
  idToken: z.string().optional(),
  mfaPendingCredential: z.string().optional(),
  mfaInfo: z.array(z.object({ mfaEnrollmentId: z.string(), totpInfo: z.unknown().optional() })).optional(),
});

async function identityRequest(path: string, body: object) {
  const url = new URL(path, "https://identitytoolkit.googleapis.com");
  url.searchParams.set("key", process.env.CONNECTO_DEV_STAFF_FIREBASE_API_KEY!);
  const response = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(10_000),
  });
  if (!response.ok) throw new Error("Sign-in failed");
  return response.json();
}

async function signIn(form: FormData) {
  "use server";
  if (!developmentLoginEnabled((await headers()).get("host"))) redirect("/admin/login");
  const parsed = credentials.safeParse({ email: form.get("email"), password: form.get("password"), code: form.get("code") ?? "" });
  if (!parsed.success) redirect("/admin/login?failed=1");

  try {
    const { email, password, code } = parsed.data;
    const first = firstFactorResponse.parse(await identityRequest("/v1/accounts:signInWithPassword", {
      email, password, returnSecureToken: true,
    }));
    let { idToken } = first;
    if (typeof first.mfaPendingCredential === "string") {
      const enrollment = first.mfaInfo?.find((entry) => entry.totpInfo);
      if (!code || !enrollment) throw new Error("Authenticator code required");
      ({ idToken } = await identityRequest("/v2/accounts/mfaSignIn:finalize", {
        mfaPendingCredential: first.mfaPendingCredential,
        mfaEnrollmentId: enrollment.mfaEnrollmentId,
        totpVerificationInfo: { verificationCode: code },
      }));
    }
    if (typeof idToken !== "string") throw new Error("Missing ID token");
    const auth = firebaseAuth();
    const claims = await auth.verifyIdToken(idToken, true);
    const age = Math.floor(Date.now() / 1000) - claims.auth_time;
    const adminId = await linkedAdminId(claims.uid);
    const secondFactor = !!claims.firebase.sign_in_second_factor;
    if (!claims.email_verified || age < -30 || age > 300 || !adminId || (staffMfaRequired() && !secondFactor)) {
      throw new Error("Staff access denied");
    }
    const session = await auth.createSessionCookie(idToken, { expiresIn: sessionLifetime });
    const db = getDatabase();
    await db.client.withSession((auditSession) => recordAuditEvent(db, auditSession, {
      actorId: adminId, action: "staff_sign_in", targetType: "staff_account", targetId: adminId,
      createdAt: new Date(), metadata: { secondFactor },
    }));
    (await cookies()).set("connecto_admin_session", session, {
      httpOnly: true, sameSite: "strict", path: "/", maxAge: sessionLifetime / 1000,
    });
  } catch {
    redirect("/admin/login?failed=1");
  }
  redirect("/admin");
}

export default async function AdminLogin({ searchParams }: { searchParams: Promise<{ failed?: string }> }) {
  const enabled = developmentLoginEnabled((await headers()).get("host"));
  const { failed } = await searchParams;
  const mfaRequired = staffMfaRequired();
  const codeInput = <label>Authenticator code <input name="code" inputMode="numeric" autoComplete="one-time-code" pattern="[0-9]{6}" maxLength={6} required={mfaRequired} /></label>;
  return (
    <main className="admin-auth">
      <div className="admin-auth-inner">
        <AdminBrand />
        <section className="admin-login" aria-labelledby="staff-sign-in">
          <header className="admin-page-header">
            <span className="admin-metric-icon"><AdminIcon name="lock" /></span>
            <h1 id="staff-sign-in">Staff sign-in</h1>
            {enabled && <p>Use your test staff account to access the dashboard.</p>}
          </header>
          {enabled ? (
            <form action={signIn} className="admin-login-form">
              <label>Test staff email <input name="email" type="email" autoComplete="username" maxLength={254} required /></label>
              <label>Password <input name="password" type="password" autoComplete="current-password" maxLength={4096} required /></label>
              {mfaRequired ? codeInput : (
                <details className="admin-mfa">
                  <summary>Use an authenticator code</summary>
                  <p>Enter the six-digit code from your authenticator app if you enrolled this account.</p>
                  {codeInput}
                </details>
              )}
              {failed && <p role="alert">Could not sign in with this test staff account.</p>}
              <button type="submit">Sign in</button>
            </form>
          ) : <p role="status" className="admin-notice">Staff sign-in is unavailable in this environment.</p>}
        </section>
      </div>
    </main>
  );
}
