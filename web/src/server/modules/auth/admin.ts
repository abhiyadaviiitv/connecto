import "server-only";
import { cache } from "react";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { getDatabase } from "../../shared/db";
import { firebaseAuth } from "./firebase";
import { staffMfaRequired, staffPermissionsFor, type StaffPermission } from "./staff-access";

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

// Share verification across the layout and page within one render request.
export const getStaffAccess = cache(async function getStaffAccess() {
  const session = (await cookies()).get("connecto_admin_session")?.value;
  const projectId = process.env.FIREBASE_PROJECT_ID;
  if (!session || !projectId) return null;

  const claims = await firebaseAuth().verifySessionCookie(session, true).catch(() => null);
  if (!claims || (staffMfaRequired() && !claims.firebase.sign_in_second_factor)) return null;
  const adminId = await linkedAdminId(claims.uid);
  if (!adminId) return null;
  return { adminId, permissions: await staffPermissionsFor(getDatabase(), adminId) };
});

export async function getAdminId(permission: StaffPermission) {
  const access = await getStaffAccess();
  if (!access || !access.permissions.includes(permission)) return null;
  return access.adminId;
}

export async function requireAdmin(permission: StaffPermission) {
  const access = await getStaffAccess();
  if (!access) redirect("/admin/login");
  if (!access.permissions.includes(permission)) redirect("/admin?denied=1");
  return access.adminId;
}
