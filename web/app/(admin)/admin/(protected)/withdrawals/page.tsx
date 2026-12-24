import { after } from "next/server";
import { deliverNotification } from "../../../../../src/server/modules/notifications/delivery";
import Link from "next/link";
import { redirect } from "next/navigation";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import {
  addDemoWithdrawal, decideDemoWithdrawal, decideWithdrawal, listWithdrawals,
  withdrawalDemoEnabled, withdrawalStatus, withdrawalStatuses,
} from "../../../../../src/server/modules/withdrawals/review";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError } from "../../../../../src/server/shared/http-error";
import { revealManualPayout } from "../../../../../src/server/modules/withdrawals/payout-methods";
import { PayoutDetails } from "./payout-details";

const path = "/admin/withdrawals";
const statusLabels = {
  pending: "Pending", approved: "Approved", rejected: "Rejected",
  processing: "Processing", paid: "Paid", failed: "Failed",
};
const messages: Record<string, string> = {
  saved: "Withdrawal updated.",
  created: "Demo withdrawal added.",
  INVALID_WITHDRAWAL_DECISION: "Choose a decision and provide a reason when rejecting.",
  WITHDRAWAL_CONFLICT: "This withdrawal has changed. Check its current status.",
  WITHDRAWAL_DEMO_DISABLED: "Demo actions are only available in the development database.",
  ADMIN_REQUIRED: "An active staff account is required.",
  PAYOUT_DETAILS_CONFIRMATION_REQUIRED: "Verify the beneficiary details before approving.",
  PAYOUT_DETAILS_UNAVAILABLE: "The payout destination is unavailable.",
  PAYOUT_CONFIRMATION_REQUIRED: "Confirm that the payout provider completed the transfer before recording it.",
};
const dateFormat = new Intl.DateTimeFormat("en-IN", {
  dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Kolkata",
});
const wholeRupees = new Intl.NumberFormat("en-IN");

async function createSample() {
  "use server";
  const adminId = await requireAdmin("withdrawals.review");
  let result = "created";
  try {
    await addDemoWithdrawal(getDatabase(), adminId);
  } catch (error) {
    result = error instanceof HttpError ? error.code : "failed";
  }
  redirect(`${path}?result=${encodeURIComponent(result)}`);
}

async function showDetails(id: string) {
  "use server";
  const adminId = await requireAdmin("withdrawals.review");
  try {
    return { details: await revealManualPayout(getDatabase(), adminId, id) };
  } catch {
    return { error: "Payout details are unavailable." };
  }
}

async function saveDecision(form: FormData) {
  "use server";
  const adminId = await requireAdmin("withdrawals.review");
  const target = withdrawalStatus.safeParse(form.get("status")).data ?? "pending";
  let status: typeof target = target === "paid" ? "processing" : target === "processing" ? "approved" : "pending";
  let result = "saved";
  try {
    if (target === "paid" && form.get("payoutConfirmed") !== "yes") {
      throw new HttpError(400, "PAYOUT_CONFIRMATION_REQUIRED", "Confirm the completed payout");
    }
    const demo = form.get("demo") === "true";
    const decide = demo ? decideDemoWithdrawal : decideWithdrawal;
    const db = getDatabase();
    const withdrawalId = form.get("id");
    const hostId = await decide(db, adminId, {
      id: withdrawalId, status: form.get("status"), reason: form.get("reason") ?? undefined,
      ...(demo ? {} : { payoutReference: form.get("payoutReference") ?? undefined, payoutVerified: form.get("payoutVerified") === "yes" }),
    });
    if (hostId) {
      after(async () => {
        try {
          const host = await db.collection<{ brandIds: string[] }>("users").findOne({ id: hostId });
          if (host) await deliverNotification(db, hostId, host.brandIds, "withdrawal_status", {
            status: target,
            ...(typeof withdrawalId === "string" ? { withdrawalId } : {}),
          });
        } catch {
          console.error("Withdrawal status notification failed");
        }
      });
    }
    status = target;
  } catch (error) {
    result = error instanceof HttpError ? error.code : "failed";
  }
  redirect(`${path}?status=${status}&result=${encodeURIComponent(result)}`);
}

