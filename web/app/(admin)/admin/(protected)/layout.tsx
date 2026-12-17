import type { ReactNode } from "react";
import { redirect } from "next/navigation";
import { getStaffAccess } from "../../../../src/server/modules/auth/admin";
import AdminNav from "./admin-nav";

export default async function AdminLayout({ children }: { children: ReactNode }) {
  const access = await getStaffAccess();
  if (!access) redirect("/admin/login");
  return (
    <div className="admin-shell">
      <aside className="admin-sidebar">
        <div className="admin-brand"><span aria-hidden="true">C</span> Connecto Admin</div>
        <AdminNav permissions={access.permissions} />
      </aside>
      <main className="admin-content">{children}</main>
    </div>
  );
}
