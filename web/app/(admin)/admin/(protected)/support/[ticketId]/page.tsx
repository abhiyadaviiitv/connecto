import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { requireAdmin } from "../../../../../../src/server/modules/auth/admin";
import { ownedSupportPayment, supportCategories, supportStatuses, supportThread, updateSupportTicket } from "../../../../../../src/server/modules/support/tickets";
import { getDatabase } from "../../../../../../src/server/shared/db";
import { HttpError } from "../../../../../../src/server/shared/http-error";

async function update(id: string, form: FormData) {
  "use server";
  const adminId = await requireAdmin("support.manage");
  const field = (name: string) => String(form.get(name) ?? "").trim();
  let result = "updated";
  try {
    await updateSupportTicket(getDatabase(), adminId, id, {
      ...(field("reply") ? { reply: field("reply") } : {}),
      ...(field("note") ? { note: field("note") } : {}),
      ...(field("status") ? { status: field("status") } : {}),
      ...(form.has("assignToMe") ? { assignToMe: true } : {}),
      ...(form.has("escalate") ? { escalate: true } : {}),
    });
  } catch { result = "failed"; }
  redirect("/admin/support/" + encodeURIComponent(id) + "?result=" + result);
}

export default async function TicketPage({ params, searchParams }: {
  params: Promise<{ ticketId: string }>; searchParams: Promise<{ result?: string }>;
}) {
  await requireAdmin("support.manage");
  const { ticketId } = await params;
  const { result } = await searchParams;
  const db = getDatabase();
  const thread = await supportThread(db, ticketId).catch(error => {
    if (error instanceof HttpError && error.status === 404) notFound();
    throw error;
  });
  const { ticket, entries } = thread;
  const [customer, transaction] = await Promise.all([
    db.collection("users").findOne({ id: thread.userId }, {
      projection: { _id: 0, displayName: 1, email: 1, phone: 1, contactPhone: 1 },
    }),
    thread.transactionId && thread.userId ? ownedSupportPayment(db, thread.userId, thread.transactionId) : null,
  ]);
  return <section className="host-reviews">
    <Link href="/admin/support">Back to support tickets</Link>
    <header className="admin-page-header">
      <h1>{ticket.subject}</h1>
      <p>{ticket.id} · {supportCategories[ticket.category]} · {ticket.status.replaceAll("_", " ")}</p>
    </header>
    <dl>
      <dt>Customer</dt><dd>{customer?.displayName ?? thread.userId}</dd>
      <dt>Contact</dt><dd>{[customer?.email, customer?.phone ?? customer?.contactPhone].filter(Boolean).join(" · ") || "Unavailable"}</dd>
      <dt>Priority</dt><dd>{thread.priority}</dd>
      <dt>Assigned to</dt><dd>{thread.assignedAdminId ?? "Unassigned"}</dd>
      <dt>Created (IST)</dt><dd>{ticket.createdAt.toLocaleString("en-IN", { timeZone: "Asia/Kolkata" })}</dd>
      {transaction && <><dt>Recharge</dt><dd>{transaction.id} · ₹{(transaction.amountPaise / 100).toFixed(2)} · {transaction.status}</dd></>}
    </dl>
    <h2>Conversation</h2>
    {entries.length === 0 && <p>{ticket.latestMessage}</p>}
    {entries.filter(message => message.author !== "internal").map(message => <article key={message.id} className="host-review-card">
      <h3>{message.author === "customer" ? "Customer" : "Support"}</h3>
      <time dateTime={message.createdAt.toISOString()}>{message.createdAt.toLocaleString("en-IN", { timeZone: "Asia/Kolkata" })}</time>
      <p style={{ whiteSpace: "pre-wrap", overflowWrap: "anywhere" }}>{message.text}</p>
      {message.attachment && <a href={"/api/admin/support/" + encodeURIComponent(ticketId) + "?image=" + encodeURIComponent(message.id)} target="_blank" rel="noreferrer">Open private screenshot</a>}
    </article>)}
    <h2>Internal notes</h2>
    {entries.filter(message => message.author === "internal").map(message => <article key={message.id} className="host-review-card">
      <time dateTime={message.createdAt.toISOString()}>{message.createdAt.toLocaleString("en-IN", { timeZone: "Asia/Kolkata" })}</time>
      <p style={{ whiteSpace: "pre-wrap", overflowWrap: "anywhere" }}>{message.text}</p>
    </article>)}
    {result && <p role={result === "failed" ? "alert" : "status"}>{result === "failed" ? "Could not update this ticket." : "Ticket updated."}</p>}
    <form action={update.bind(null, ticketId)} className="host-review-form">
      <label>Reply to customer <textarea name="reply" rows={3} maxLength={2000} /></label>
      <label>Internal note <textarea name="note" rows={3} maxLength={2000} /></label>
      <label>Change status <select name="status" defaultValue=""><option value="">Keep current status</option>
        {supportStatuses.map(value => <option key={value} value={value}>{value.replaceAll("_", " ")}</option>)}</select></label>
      <label><input type="checkbox" name="assignToMe" /> Assign to me</label>
      <label><input type="checkbox" name="escalate" /> Escalate to high priority</label>
      <button type="submit">Save update</button>
    </form>
  </section>;
}
