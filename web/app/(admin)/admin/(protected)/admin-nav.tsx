"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import type { StaffPermission } from "../../../../src/server/modules/auth/staff-access";

const links: { href: string; label: string; permission?: StaffPermission }[] = [
  { href: "/admin", label: "Overview" },
  { href: "/admin/accounts", label: "Accounts", permission: "accounts.read" },
  { href: "/admin/host-reviews", label: "Host applications", permission: "hosts.review" },
  { href: "/admin/moderation", label: "Moderation", permission: "reports.review" },
  { href: "/admin/withdrawals", label: "Withdrawals", permission: "withdrawals.review" },
  { href: "/admin/pricing", label: "Pricing", permission: "finance.read" },
  { href: "/admin/payments", label: "Payments", permission: "finance.read" },
  { href: "/admin/reconciliation", label: "Reconciliation", permission: "finance.read" },
  { href: "/admin/audit", label: "Audit log", permission: "audit.read" },
  { href: "/admin/content", label: "Content", permission: "content.manage" },
  { href: "/admin/privacy", label: "Privacy requests", permission: "privacy.review" },
];

export default function AdminNav({ permissions }: { permissions: StaffPermission[] }) {
  const pathname = usePathname();
  return (
    <nav aria-label="Admin">
      {links.filter(({ permission }) => !permission || permissions.includes(permission)).map(({ href, label }) => (
        <Link key={href} href={href} aria-current={pathname === href ? "page" : undefined}>
          {label}
        </Link>
      ))}
    </nav>
  );
}
