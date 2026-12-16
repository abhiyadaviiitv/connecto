import Link from "next/link";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { getDatabase } from "../../../../../src/server/shared/db";

const pageSize = 25;
const dateFormat = new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Kolkata" });

export default async function AuditPage({ searchParams }: { searchParams: Promise<{ page?: string }> }) {
  await requireAdmin();
  const requested = Number((await searchParams).page);
  const page = Number.isInteger(requested) && requested >= 1 && requested <= 1000 ? requested : 1;
  const events = await getDatabase().collection<{
    id: string; actorId: string; action: string; targetType: string; targetId: string; createdAt: Date;
  }>("audit_events").find({}, {
    projection: { _id: 0, id: 1, actorId: 1, action: 1, targetType: 1, targetId: 1, createdAt: 1 },
  }).sort({ createdAt: -1, id: -1 }).skip((page - 1) * pageSize).limit(pageSize + 1).toArray();
  return (
    <section className="host-reviews">
      <h1>Audit log</h1>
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
        {page > 1 && <Link href={`/admin/audit?page=${page - 1}`}>Previous</Link>}
        {events.length > pageSize && page < 1000 && <Link href={`/admin/audit?page=${page + 1}`}>Next</Link>}
      </nav>
    </section>
  );
}
