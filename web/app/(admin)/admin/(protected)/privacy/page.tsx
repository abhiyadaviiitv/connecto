import { redirect } from "next/navigation";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { reviewDeletion } from "../../../../../src/server/modules/privacy/account-privacy";
import { getDatabase } from "../../../../../src/server/shared/db";

async function reviewRequest(form: FormData) {
  "use server";
  const adminId = await requireAdmin("privacy.review");
  let result = "saved";
  try {
    await reviewDeletion(getDatabase(), adminId, { id: form.get("id"), status: form.get("status"), reason: form.get("reason") });
  } catch {
    result = "failed";
  }
  redirect(`/admin/privacy?result=${result}`);
}

export default async function PrivacyRequestsPage({ searchParams }: { searchParams: Promise<{ result?: string }> }) {
  await requireAdmin("privacy.review");
  const { result } = await searchParams;
  const requests = await getDatabase().collection<{
    id: string; userId: string; status: string; createdAt: Date;
  }>("privacy_requests").find({ kind: "delete", status: { $in: ["pending", "processing"] } }, {
    projection: { _id: 0, id: 1, userId: 1, status: 1, createdAt: 1 },
  }).sort({ createdAt: 1, id: 1 }).limit(50).toArray();
  const format = new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Kolkata" });
  return (
    <section className="host-reviews">
      <header className="admin-page-header">
        <h1>Privacy requests</h1>
        <p>Up to 50 pending and processing account deletion requests, oldest first.</p>
      </header>
      {result && <p role={result === "saved" ? "status" : "alert"}>
        {result === "saved" ? "Privacy request updated." : "Could not update the request. Refresh and try again."}
      </p>}
      {requests.length === 0 ? <p>No account deletion requests are waiting.</p> : (
        <div className="admin-table-wrap">
          <table className="admin-table">
            <thead><tr><th scope="col">Account ID</th><th scope="col">Status</th><th scope="col">Requested (IST)</th><th scope="col">Review</th></tr></thead>
            <tbody>{requests.map((request) => <tr key={request.id}>
              <td>{request.userId}</td><td>{request.status}</td><td>{format.format(request.createdAt)}</td>
              <td>
                <form action={reviewRequest} className="host-review-form">
                  <input type="hidden" name="id" value={request.id} />
                  <label>Reason <textarea name="reason" required minLength={5} maxLength={500} rows={2} /></label>
                  <div className="host-review-actions">
                    {request.status === "pending" && <button name="status" value="processing">Start review</button>}
                    <button name="status" value="rejected">Decline</button>
                  </div>
                </form>
              </td>
            </tr>)}</tbody>
          </table>
        </div>
      )}
    </section>
  );
}
