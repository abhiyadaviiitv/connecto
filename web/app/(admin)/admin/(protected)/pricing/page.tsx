import Link from "next/link";
import { redirect } from "next/navigation";
import { requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { listAdminRates, updateApprovedRate } from "../../../../../src/server/modules/pricing/admin-rates";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError } from "../../../../../src/server/shared/http-error";

const path = "/admin/pricing";
const money = new Intl.NumberFormat("en-IN", { style: "currency", currency: "INR" });
const messages = new Map([
  ["saved", "Approved rate saved."],
  ["INVALID_RATE", "Enter a positive whole number of paise."],
  ["RATE_OUT_OF_RANGE", "Enter an amount within the host’s configured brand limits."],
  ["RATE_RULE_UNAVAILABLE", "The host needs matching pricing rules for every enabled brand."],
  ["RATE_CHANGED", "The rate changed. Review the current value and try again."],
  ["RATE_NOT_FOUND", "The host rate is unavailable."],
]);

function pageNumber(value: unknown) {
  const number = Number(value);
  return Number.isInteger(number) && number >= 1 && number <= 1000 ? number : 1;
}

async function saveRate(form: FormData) {
  "use server";
  const adminId = await requireAdmin("pricing.write");
  let result = "saved";
  try {
    await updateApprovedRate(getDatabase(), adminId, {
      hostId: form.get("hostId"),
      service: form.get("service"),
      amountPaise: Number(form.get("amountPaise")),
      rateVersion: Number(form.get("rateVersion")),
    });
  } catch (error) {
    result = error instanceof HttpError ? error.code : "failed";
  }
  redirect(`${path}?page=${pageNumber(form.get("page"))}&result=${encodeURIComponent(result)}`);
}

export default async function PricingPage({ searchParams }: { searchParams: Promise<{ page?: string; result?: string }> }) {
  await requireAdmin("finance.read");
  const params = await searchParams;
  const page = pageNumber(params.page);
  const rates = await listAdminRates(getDatabase(), page);
  return (
    <section className="host-reviews">
      <header className="admin-page-header">
        <h1>Pricing</h1>
        <p>Update approved host rates in paise. ₹1 equals 100 paise.</p>
      </header>
      {params.result && <p role={params.result === "saved" ? "status" : "alert"}>
        {messages.get(params.result) ?? "Could not save the rate. Try again."}
      </p>}
      {!rates.length && <p>No host rates on this page.</p>}
      {rates.slice(0, 25).map((rate) => (
        <article key={`${rate.hostId}:${rate.service}`} className="host-review-card">
          <h2>{rate.hostName} · {rate.service}</h2>
          <p>{money.format(rate.amountPaise / 100)} per {rate.unit} · {rate.enabled ? "Enabled" : "Disabled"}</p>
          <form action={saveRate} className="host-review-form">
            <input type="hidden" name="hostId" value={rate.hostId} />
            <input type="hidden" name="service" value={rate.service} />
            <input type="hidden" name="rateVersion" value={rate.rateVersion} />
            <input type="hidden" name="page" value={page} />
            <label>Amount in paise
              <input name="amountPaise" type="number" min={1} max={Number.MAX_SAFE_INTEGER} step={1} required defaultValue={rate.amountPaise} />
            </label>
            <div className="host-review-actions"><button>Save rate</button></div>
          </form>
        </article>
      ))}
      {(page > 1 || (rates.length > 25 && page < 1000)) && (
        <nav className="host-review-tabs" aria-label="Pricing pages">
          {page > 1 && <Link href={`${path}?page=${page - 1}`}>Previous</Link>}
          {rates.length > 25 && page < 1000 && <Link href={`${path}?page=${page + 1}`}>Next</Link>}
        </nav>
      )}
    </section>
  );
}
