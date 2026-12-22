import type { ReactNode } from "react";
import { BrandMark } from "../../brand-mark";

const icons = {
  dashboard: "M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z",
  users: "M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2m20 0v-2a4 4 0 0 0-3-4M13 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0Zm4-4a4 4 0 0 1 0 8",
  clipboard: "M9 5H5v16h14V5h-4M9 3h6v4H9zm0 9h6m-6 4h6",
  shield: "M12 22s8-4 8-11V5l-8-3-8 3v6c0 7 8 11 8 11zm0-15v5m0 4h.01",
  tag: "M3 3h8l10 10-8 8L3 11zm4.5 4.5h.01",
  card: "M3 5h18v14H3zm0 5h18M7 15h4",
  chart: "M4 3v18h17M8 16l4-5 4 2 5-7",
  wallet: "M19 8V5H5a2 2 0 0 0-2 2m0 0a2 2 0 0 0 2 2h16v11H5a2 2 0 0 1-2-2zm18 5h-6v5h6m-3-2.5h.01",
  lock: "M5 10h14v11H5zm3 0V7a4 4 0 0 1 8 0v3m-4 5v2",
  file: "M6 3h8l4 4v14H6zm8 0v5h4m-9 5h6m-6 4h6",
  history: "M3 12a9 9 0 1 1 2 6m-2-2v-4h4m5-5v5l3 2",
  sidebar: "M3 4h18v16H3zm6 0v16",
  menu: "M4 6h16M4 12h16M4 18h16",
  close: "m6 6 12 12M18 6 6 18",
  chevron: "m9 6 6 6-6 6",
} as const;

export type IconName = keyof typeof icons;

export function AdminIcon({ name }: { name: IconName }) {
  return <svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor"
    strokeWidth="1.65" strokeLinecap="round" strokeLinejoin="round"><path d={icons[name]} /></svg>;
}

export function AdminBrand() {
  return <span className="admin-brand"><BrandMark className="admin-brand-icon" />
    <span className="admin-brand-title">Guftugu Admin</span></span>;
}

const brands = new Map([
  ["brand_a", "Connecto"], ["brand_b", "Connecto B"], ["brand_c", "Connecto C"],
]);

export function AdminBrandChip({ id, name }: { id: string; name?: string }) {
  const brand = id.replace(/^demo_/, "");
  return <span className="admin-status admin-brand-chip" data-brand={brand}>{name ?? brands.get(brand) ?? id}</span>;
}

export function AdminMetric({ label, value, icon }: { label: string; value: ReactNode; icon: IconName }) {
  return (
    <div className="admin-queue admin-metric">
      <dt><span className="admin-metric-icon"><AdminIcon name={icon} /></span>{label}</dt>
      <dd>{value}</dd>
    </div>
  );
}

export function AdminSkeleton({ label = "Loading page" }: { label?: string }) {
  return (
    <div className="admin-skeleton" role="status">
      <span className="admin-route-loading">{label}</span>
      <div aria-hidden="true" className="admin-skeleton-cards"><i /><i /><i /></div>
      <div aria-hidden="true" className="admin-skeleton-table"><i /><i /><i /></div>
    </div>
  );
}
