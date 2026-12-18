import type { ReactNode } from "react";
import { redirect } from "next/navigation";
import { getStaffAccess } from "../../../../src/server/modules/auth/admin";
import AdminShell from "./admin-nav";

export default async function AdminLayout({ children }: { children: ReactNode }) {
  const access = await getStaffAccess();
  if (!access) redirect("/admin/login");
  return <AdminShell permissions={access.permissions}>{children}</AdminShell>;
}
