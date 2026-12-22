import { AdminIcon, AdminMetric, AdminSkeleton } from "../admin-ui";
import Link from "next/link";
import { Suspense } from "react";
import type { StaffPermission } from "../../../../src/server/modules/auth/staff-access";
import { redirect } from "next/navigation";
import { getStaffAccess } from "../../../../src/server/modules/auth/admin";
import { listHostReviews } from "../../../../src/server/modules/verification/host-review";
import { listWithdrawals } from "../../../../src/server/modules/withdrawals/review";
import { getDatabase } from "../../../../src/server/shared/db";
import { operationalMetrics } from "../../../../src/server/modules/admin/operations";

export default async function AdminHome({ searchParams }: { searchParams: Promise<{ denied?: string }> }) {
  const access = await getStaffAccess();
  if (!access) redirect("/admin/login");
  const { denied } = await searchParams;
  return (
    <section className="admin-overview">
      <header className="admin-page-header">
        <h1>Dashboard overview</h1>
        <p>Review pending host applications and withdrawal requests.</p>
      </header>
      {denied === "1" && <p role="alert">Your staff role does not have permission to open that page.</p>}
      <Suspense fallback={<AdminSkeleton label="Loading dashboard figures" />}>
        <DashboardData permissions={access.permissions} />
      </Suspense>
    </section>
  );
}

async function DashboardData({ permissions }: { permissions: StaffPermission[] }) {
  const db = getDatabase();
  const [hosts, withdrawals, metrics] = await Promise.all([
    permissions.includes("hosts.review") ? listHostReviews(db, "pending", 1, 5) : null,
    permissions.includes("withdrawals.review") ? listWithdrawals(db, "pending", 1, 5) : null,
    operationalMetrics(db, permissions),
  ]);
  const queues = [
    ...(hosts ? [{ title: "Host applications", href: "/admin/host-reviews", count: hosts.reviews.length, more: hosts.hasNextPage }] : []),
    ...(withdrawals ? [{ title: "Withdrawals", href: "/admin/withdrawals", count: withdrawals.withdrawals.length, more: withdrawals.hasNextPage }] : []),
  ];
  const pending = [
    ...(hosts?.reviews ?? []).map((row) => ({
      id: `host-${row.id}`, name: row.displayName, type: "Host application",
      href: "/admin/host-reviews", date: row.createdAt,
    })),
    ...(withdrawals?.withdrawals ?? []).map((row) => ({
      id: `withdrawal-${row.id}`, name: row.hostName, type: row.demo ? "Demo withdrawal" : "Withdrawal",
      href: "/admin/withdrawals", date: row.createdAt,
    })),
  ].sort((a, b) => b.date.getTime() - a.date.getTime()).slice(0, 5);
  const dateFormat = new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeZone: "Asia/Kolkata" });
  return (
    <>
      {metrics.length > 0 && <dl className="admin-overview-grid admin-metrics">
        {metrics.map(({ label, value }) => (
          <AdminMetric key={label} label={label} value={value.toLocaleString("en-IN")}
            icon={label === "Open reports" ? "shield" : "users"} />
        ))}
      </dl>}
      {queues.length > 0 && <div className="admin-overview-grid">
        {queues.map(({ title, href, count, more }) => (
          <article className="admin-queue" key={href}>
            <h2><AdminIcon name={href === "/admin/withdrawals" ? "wallet" : "clipboard"} />{title}</h2>
            <p><strong>{count}{more ? "+" : ""}</strong> pending</p>
            <Link href={href}>Open {title.toLowerCase()}</Link>
          </article>
        ))}
      </div>}
      <section className="admin-queue admin-activity">
        <h2>Recent pending requests</h2>
        {pending.length === 0 ? <p>There are no requests waiting for review.</p> : (
          <div className="admin-table-wrap">
            <table className="admin-table" aria-label="Recent pending requests">
              <thead><tr><th scope="col">Host</th><th scope="col">Request</th><th scope="col">Submitted</th></tr></thead>
              <tbody>{pending.map((row) => (
                <tr key={row.id}>
                  <td>{row.name}</td>
                  <td><Link href={row.href}>{row.type}</Link></td>
                  <td>{dateFormat.format(row.date)}</td>
                </tr>
              ))}</tbody>
            </table>
          </div>
        )}
      </section>
    </>
  );
}
