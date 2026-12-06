import "server-only";
import { getApp, getApps, initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { getDatabase } from "../../shared/db";

export async function requireAdmin() {
  const session = (await cookies()).get("connecto_admin_session")?.value;
  const projectId = process.env.FIREBASE_PROJECT_ID;
  if (!session || !projectId) redirect("/admin/login");

  const app = getApps().length ? getApp() : initializeApp({ projectId });
  const claims = await getAuth(app).verifySessionCookie(session, true).catch(() => null);
  if (!claims) redirect("/admin/login");

  const database = getDatabase();
  const identity = await database.collection<{ userId: string }>("auth_identities")
    .findOne({ provider: "firebase", providerUid: claims.uid });
  if (!identity) redirect("/admin/login");

  const admin = await database.collection("users").findOne({
    id: identity.userId,
    role: "admin",
    accountStatus: "active",
    isDummy: false,
  }, { projection: { id: 1 } });
  if (!admin) redirect("/admin/login");
}
