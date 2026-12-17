import Link from "next/link";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { getDatabase } from "../../../../../src/server/shared/db";
import { reconcileCallCharges } from "../../../../../src/server/modules/billing/reconciliation";

const money = new Intl.NumberFormat("en-IN", { style: "currency", currency: "INR" });

export default async function ReconciliationPage() {
  await requireAdmin("finance.read");
  const totals = await reconcileCallCharges(getDatabase());
  return (
    <section className="host-reviews">
      <h1>Call reconciliation</h1>
      <p>All recorded audio and video charges in INR.</p>
      <dl>
        <dt>Billing entries</dt><dd>{totals.entries}</dd>
        <dt>Customer charges</dt><dd>{money.format(totals.charges / 100)}</dd>
        <dt>Host share</dt><dd>{money.format(totals.host / 100)}</dd>
        <dt>Platform commission</dt><dd>{money.format(totals.platform / 100)}</dd>
        <dt>Entries with a split mismatch</dt><dd>{totals.mismatches}</dd>
      </dl>
      <Link href="/admin/withdrawals?status=processing">Review payouts in processing</Link>
    </section>
  );
}
