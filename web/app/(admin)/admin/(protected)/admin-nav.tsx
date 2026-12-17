"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

const links = [
  { href: "/admin", label: "Overview" },
  { href: "/admin/accounts", label: "Accounts" },
  { href: "/admin/host-reviews", label: "Host applications" },
  { href: "/admin/moderation", label: "Moderation" },
  { href: "/admin/withdrawals", label: "Withdrawals" },
  { href: "/admin/pricing", label: "Pricing" },
  { href: "/admin/payments", label: "Payments" },
  { href: "/admin/reconciliation", label: "Reconciliation" },
  { href: "/admin/audit", label: "Audit log" },
];

export default function AdminNav() {
  const pathname = usePathname();
  return (
    <nav aria-label="Admin">
      {links.map(({ href, label }) => (
        <Link key={href} href={href} aria-current={pathname === href ? "page" : undefined}>
          {label}
        </Link>
      ))}
    </nav>
  );
}
