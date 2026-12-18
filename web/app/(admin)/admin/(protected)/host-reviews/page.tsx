import Link from "next/link";
import { redirect } from "next/navigation";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { decideHostReview, hostReviewId, hostReviewStatus, listHostReviews, reviewStatuses } from "../../../../../src/server/modules/verification/host-review";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError } from "../../../../../src/server/shared/http-error";

const path = "/admin/host-reviews";
const labels = { pending: "Pending", approved: "Approved", rejected: "Rejected" };
const messages: Record<string, string> = {
  saved: "Review decision saved.",
  INVALID_HOST_REVIEW: "Choose a decision and provide a reason when rejecting.",
  HOST_REVIEW_CONFLICT: "This application is no longer pending review.",
  HOST_REVIEW_NOT_FOUND: "Host review not found.",
  HOST_PROFILE_REQUIRED: "The applicant must complete their host profile before approval.",
  ADMIN_REQUIRED: "An active staff account is required.",
};
const dateFormat = new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Kolkata" });

async function saveDecision(form: FormData) {
  "use server";
  const adminId = await requireAdmin("hosts.review");
  const reviewId = hostReviewId.safeParse(form.get("reviewId"));
  const decision = form.get("decision");
  let outcome = "saved";
  try {
    if (!reviewId.success) throw new HttpError(400, "INVALID_HOST_REVIEW", "Invalid review ID");
    await decideHostReview(getDatabase(), adminId, reviewId.data, { decision, reason: form.get("reason") ?? undefined });
  } catch (error) {
    outcome = error instanceof HttpError ? error.code : "failed";
  }
  redirect(`${path}?result=${encodeURIComponent(outcome)}`);
}

const slotLabels: Record<string, string> = {
  morning: "Morning (06:00?12:00 IST)",
  afternoon: "Afternoon (12:00?17:00 IST)",
  evening: "Evening (17:00?22:00 IST)",
  late_night: "Late night (22:00?06:00 IST)",
};

export default async function HostReviewsPage({ searchParams }: {
  searchParams: Promise<{ status?: string; page?: string; result?: string }>;
}) {
  await requireAdmin("hosts.review");
  const params = await searchParams;
  const status = hostReviewStatus.safeParse(params.status).data ?? "pending";
  const requestedPage = Number(params.page);
  const page = Number.isInteger(requestedPage) && requestedPage > 0 && requestedPage <= 1000 ? requestedPage : 1;
  const db = getDatabase();
  const { reviews, hasNextPage } = await listHostReviews(db, status, page);
  const languageIds = [...new Set(reviews.flatMap((review) => review.profile?.languageIds ?? []))];
  const languages = await db.collection<{ id: string; label: string }>("languages")
    .find({ id: { $in: languageIds } }, { projection: { id: 1, label: 1 } }).toArray();
  const languageLabels = new Map(languages.map(({ id, label }) => [id, label]));

  return (
    <section className="host-reviews">
      <header className="admin-page-header">
        <h1>Host applications</h1>
      </header>
      <nav className="host-review-tabs" aria-label="Application status">
        {reviewStatuses.map((filter) => <Link key={filter} href={`${path}?status=${filter}`} aria-current={filter === status ? "page" : undefined}>{labels[filter]}</Link>)}
      </nav>
      {params.result && <p role={params.result === "saved" ? "status" : "alert"}>
        {(Object.hasOwn(messages, params.result) && messages[params.result]) || "Could not save the review. Try again."}
      </p>}
      {reviews.length === 0 && <p>No {status} applications on this page.</p>}
      {reviews.map((review) => (
        <article key={review.id} className="host-review-card">
          <h2>{review.displayName}</h2>
          <dl>
            {review.applicationDetails && <>
              <dt>Applicant name</dt><dd>{review.applicationDetails.name}</dd>
              <dt>Contact mobile</dt><dd>{review.applicationDetails.mobileNumber}</dd>
              <dt>Gender</dt><dd>{review.applicationDetails.gender.replaceAll("_", " ")}</dd>
              <dt>Preferred time slot</dt><dd>{slotLabels[review.applicationDetails.timeSlot]}</dd>
            </>}
            <dt>Submitted</dt><dd>{dateFormat.format(review.createdAt)} IST</dd>
            <dt>Application status</dt><dd><span className="admin-status" data-status={status}>{labels[status]}</span></dd>
            <dt>Age verification</dt><dd>{review.ageVerified ? "Verified" : "Pending"}</dd>
            {review.profile?.location && <><dt>Location</dt><dd>{review.profile.location.district}, {review.profile.location.state}</dd></>}
            {!!review.profile?.languageIds.length && <><dt>Languages</dt><dd>{review.profile.languageIds.map((id) => languageLabels.get(id) ?? id).join(", ")}</dd></>}
            {review.profile?.bio && <><dt>Bio</dt><dd>{review.profile.bio}</dd></>}
            {review.reviewedAt && <><dt>Reviewed</dt><dd>{dateFormat.format(review.reviewedAt)} IST</dd></>}
            {review.reviewerId && <><dt>Reviewer ID</dt><dd>{review.reviewerId}</dd></>}
            {review.reason && <><dt>Reason</dt><dd>{review.reason}</dd></>}
          </dl>
          {status === "pending" && (
            <form action={saveDecision} className="host-review-form">
              <input type="hidden" name="reviewId" value={review.id} />
              <label>Reason for decision <span>(required for rejection)</span><textarea name="reason" maxLength={500} rows={3} /></label>
              {!review.profile && <p>The applicant must complete their profile before approval.</p>}
              <div className="host-review-actions">
                <button name="decision" value="approved" disabled={review.profile?.approvalStatus !== "pending"}>Approve</button>
                <button name="decision" value="rejected">Reject</button>
              </div>
            </form>
          )}
        </article>
      ))}
      {(page > 1 || (hasNextPage && page < 1000)) && <nav className="host-review-tabs" aria-label="Application pages">
        {page > 1 && <Link href={`${path}?status=${status}&page=${page - 1}`}>Previous</Link>}
        {hasNextPage && page < 1000 && <Link href={`${path}?status=${status}&page=${page + 1}`}>Next</Link>}
      </nav>}
    </section>
  );
}
