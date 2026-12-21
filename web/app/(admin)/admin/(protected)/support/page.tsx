import Link from "next/link";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { findSupportTickets, supportCategories, supportStatuses } from "../../../../../src/server/modules/support/tickets";
import { getDatabase } from "../../../../../src/server/shared/db";

function literal(value: string) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

export default async function SupportPage({ searchParams }: { searchParams: Promise<Record<string, string | string[] | undefined>> }) {
  await requireAdmin("support.manage");
  const params = await searchParams;
  const get = (key: string) => typeof params[key] === "string" ? params[key] as string : "";
  const q = get("q").trim().slice(0, 100);
  const status = supportStatuses.find(value => value === get("status"));
  const category = (Object.keys(supportCategories) as (keyof typeof supportCategories)[]).find(value => value === get("category"));
  const requestedDate = get("date");
  const parsed = /^\d{4}-\d{2}-\d{2}$/.test(requestedDate) ? new Date(requestedDate + "T00:00:00+05:30") : null;
  const since = parsed && Number.isFinite(parsed.getTime()) ? parsed : null;
  const page = Math.max(1, Math.min(1000, Number.parseInt(get("page"), 10) || 1));
  const db = getDatabase();
  const pattern = q ? { $regex: "^" + literal(q), $options: "i" } : null;
  const people = db.collection<{ id: string; displayName: string; email?: string; phone?: string; contactPhone?: string }>("users");
  const matchingUsers = pattern ? await people.find({
    role: "customer", $or: [{ id: pattern }, { displayName: pattern }, { email: pattern }, { phone: pattern }, { contactPhone: pattern }],
  }, { projection: { _id: 0, id: 1 } }).limit(200).toArray() : [];
  const result = await findSupportTickets(db, page, {
    ...(status ? { status: status === "in_progress" ? { $in: ["in_progress", "processing"] } : status } : {}),
    ...(category ? { category } : {}),
    ...(since ? { createdAt: { $gte: since } } : {}),
    ...(pattern ? { $or: [{ id: pattern }, { subject: pattern }, { userId: { $in: matchingUsers.map(user => user.id) } }] } : {}),
  });
  const customers = new Map((await people.find({ id: { $in: result.rows.map(ticket => ticket.userId) } }, {
    projection: { _id: 0, id: 1, displayName: 1 },
  }).toArray()).map(user => [user.id, user.displayName]));
  const link = (p: number) => "/admin/support?" + new URLSearchParams({
    q, status: status ?? "", category: category ?? "", date: requestedDate, page: String(p),
  });
  return <section className="host-reviews">
    <header className="admin-page-header"><h1>Support tickets</h1></header>
    <form className="host-review-form">
      <label>Ticket, customer, or subject <input name="q" defaultValue={q} maxLength={100} /></label>
      <label>Status <select name="status" defaultValue={status ?? ""}>
        <option value="">All statuses</option>{supportStatuses.map(value => <option key={value} value={value}>{value.replaceAll("_", " ")}</option>)}
      </select></label>
      <label>Category <select name="category" defaultValue={category ?? ""}>
        <option value="">All categories</option>{Object.entries(supportCategories).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
      </select></label>
      <label>Created since (IST) <input type="date" name="date" defaultValue={since ? requestedDate : ""} /></label>
      <button type="submit">Filter</button>
    </form>
    {result.rows.length === 0 ? <p>No tickets match these filters.</p> : <div className="admin-table-wrap">
      <table className="admin-table">
        <thead><tr><th>Ticket</th><th>Customer</th><th>Status</th><th>Priority</th><th>Created</th><th>Latest message</th></tr></thead>
        <tbody>{result.rows.map(ticket => <tr key={ticket.id}>
          <td><Link href={"/admin/support/" + encodeURIComponent(ticket.id)}>{ticket.subject}</Link><br />
            {ticket.id}<br />{supportCategories[ticket.category ?? "other"]}</td>
          <td>{customers.get(ticket.userId) ?? ticket.userId}</td>
          <td>{(ticket.status === "processing" ? "in progress" : ticket.status.replaceAll("_", " "))}</td>
          <td>{ticket.priority ?? "normal"}</td>
          <td>{ticket.createdAt.toLocaleString("en-IN", { timeZone: "Asia/Kolkata" })}</td>
          <td>{(ticket.latestMessage ?? ticket.description).slice(0, 140)}</td>
        </tr>)}</tbody>
      </table>
    </div>}
    <nav aria-label="Support pages">{page > 1 && <Link href={link(page - 1)}>Previous page</Link>}{" "}
      {result.nextPage && <Link href={link(result.nextPage)}>Next page</Link>}</nav>
  </section>;
}
