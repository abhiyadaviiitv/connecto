import type { Db } from "mongodb";

export const staffPermissions = [
  "accounts.read", "hosts.review", "reports.review", "withdrawals.review",
  "finance.read", "pricing.write", "payments.write", "audit.read", "content.manage", "audit.export", "privacy.review", "support.manage",
] as const;
export type StaffPermission = typeof staffPermissions[number];

export async function staffPermissionsFor(db: Db, adminId: string): Promise<StaffPermission[]> {
  const assignments = await db.collection<{ roleId: string }>("staff_assignments")
    .find({ userId: adminId }, { projection: { _id: 0, roleId: 1 } }).toArray();
  if (assignments.length === 0) {
    return process.env.NODE_ENV === "development" && db.databaseName === "connecto_dev"
      ? [...staffPermissions] : [];
  }
  const roles = await db.collection<{ permissionKeys: string[] }>("staff_roles")
    .find({ id: { $in: assignments.map(({ roleId }) => roleId) } }, { projection: { _id: 0, permissionKeys: 1 } }).toArray();
  const assigned = new Set(roles.flatMap(({ permissionKeys }) => permissionKeys));
  return staffPermissions.filter((permission) => assigned.has(permission));
}

export function staffMfaRequired() {
  return process.env.NODE_ENV === "production" || process.env.CONNECTO_STAFF_REQUIRE_MFA === "true";
}
