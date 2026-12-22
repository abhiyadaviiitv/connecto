import "server-only";
import { cache } from "react";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { getDatabase } from "../../shared/db";
import { firebaseAuth } from "./firebase";
import { linkedStaffId, staffAccessForIdentity, staffMfaRequired, type StaffPermission } from "./staff-access";

export async function linkedAdminId(uid: string) {
  return linkedStaffId(getDatabase(), uid);
}

// Share verification across the layout and page within one render request.
export const getStaffAccess = cache(async function getStaffAccess() {
  const session = (await cookies()).get("connecto_admin_session")?.value;
  const projectId = process.env.FIREBASE_PROJECT_ID;
  if (!session || !projectId) return null;

  const claims = await firebaseAuth().verifySessionCookie(session, true).catch(() => null);
  if (!claims || (staffMfaRequired() && !claims.firebase.sign_in_second_factor)) return null;
  return staffAccessForIdentity(getDatabase(), claims.uid);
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
