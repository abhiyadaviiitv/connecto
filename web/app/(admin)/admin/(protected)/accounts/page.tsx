import { AdminBrandChip } from "../../admin-ui";
import Link from "next/link";
import { accountRoles, accountStatuses, listAdminAccounts, parseAccountFilters } from "../../../../../src/server/modules/accounts/admin-directory";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { getDatabase } from "../../../../../src/server/shared/db";

const path = "/admin/accounts";
const dateFormat = new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeZone: "Asia/Kolkata" });
const roleLabels = { host: "Host", customer: "Customer" };
const statusLabels = { active: "Active", pending: "Pending", suspended: "Suspended", deleted: "Deleted" };

export default async function AccountsPage({ searchParams }: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  await requireAdmin("accounts.read");
  const filters = parseAccountFilters(await searchParams);
  const { accounts, hasNextPage } = await listAdminAccounts(getDatabase(), filters);

  function pageUrl(page: number) {
    const params = new URLSearchParams({ page: String(page) });
    if (filters.query) params.set("q", filters.query);
    if (filters.role) params.set("role", filters.role);
    if (filters.status) params.set("status", filters.status);
    return `${path}?${params}`;
  }

  return (
    <section>
      <header className="admin-page-header">
        <h1>Accounts</h1>
        <p>Find customers and hosts by display name or Connecto account ID.</p>
      </header>
      <form action={path} method="get" className="account-filters admin-queue">
        <label>Search <input name="q" maxLength={80} defaultValue={filters.query} /></label>
        <label>Role <select name="role" defaultValue={filters.role ?? ""}>
          <option value="">All roles</option>
          {accountRoles.map((role) => <option key={role} value={role}>{roleLabels[role]}</option>)}
        </select></label>
        <label>Status <select name="status" defaultValue={filters.status ?? ""}>
          <option value="">All statuses</option>
          {accountStatuses.map((status) => <option key={status} value={status}>{statusLabels[status]}</option>)}
        </select></label>
        <div className="account-filter-actions host-review-actions">
          <button type="submit">Apply filters</button>
          <Link href={path}>Clear filters</Link>
        </div>
      </form>
      <section className="admin-queue admin-activity" aria-labelledby="account-results">
        <h2 id="account-results">Account directory</h2>
        {accounts.length === 0 ? <p>No accounts match these filters.</p> : (
          <div className="admin-table-wrap" tabIndex={0} role="region" aria-label="Account results">
            <table className="admin-table">
              <thead><tr><th scope="col">Account</th><th scope="col">Role</th><th scope="col">Brands</th><th scope="col">Status</th><th scope="col">Age verification</th><th scope="col">Created</th></tr></thead>
              <tbody>{accounts.map((account) => (
                <tr key={account.id}>
                  <th scope="row"><strong>{account.displayName}</strong><br /><small>{account.id}</small></th>
                  <td>{roleLabels[account.role]}</td>
                  <td><div className="admin-brand-list">
                    {account.brandIds?.length ? account.brandIds.map((id) => <AdminBrandChip key={id} id={id} />) : <small>Unassigned</small>}
                  </div></td>
                  <td><span className="admin-status" data-status={account.accountStatus}>{statusLabels[account.accountStatus]}</span></td>
                  <td className="admin-age-status">
                    {account.ageVerified && <span className="admin-status" data-status="approved">Verified</span>}
                    {account.reportedAge === "adult" && <small>18+ from birth date on file</small>}
                    {account.reportedAge === "minor" && <small>Under 18 from birth date on file</small>}
                    {!account.ageVerified && account.reportedAge === null && <small>Age unknown</small>}
                  </td>
                  <td>{dateFormat.format(account.createdAt)}</td>
                </tr>
              ))}</tbody>
            </table>
          </div>
        )}
        {(filters.page > 1 || hasNextPage) && <nav className="host-review-tabs" aria-label="Account pages">
          {filters.page > 1 && <Link href={pageUrl(filters.page - 1)}>Previous</Link>}
          {hasNextPage && <Link href={pageUrl(filters.page + 1)}>Next</Link>}
        </nav>}
      </section>
    </section>
  );
}
