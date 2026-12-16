import type { ReactNode } from "react";
import Link from "next/link";

export default function AdminLayout({ children }: { children: ReactNode }) {
  return (
    <div className="admin-shell">
      <aside className="admin-sidebar">
        <p>Connecto Admin</p>
        <nav aria-label="Admin">
          <Link href="/admin">Overview</Link>
          <Link href="/admin/host-reviews">Host applications</Link>
          <Link href="/admin/withdrawals">Withdrawals</Link>
        </nav>
      </aside>
      <main className="admin-content">{children}</main>
    </div>
  );
}
