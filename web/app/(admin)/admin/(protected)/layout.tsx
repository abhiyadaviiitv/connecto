import type { ReactNode } from "react";
import AdminNav from "./admin-nav";

export default function AdminLayout({ children }: { children: ReactNode }) {
  return (
    <div className="admin-shell">
      <aside className="admin-sidebar">
        <div className="admin-brand"><span aria-hidden="true">C</span> Connecto Admin</div>
        <AdminNav />
      </aside>
      <main className="admin-content">{children}</main>
    </div>
  );
}
