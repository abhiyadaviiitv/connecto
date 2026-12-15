import "server-only";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { getDatabase } from "../../shared/db";
import { firebaseAuth } from "./firebase";

export async function linkedAdminId(uid: string) {
  const database = getDatabase();
  const identity = await database.collection<{ userId: string }>("auth_identities")
    .findOne({ provider: "firebase", providerUid: uid });
  if (!identity) return null;
  const admin = await database.collection<{ id: string }>("users").findOne({
    id: identity.userId, role: "admin", accountStatus: "active", isDummy: false,
  }, { projection: { id: 1 } });
  return admin?.id ?? null;
}

export async function getAdminId() {
  const session = (await cookies()).get("connecto_admin_session")?.value;
  const projectId = process.env.FIREBASE_PROJECT_ID;
  if (!session || !projectId) return null;

  const claims = await firebaseAuth().verifySessionCookie(session, true).catch(() => null);
  if (!claims) return null;

  return linkedAdminId(claims.uid);
}

export async function requireAdmin() {
  const id = await getAdminId();
  if (!id) redirect("/admin/login");
  return id;
}