export default async function WithdrawalsPage({ searchParams }: {
  searchParams: Promise<{ status?: string; page?: string; result?: string }>;
}) {
  await requireAdmin("withdrawals.review");
  const params = await searchParams;
  const status = withdrawalStatus.safeParse(params.status).data ?? "pending";
  const requestedPage = Number(params.page);
  const page = Number.isInteger(requestedPage) && requestedPage > 0 && requestedPage <= 1000 ? requestedPage : 1;
  const db = getDatabase();
  const demoEnabled = withdrawalDemoEnabled(db);
  const { withdrawals, hasNextPage } = await listWithdrawals(db, status, page);
  const result = params.result;
  return (
    <section className="host-reviews">
      <header className="admin-page-header">
        <h1>Withdrawals</h1>
      </header>
      {demoEnabled && <form action={createSample} className="host-review-actions">
        <button>Add demo request</button>
      </form>}
      <nav className="host-review-tabs" aria-label="Withdrawal status">
        {withdrawalStatuses.map((filter) => (
          <Link key={filter} href={`${path}?status=${filter}`} aria-current={filter === status ? "page" : undefined}>
            {statusLabels[filter]}
          </Link>
        ))}
      </nav>
      {result && <p role={result === "saved" || result === "created" ? "status" : "alert"}>
        {(Object.hasOwn(messages, result) && messages[result]) || "Could not update the withdrawal. Try again."}
      </p>}
      {!withdrawals.length && <p>No {status} withdrawals on this page.</p>}
      {withdrawals.map((row) => (
        <article key={row.id} className="host-review-card">
          <h2>{row.hostName}</h2>
          <dl>
            <dt>Amount</dt><dd>₹{wholeRupees.format(Math.floor(row.amountPaise / 100))}.{String(row.amountPaise % 100).padStart(2, "0")}</dd>
            <dt>Payout method</dt><dd>{row.payoutLabel}</dd>
            <dt>Status</dt><dd><span className="admin-status" data-status={row.status}>{statusLabels[row.status]}{row.demo && " · Demo"}</span></dd>
            <dt>Requested</dt><dd>{dateFormat.format(row.createdAt)} IST</dd>
            {row.reviewedAt && <><dt>Reviewed</dt><dd>{dateFormat.format(row.reviewedAt)} IST</dd></>}
            {row.reason && <><dt>Reason</dt><dd>{row.reason}</dd></>}
          </dl>
          {row.manualPayout && ["pending", "approved", "processing"].includes(status) &&
            <PayoutDetails action={showDetails.bind(null, row.id)} />}
          {(!row.demo || demoEnabled) && status === "pending" && (
            <form action={saveDecision} className="host-review-form">
              <input type="hidden" name="id" value={row.id} />
              <input type="hidden" name="demo" value={String(row.demo)} />
              <label>Reason for decision <span>(required for rejection)</span>
                <textarea name="reason" maxLength={500} rows={3} />
              </label>
              {row.manualPayout && <label>
                <input name="payoutVerified" type="checkbox" value="yes" />{" "}
                I verified the beneficiary details before approving.
              </label>}
              <div className="host-review-actions">
                <button name="status" value="approved">Approve</button>
                <button name="status" value="rejected">Reject</button>
              </div>
            </form>
          )}
          {(!row.demo || demoEnabled) && status === "approved" && (
            <form action={saveDecision} className="host-review-actions">
              <input type="hidden" name="id" value={row.id} />
              <input type="hidden" name="demo" value={String(row.demo)} />
              <button name="status" value="processing">Mark as processing</button>
            </form>
          )}
          {!row.demo && status === "processing" && (
            <form action={saveDecision} className="host-review-form">
              <input type="hidden" name="id" value={row.id} />
              <label>Confirmed payout reference
                <input name="payoutReference" required maxLength={128} />
              </label>
              <label>
                <input name="payoutConfirmed" type="checkbox" value="yes" required />{" "}
                I verified that the payout provider completed this transfer.
              </label>
              <div className="host-review-actions">
                <button name="status" value="paid">Record confirmed payout</button>
              </div>
            </form>
          )}
        </article>
      ))}
      {(page > 1 || (hasNextPage && page < 1000)) && <nav className="host-review-tabs" aria-label="Withdrawal pages">
        {page > 1 && <Link href={`${path}?status=${status}&page=${page - 1}`}>Previous</Link>}
        {hasNextPage && page < 1000 && <Link href={`${path}?status=${status}&page=${page + 1}`}>Next</Link>}
      </nav>}
    </section>
  );
}
