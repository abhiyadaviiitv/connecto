import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import { z } from "zod";
import { linkedAdminId } from "../../../../src/server/modules/auth/admin";
import { firebaseAuth } from "../../../../src/server/modules/auth/firebase";

function developmentLoginEnabled(host: string | null) {
  return process.env.NODE_ENV === "development" && process.env.MONGODB_DB === "connecto_dev" &&
    !!process.env.CONNECTO_DEV_STAFF_FIREBASE_API_KEY && /^(localhost|127\.0\.0\.1)(:\d+)?$/.test(host ?? "");
}

const credentials = z.object({ email: z.email().max(254), password: z.string().min(1).max(4096) });
const sessionLifetime = 60 * 60 * 1000;

async function signIn(form: FormData) {
  "use server";
  if (!developmentLoginEnabled((await headers()).get("host"))) redirect("/admin/login");
  const parsed = credentials.safeParse({ email: form.get("email"), password: form.get("password") });
  if (!parsed.success) redirect("/admin/login?failed=1");

  try {
    const url = new URL("https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword");
    url.searchParams.set("key", process.env.CONNECTO_DEV_STAFF_FIREBASE_API_KEY!);
    const response = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ ...parsed.data, returnSecureToken: true }),
      signal: AbortSignal.timeout(10_000),
    });
    if (!response.ok) throw new Error("Sign-in failed");
    const { idToken } = await response.json();
    if (typeof idToken !== "string") throw new Error("Missing ID token");
    const auth = firebaseAuth();
    const claims = await auth.verifyIdToken(idToken, true);
    const age = Math.floor(Date.now() / 1000) - claims.auth_time;
    if (!claims.email_verified || age < -30 || age > 300 || !await linkedAdminId(claims.uid)) {
      throw new Error("Staff access denied");
    }
    const session = await auth.createSessionCookie(idToken, { expiresIn: sessionLifetime });
    (await cookies()).set("connecto_admin_session", session, {
      httpOnly: true, sameSite: "strict", path: "/", maxAge: sessionLifetime / 1000,
    });
  } catch {
    redirect("/admin/login?failed=1");
  }
  redirect("/admin/host-reviews");
}

export default async function AdminLogin({ searchParams }: { searchParams: Promise<{ failed?: string }> }) {
  const enabled = developmentLoginEnabled((await headers()).get("host"));
  const { failed } = await searchParams;
  return (
    <main className="admin-login">
      <div className="admin-brand"><span aria-hidden="true">C</span> Connecto Admin</div>
      <h1>Staff sign-in</h1>
      {enabled ? (
        <form action={signIn} className="admin-login-form">
          <label>Test staff email <input name="email" type="email" autoComplete="username" maxLength={254} required /></label>
          <label>Password <input name="password" type="password" autoComplete="current-password" maxLength={4096} required /></label>
          {failed && <p role="alert">Could not sign in with this test staff account.</p>}
          <button type="submit">Sign in</button>
        </form>
      ) : <p>Staff sign-in is pending Firebase integration.</p>}
    </main>
  );
}
