import type { Db, Document } from "mongodb";

export const staffPermissions = [
  "accounts.read", "hosts.review", "reports.review", "withdrawals.review",
  "finance.read", "pricing.write", "payments.write", "audit.read", "content.manage", "audit.export", "privacy.review", "support.manage",
] as const;
export type StaffPermission = typeof staffPermissions[number];

const activeStaff = { role: "admin", accountStatus: "active", isDummy: false };
const assignedRoles = {
  $lookup: {
    from: "staff_assignments", localField: "id", foreignField: "userId", as: "assignments",
    pipeline: [
      { $lookup: { from: "staff_roles", localField: "roleId", foreignField: "id", as: "roles",
        pipeline: [{ $project: { _id: 0, permissionKeys: 1 } }] } },
      { $project: { _id: 0, roles: 1 } },
    ],
  },
};

type Assignments = { roles: { permissionKeys: string[] }[] }[];

function permissionsFor(db: Db, assignments: Assignments) {
  if (assignments.length === 0 && process.env.NODE_ENV === "development" && db.databaseName === "connecto_dev") {
    return [...staffPermissions];
  }
  const assigned = new Set(assignments.flatMap(({ roles }) => roles.flatMap(({ permissionKeys }) => permissionKeys)));
  return staffPermissions.filter((permission) => assigned.has(permission));
}

function staffIdentity(firebaseUid: string): Document[] {
  return [
    { $match: { provider: "firebase", providerUid: firebaseUid } },
    { $limit: 1 },
    { $lookup: {
      from: "users", localField: "userId", foreignField: "id", as: "staff",
      pipeline: [{ $match: activeStaff }, { $project: { _id: 0, id: 1 } }],
    } },
    { $unwind: "$staff" },
    { $replaceWith: "$staff" },
  ];
}

export async function linkedStaffId(db: Db, firebaseUid: string) {
  const row = await db.collection("auth_identities").aggregate<{ id: string }>(staffIdentity(firebaseUid)).next();
  return row?.id ?? null;
}

export async function staffAccessForIdentity(db: Db, firebaseUid: string) {
  const row = await db.collection("auth_identities").aggregate<{ id: string; assignments: Assignments }>([
    ...staffIdentity(firebaseUid),
    assignedRoles,
  ]).next();
  return row ? { adminId: row.id, permissions: permissionsFor(db, row.assignments) } : null;
}

export async function staffPermissionsFor(db: Db, adminId: string): Promise<StaffPermission[]> {
  const rows = await db.collection("staff_assignments").aggregate<Assignments[number]>(
    [{ $match: { userId: adminId } }, ...assignedRoles.$lookup.pipeline],
  ).toArray();
  return permissionsFor(db, rows);
}

export function staffMfaRequired() {
  return process.env.NODE_ENV === "production" || process.env.CONNECTO_STAFF_REQUIRE_MFA === "true";
}
