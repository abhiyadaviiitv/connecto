import Link from "next/link";
import { redirect } from "next/navigation";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { decideReport, listReports, reportStatus, reportStatuses } from "../../../../../src/server/modules/moderation/safety";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError } from "../../../../../src/server/shared/http-error";

const path = "/admin/moderation";
const labels = { open: "Open", reviewing: "Reviewing", resolved: "Resolved", dismissed: "Dismissed" };
const dateFormat = new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Kolkata" });

async function saveDecision(form: FormData) {
  "use server";
  const adminId = await requireAdmin("reports.review");
  const source = reportStatus.safeParse(form.get("source")).data ?? "open";
  const target = reportStatus.safeParse(form.get("status")).data ?? source;
  let result = "saved";
  try {
    await decideReport(getDatabase(), adminId, { id: form.get("id"), status: form.get("status"), reason: form.get("reason") });
  } catch (error) {
    result = error instanceof HttpError ? error.code : "failed";
  }
  redirect(`${path}?status=${result === "saved" ? target : source}&result=${encodeURIComponent(result)}`);
}

export default async function ModerationPage({ searchParams }: {
  searchParams: Promise<{ status?: string; page?: string; result?: string }>;
}) {
  await requireAdmin("reports.review");
  const params = await searchParams;
  const status = reportStatus.safeParse(params.status).data ?? "open";
  const requestedPage = Number(params.page);
  const page = Number.isInteger(requestedPage) && requestedPage >= 1 && requestedPage <= 1000 ? requestedPage : 1;
  const { reports, hasNext } = await listReports(getDatabase(), status, page);
  return (
    <section className="host-reviews">
      <header className="admin-page-header">
        <h1>Moderation</h1>
        <p>Review reports submitted by Connecto members and record your decisions.</p>
      </header>
      <nav className="host-review-tabs" aria-label="Report status">
        {reportStatuses.map((tab) => <Link key={tab} href={`${path}?status=${tab}`} aria-current={tab === status ? "page" : undefined}>{labels[tab]}</Link>)}
      </nav>
      {params.result && <p role={params.result === "saved" ? "status" : "alert"}>
        {params.result === "saved" ? "Report updated." : params.result === "REPORT_CHANGED"
          ? "This report has already been updated." : params.result === "INVALID_REPORT_DECISION"
            ? "Enter a review note between 5 and 500 characters." : "Could not update this report."}
      </p>}
      {!reports.length && <p>No {status} reports on this page.</p>}
      {reports.map((report) => (
        <article key={report.id} className="host-review-card">
          <h2>Report</h2>
          <dl>
            <dt>Reporter ID</dt><dd>{report.reporterId}</dd>
            <dt>Reported ID</dt><dd>{report.reportedId}</dd>
            <dt>Submitted</dt><dd>{dateFormat.format(report.createdAt)} IST</dd>
            <dt>Status</dt><dd><span className="admin-status">{labels[report.status]}</span></dd>
            <dt>Report reason</dt><dd>{report.reason}</dd>
            {report.resolution && <><dt>Latest note</dt><dd>{report.resolution}</dd></>}
          </dl>
          {(status === "open" || status === "reviewing") && (
            <form action={saveDecision} className="host-review-form">
              <input type="hidden" name="id" value={report.id} />
              <input type="hidden" name="source" value={status} />
              <label>Review note <textarea name="reason" required minLength={5} maxLength={500} rows={3} /></label>
              <div className="host-review-actions">
                {status === "open" && <button name="status" value="reviewing">Start review</button>}
                <button name="status" value="resolved">Resolve</button>
                <button name="status" value="dismissed">Dismiss</button>
              </div>
            </form>
          )}
        </article>
      ))}
      {(page > 1 || hasNext) && <nav className="host-review-tabs" aria-label="Report pages">
        {page > 1 && <Link href={`${path}?status=${status}&page=${page - 1}`}>Previous</Link>}
        {hasNext && <Link href={`${path}?status=${status}&page=${page + 1}`}>Next</Link>}
      </nav>}
    </section>
  );
}
