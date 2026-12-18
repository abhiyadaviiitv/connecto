import { randomUUID } from "node:crypto";
import { AdminBrandChip } from "../../admin-ui";
import Link from "next/link";
import { redirect } from "next/navigation";
import { getStaffAccess, requireAdmin } from "../../../../../src/server/modules/auth/admin";
import { listFinance, paymentStatuses, refundSandboxRecharge, saveRechargePackage } from "../../../../../src/server/modules/payments/admin-finance";
import { razorpayEnabled, refreshRazorpayOrder } from "../../../../../src/server/modules/payments/razorpay";
import { sandboxRechargeEnabled } from "../../../../../src/server/modules/payments/recharge";
import { getDatabase } from "../../../../../src/server/shared/db";
import { HttpError } from "../../../../../src/server/shared/http-error";

const path = "/admin/payments";
const money = new Intl.NumberFormat("en-IN", { style: "currency", currency: "INR" });
const dates = new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeStyle: "short", timeZone: "Asia/Kolkata" });
const messages = new Map([
  ["saved", "Recharge package saved."],
  ["capture-confirmed", "Razorpay capture verified. The wallet credit is recorded."],
  ["capture-pending", "Razorpay has not confirmed a captured payment for this order."],
  ["RAZORPAY_UNAVAILABLE", "Could not reach Razorpay. Try checking the same order again."],
  ["refunded", "Sandbox refund recorded and wallet credit reversed."],
  ["PACKAGE_CHANGED", "This package changed. Review it before saving again."],
  ["PACKAGE_BRAND_UNAVAILABLE", "Select an enabled brand."],
  ["INVALID_PACKAGE", "Enter a label and valid amounts in whole paise."],
  ["INVALID_REFUND", "Enter a refund reason."],
  ["REFUND_UNAVAILABLE", "This sandbox payment cannot be refunded."],
  ["REFUND_LEDGER_MISMATCH", "The original wallet credit could not be verified."],
  ["INSUFFICIENT_WALLET_BALANCE", "The customer has spent part of the credit or bonus. The refund was declined."],
]);

function pageNumber(value: unknown) {
  const num = Number(value);
  return Number.isInteger(num) && num >= 1 && num <= 1000 ? num : 1;
}

function statusFilter(value: unknown) {
  return paymentStatuses.find((status) => status === value);
}

async function savePackage(form: FormData) {
  "use server";
  const adminId = await requireAdmin("payments.write");
  let result = "saved";
  try {
    await saveRechargePackage(getDatabase(), adminId, {
      id: form.get("id"), brandId: form.get("brandId"), label: form.get("label"),
      pricePaise: Number(form.get("pricePaise")), creditPaise: Number(form.get("creditPaise")),
      bonusPaise: Number(form.get("bonusPaise")), enabled: form.get("enabled") === "on",
      revision: form.get("revision") || null,
    });
  } catch (error) {
    result = error instanceof HttpError ? error.code : "failed";
  }
  redirect(`${path}?view=packages&page=${pageNumber(form.get("page"))}&result=${encodeURIComponent(result)}`);
}

async function refundPayment(form: FormData) {
  "use server";
  const adminId = await requireAdmin("payments.write");
  const db = getDatabase();
  let result = "refunded";
  try {
    if (!sandboxRechargeEnabled(db)) throw new HttpError(403, "REFUND_UNAVAILABLE", "Sandbox refunds are disabled");
    await refundSandboxRecharge(db, adminId, { orderId: form.get("orderId"), reason: form.get("reason") });
  } catch (error) {
    result = error instanceof HttpError ? error.code : "failed";
  }
  const status = result === "refunded" ? "refunded" : statusFilter(form.get("status")) ?? "";
  redirect(`${path}?status=${status}&result=${encodeURIComponent(result)}`);
}

async function checkRazorpayOrder(form: FormData) {
  "use server";
  await requireAdmin("payments.write");
  const id = form.get("orderId");
  const params = new URLSearchParams({ page: String(pageNumber(form.get("page"))) });
  const status = statusFilter(form.get("status"));
  if (status) params.set("status", status);
  let result = "failed";
  if (typeof id === "string" && id.length <= 128) {
    try {
      const order = await refreshRazorpayOrder(getDatabase(), id);
      result = order.status === "paid" ? "capture-confirmed" : "capture-pending";
      if (order.status === "paid" && status === "pending") {
        params.set("status", "paid");
        params.delete("page");
      }
    } catch (error) {
      result = error instanceof HttpError ? error.code : "failed";
    }
  }
  params.set("result", result);
  redirect(path + "?" + params.toString());
}

type Finance = Awaited<ReturnType<typeof listFinance>>;
function PackageForm({ item, brands, page }: { item?: Finance["packages"][number]; brands: Finance["brands"]; page: number }) {
  return (
    <form action={savePackage} className="host-review-form">
      <input type="hidden" name="id" value={item?.id ?? randomUUID()} />
      <input type="hidden" name="page" value={page} />
      {item ? (
        <>
          <input type="hidden" name="brandId" value={item.brandId} />
          <input type="hidden" name="revision" value={(item.updatedAt ?? item.createdAt).toISOString()} />
          <p><AdminBrandChip id={item.brandId} name={brands.find((brand) => brand.id === item.brandId)?.name} /></p>
        </>
      ) : (
        <label>Brand <select name="brandId" required defaultValue="">
          <option value="" disabled>Choose a brand</option>
          {brands.map((brand) => <option key={brand.id} value={brand.id}>{brand.name}</option>)}
        </select></label>
      )}
      <label>Package name <input name="label" defaultValue={item?.label} maxLength={100} required /></label>
      <label>Price in paise <input name="pricePaise" type="number" min={1} step={1} defaultValue={item?.pricePaise} required /></label>
      <label>Paid credit in paise <input name="creditPaise" type="number" min={1} step={1} defaultValue={item?.creditPaise} required /></label>
      <label>Bonus credit in paise <input name="bonusPaise" type="number" min={0} step={1} defaultValue={item?.bonusPaise ?? 0} required /></label>
      <label><input name="enabled" type="checkbox" defaultChecked={item?.enabled ?? false} /> Available to customers</label>
      <div className="host-review-actions"><button>{item ? "Save package" : "Create package"}</button></div>
    </form>
  );
}

