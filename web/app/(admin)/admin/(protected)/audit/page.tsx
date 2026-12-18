import { previewMessageRetention } from "../../../../../src/server/modules/chat/retention";
import Link from "next/link";
import { getAdminId, requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { maxAuditExportRows } from "../../../../../src/server/modules/admin/operations";
import { getDatabase } from "../../../../../src/server/shared/db";

const pageSize = 25;
const dateFormat = new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Kolkata" });

export default async function AuditPage({ searchParams }: { searchParams: Promise<{ page?: string; cutoff?: string; action?: string }> }) {
  await requireAdmin("audit.read");
  const canExport = await getAdminId("audit.export");
  const params = await searchParams;
  const requested = Number(params.page);
  const signIns = params.action === "staff_sign_in";
  const pageUrl = (value: number) => `/admin/audit?page=${value}${signIns ? "&action=staff_sign_in" : ""}`;
  const cutoff = params.cutoff && /^\d{4}-\d{2}-\d{2}$/.test(params.cutoff)
    ? new Date(params.cutoff + "T00:00:00Z") : null;
  const retention = cutoff && Number.isFinite(cutoff.getTime()) && cutoff.toISOString().slice(0, 10) === params.cutoff
    ? await previewMessageRetention(getDatabase(), cutoff) : null;
  const page = Number.isInteger(requested) && requested >= 1 && requested <= 1000 ? requested : 1;
  const events = await getDatabase().collection<{
    id: string; actorId: string; action: string; targetType: string; targetId: string; createdAt: Date;
  }>("audit_events").find(signIns ? { action: "staff_sign_in" } : {}, {
    projection: { _id: 0, id: 1, actorId: 1, action: 1, targetType: 1, targetId: 1, createdAt: 1 },
  }).sort({ createdAt: -1, id: -1 }).skip((page - 1) * pageSize).limit(pageSize + 1).toArray();
  return (
    <section className="host-reviews">
      <header className="admin-page-header">
        <h1>Audit log</h1>
        <p>Review staff actions and preview message retention.</p>
      </header>
      <nav className="host-review-tabs" aria-label="Audit event type">
        <Link href="/admin/audit" aria-current={!signIns ? "page" : undefined}>All events</Link>
        <Link href="/admin/audit?action=staff_sign_in" aria-current={signIns ? "page" : undefined}>Staff sign-ins</Link>
      </nav>
      <div className="admin-overview-grid admin-audit-tools">
        {canExport && <form action="/api/admin/audit-export" method="post" className="host-review-form admin-queue">
          <h2>Export audit events</h2>
          <p>The CSV contains up to {maxAuditExportRows} recent audit events and omits event metadata.</p>
          <label>Export reason <textarea name="reason" required minLength={5} maxLength={500} rows={2} /></label>
          <div className="host-review-actions"><button>Download audit CSV</button></div>
        </form>}
        <form action="/admin/audit" className="host-review-form admin-queue">
          <h2>Message retention</h2>
          <label>Preview messages created before (UTC)
            <input name="cutoff" type="date" required defaultValue={retention ? params.cutoff : undefined} />
          </label>
          <div className="host-review-actions"><button>Preview retention</button></div>
        </form>
      </div>
      {retention && <p role="status">{retention.messages} messages, including {retention.images} images, before {params.cutoff} UTC.</p>}
      {params.cutoff && !retention && <p role="alert">Choose a valid cutoff date.</p>}
      {events.length === 0 ? <p>No audit events on this page.</p> : (
        <div className="admin-table-wrap">
          <table className="admin-table">
            <thead><tr><th scope="col">Time (IST)</th><th scope="col">Actor</th><th scope="col">Action</th><th scope="col">Target</th></tr></thead>
            <tbody>{events.slice(0, pageSize).map(event => (
              <tr key={event.id}><td>{dateFormat.format(event.createdAt)}</td><td>{event.actorId}</td>
                <td>{event.action}</td><td>{event.targetType} · {event.targetId}</td></tr>
            ))}</tbody>
          </table>
        </div>
      )}
      <nav className="host-review-tabs" aria-label="Audit pages">
        {page > 1 && <Link href={pageUrl(page - 1)}>Previous</Link>}
        {events.length > pageSize && page < 1000 && <Link href={pageUrl(page + 1)}>Next</Link>}
      </nav>
    </section>
  );
}
