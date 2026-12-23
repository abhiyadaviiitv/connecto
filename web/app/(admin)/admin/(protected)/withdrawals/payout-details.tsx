"use client";

import { useActionState } from "react";
import type { ManualPayoutDetails } from "../../../../../src/server/modules/withdrawals/payout-methods";

type Result = { details?: ManualPayoutDetails; error?: string };

export function PayoutDetails({ action }: {
  action: (previous: Result, form: FormData) => Promise<Result>;
}) {
  const [result, reveal, pending] = useActionState(action, {});
  const details = result.details;
  return (
    <div>
      {!details && <form action={reveal} className="host-review-actions">
        <button disabled={pending}>{pending ? "Loading payout details" : "Reveal payout details"}</button>
      </form>}
      {result.error && <p role="alert">{result.error}</p>}
      {details?.type === "upi" && <dl><dt>UPI ID</dt><dd>{details.upiId}</dd></dl>}
      {details?.type === "bank" && <dl>
        <dt>Account holder</dt><dd>{details.holder}</dd>
        <dt>Bank</dt><dd>{details.bank}</dd>
        <dt>Branch</dt><dd>{details.branch}</dd>
        <dt>Account number</dt><dd>{details.accountNumber}</dd>
        <dt>IFSC</dt><dd>{details.ifsc}</dd>
        <dt>Account type</dt><dd>{details.accountType}</dd>
      </dl>}
    </div>
  );
}