export default async function PaymentsPage({ searchParams }: { searchParams: Promise<{ view?: string; status?: string; page?: string; result?: string }> }) {
  await requireAdmin("finance.read");
  const params = await searchParams;
  const packagesView = params.view === "packages";
  const status = statusFilter(params.status);
  const page = pageNumber(params.page);
  const db = getDatabase();
  const [finance, staff] = await Promise.all([
    listFinance(db, page, status, packagesView ? "packages" : "orders"),
    getStaffAccess(),
  ]);
  const canWrite = staff?.permissions.includes("payments.write");
  const canRefund = canWrite && sandboxRechargeEnabled(db);
  const canCheckRazorpay = canWrite && razorpayEnabled(db);
  const pagination = (number: number) => `${path}?view=${packagesView ? "packages" : "orders"}&status=${status ?? ""}&page=${number}`;
  const hasMore = (packagesView ? finance.packages : finance.orders).length > 25 && page < 1000;
  return (
    <section className="host-reviews">
      <header className="admin-page-header">
        <h1>{packagesView ? "Recharge packages" : "Payments"}</h1>
      </header>
      <nav className="host-review-tabs" aria-label="Payments views">
        <Link href={path} aria-current={packagesView ? undefined : "page"}>Payments</Link>
        <Link href={`${path}?view=packages`} aria-current={packagesView ? "page" : undefined}>Recharge packages</Link>
      </nav>
      {params.result && <p role={["saved", "refunded", "capture-confirmed", "capture-pending"].includes(params.result) ? "status" : "alert"}>
        {messages.get(params.result) ?? "Could not complete the update. Try again."}
      </p>}
      {packagesView ? (
        <>
          <p>₹1 equals 100 paise.</p>
          {finance.brands.length > 0 && <article className="host-review-card"><h2>Create recharge package</h2><PackageForm brands={finance.brands} page={page} /></article>}
          {finance.packages.slice(0, 25).map((item) => (
            <article key={item.id} className="host-review-card"><h2>{item.label}</h2><PackageForm item={item} brands={finance.brands} page={page} /></article>
          ))}
        </>
      ) : (
        <>
          <nav className="host-review-tabs" aria-label="Payment status">
            <Link href={path} aria-current={status ? undefined : "page"}>All</Link>
            {paymentStatuses.map((filter) => <Link key={filter} href={`${path}?status=${filter}`} aria-current={filter === status ? "page" : undefined}>{filter}</Link>)}
          </nav>
          {!finance.orders.length && <p>No payments on this page.</p>}
          {finance.orders.slice(0, 25).map((order) => (
            <article key={order.id} className="host-review-card">
              <h2 className="admin-card-heading">{money.format(order.amountPaise / 100)} <span className="admin-status" data-status={order.status}>{order.status}</span></h2>
              <dl>
                <dt>Order</dt><dd>{order.id}</dd>
                <dt>Customer</dt><dd>{order.userId}</dd>
                <dt>Brand</dt><dd><AdminBrandChip id={order.brandId} /></dd>
                <dt>Provider</dt><dd>
                  {order.provider === "sandbox" ? <span className="admin-status" data-status="test">Connecto sandbox</span> : order.provider === "razorpay" ? "Razorpay" : order.provider}
                  {order.razorpayKeyId?.startsWith("rzp_test_") && <> <span className="admin-status" data-status="test">Test mode</span></>}
                </dd>
                {order.provider === "razorpay" && order.providerOrderId?.startsWith("order_") && <><dt>Razorpay order</dt><dd>{order.providerOrderId}</dd></>}
                {order.paidAt && <><dt>Paid at</dt><dd>{dates.format(order.paidAt)} IST</dd></>}
                <dt>Created</dt><dd>{dates.format(order.createdAt)} IST</dd>
                {order.refundReason && <><dt>Refund reason</dt><dd>{order.refundReason}</dd></>}
              </dl>
              {canCheckRazorpay && order.provider === "razorpay" && order.status === "pending" &&
                order.razorpayKeyId === process.env.RAZORPAY_KEY_ID?.trim() && order.providerOrderId?.startsWith("order_") && (
                  <form action={checkRazorpayOrder} className="host-review-actions">
                    <input type="hidden" name="orderId" value={order.id} />
                    <input type="hidden" name="page" value={page} />
                    <input type="hidden" name="status" value={status ?? ""} />
                    <button>Check Razorpay status</button>
                  </form>
                )}
              {canRefund && order.provider === "sandbox" && order.status === "paid" && (
                <form action={refundPayment} className="host-review-form">
                  <input type="hidden" name="orderId" value={order.id} />
                  <input type="hidden" name="status" value={status ?? ""} />
                  <label>Refund reason <textarea name="reason" rows={2} maxLength={500} required /></label>
                  <div className="host-review-actions"><button>Reverse sandbox wallet credit</button></div>
                </form>
              )}
            </article>
          ))}
        </>
      )}
      {(page > 1 || hasMore) && <nav className="host-review-tabs" aria-label="Payment pages">
        {page > 1 && <Link href={pagination(page - 1)}>Previous</Link>}
        {hasMore && <Link href={pagination(page + 1)}>Next</Link>}
      </nav>}
    </section>
  );
}
