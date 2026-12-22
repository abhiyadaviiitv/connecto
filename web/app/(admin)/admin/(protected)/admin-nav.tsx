"use client";

import Link, { useLinkStatus } from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useRef, useState, type ReactNode } from "react";
import type { StaffPermission } from "../../../../src/server/modules/auth/staff-access";
import { BrandMark } from "../../../brand-mark";
import { AdminBrand, AdminIcon, type IconName } from "../admin-ui";

type AdminLink = [href: string, label: string, icon: IconName, permission?: StaffPermission];
const groups: { label: string; links: AdminLink[] }[] = [
  { label: "Workspace", links: [
    ["/admin", "Overview", "dashboard"],
    ["/admin/accounts", "Accounts", "users", "accounts.read"],
    ["/admin/host-reviews", "Host applications", "clipboard", "hosts.review"],
    ["/admin/moderation", "Moderation", "shield", "reports.review"],
    ["/admin/support", "Support tickets", "clipboard", "support.manage"],
  ] },
  { label: "Finance", links: [
    ["/admin/pricing", "Pricing", "tag", "finance.read"],
    ["/admin/payments", "Payments", "card", "finance.read"],
    ["/admin/reconciliation", "Call reconciliation", "chart", "finance.read"],
    ["/admin/withdrawals", "Withdrawals", "wallet", "withdrawals.review"],
  ] },
  { label: "Governance", links: [
    ["/admin/privacy", "Privacy requests", "lock", "privacy.review"],
    ["/admin/content", "Content management", "file", "content.manage"],
    ["/admin/audit", "Audit log", "history", "audit.read"],
  ] },
];

function NavigationStatus() {
  const { pending } = useLinkStatus();
  return pending ? <span className="admin-nav-pending" role="status">Loading</span> : null;
}

export default function AdminShell({ permissions, children }: {
  permissions: StaffPermission[];
  children: ReactNode;
}) {
  const pathname = usePathname();
  const router = useRouter();
  const prefetched = useRef(new Set<string>());
  function warm(href: string) {
    if (href === pathname || prefetched.current.has(href)) return;
    prefetched.current.add(href);
    router.prefetch(href, { onInvalidate: () => prefetched.current.delete(href) });
  }
  const [collapsed, setCollapsed] = useState(false);
  const [mobileOpen, setMobileOpen] = useState(false);
  const current = groups.flatMap(({ links }) => links).find(([href]) => href === pathname);

  return (
    <div className="admin-shell" data-collapsed={collapsed} data-menu-open={mobileOpen}>
      <a className="admin-skip" href="#admin-main">Skip to content</a>
      <aside className="admin-sidebar" id="admin-sidebar">
        <Link href="/admin" className="admin-brand-link" onClick={() => setMobileOpen(false)}><AdminBrand /></Link>
        <nav aria-label="Admin navigation">
          {groups.map(({ label, links }) => {
            const visible = links.filter(([, , , permission]) => !permission || permissions.includes(permission));
            return visible.length > 0 && (
              <div className="admin-nav-group" key={label}>
                <p>{label}</p>
                {visible.map(([href, title, icon]) => (
                  <Link key={href} href={href} prefetch={false} onMouseEnter={() => warm(href)} onFocus={() => warm(href)} aria-current={pathname === href ? "page" : undefined}
                    aria-label={title} title={collapsed ? title : undefined} onClick={() => setMobileOpen(false)}>
                    <AdminIcon name={icon} /><span>{title}</span><NavigationStatus />
                  </Link>
                ))}
              </div>
            );
          })}
        </nav>
        <div className="admin-sidebar-footer"><AdminIcon name="lock" /><span>Staff workspace</span></div>
      </aside>
      <header className="admin-topbar">
        <button className="admin-icon-button admin-desktop-toggle" type="button" aria-controls="admin-sidebar"
          aria-label={collapsed ? "Expand sidebar" : "Collapse sidebar"} onClick={() => setCollapsed(!collapsed)}>
          <AdminIcon name="sidebar" />
        </button>
        <button className="admin-icon-button admin-mobile-toggle" type="button" aria-controls="admin-sidebar"
          aria-expanded={mobileOpen} aria-label={mobileOpen ? "Close navigation" : "Open navigation"} onClick={() => setMobileOpen(!mobileOpen)}>
          <AdminIcon name={mobileOpen ? "close" : "menu"} />
        </button>
        <nav className="admin-breadcrumb" aria-label="Breadcrumb">
          <Link href="/admin" onClick={() => setMobileOpen(false)}>
            <BrandMark className="admin-brand-icon admin-breadcrumb-logo" />
            <span>Admin</span>
          </Link>
          <AdminIcon name="chevron" />
          <span aria-current="page">{current?.[1] ?? "Staff workspace"}</span>
        </nav>
      </header>
      <main className="admin-content" id="admin-main" tabIndex={-1}><div className="admin-route" key={pathname}>{children}</div></main>
    </div>
  );
}
