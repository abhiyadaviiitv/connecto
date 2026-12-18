import { AdminMetric } from "../../admin-ui";
import Link from "next/link";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { getDatabase } from "../../../../../src/server/shared/db";
import { reconcileCallReport } from "../../../../../src/server/modules/billing/reconciliation";

const money = new Intl.NumberFormat("en-IN", { style: "currency", currency: "INR" });

export default async function ReconciliationPage() {
  await requireAdmin("finance.read");
  const { totals, ledgers } = await reconcileCallReport(getDatabase());
  return (
    <section className="host-reviews">
      <header className="admin-page-header">
        <h1>Call reconciliation</h1>
        <p>All recorded audio and video charges in INR.</p>
      </header>
      <dl className="admin-overview-grid admin-metrics">
        <AdminMetric label="Billing entries" value={totals.entries} icon="file" />
        <AdminMetric label="Customer charges" value={money.format(totals.charges / 100)} icon="card" />
        <AdminMetric label="Host share" value={money.format(totals.host / 100)} icon="wallet" />
        <AdminMetric label="Platform commission" value={money.format(totals.platform / 100)} icon="chart" />
      </dl>
      <article className="host-review-card">
        <h2>Recent call ledger checks</h2>
        <p>Up to 100 recent call charges checked against the customer wallet and host earnings.</p>
        <dl>
          <dt>Entries with a split mismatch</dt><dd>{totals.mismatches}</dd>
          <dt>Entries checked</dt><dd>{ledgers.checked}</dd>
          <dt>Wallet debit mismatches</dt><dd>{ledgers.walletMismatches}</dd>
          <dt>Host credit mismatches</dt><dd>{ledgers.earningsMismatches}</dd>
        </dl>
        <Link href="/admin/withdrawals?status=processing">Review payouts in processing</Link>
      </article>
    </section>
  );
}
