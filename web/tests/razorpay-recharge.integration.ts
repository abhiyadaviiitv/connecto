import assert from "node:assert/strict";
import { createHmac, randomUUID } from "node:crypto";
import test from "node:test";
import { POST as webhook } from "../app/api/webhooks/razorpay/route";
import type { Account } from "../src/server/modules/auth/identity";
import { createRazorpayOrder, razorpayEnabled, refreshRazorpayOrder, verifyRazorpayOrder } from "../src/server/modules/payments/razorpay";
import { getWalletBalance } from "../src/server/modules/wallet/ledger";
import { closeDatabase, getDatabase } from "../src/server/shared/db";
import { schema } from "../src/server/shared/schema";

test("Razorpay verifies capture, recovers missed callbacks, and credits each order once", async t => {
  Object.assign(process.env, {
    NODE_ENV: "test",
    MONGODB_URI: "mongodb://127.0.0.1:27017/?replicaSet=rs0&directConnection=true",
    MONGODB_DB: `ct_razorpay_${randomUUID().replaceAll("-", "")}`,
    RAZORPAY_KEY_ID: "rzp_test_fixture",
    RAZORPAY_KEY_SECRET: "synthetic-checkout-secret",
    RAZORPAY_WEBHOOK_SECRET: "synthetic-webhook-secret",
  });
  const db = getDatabase();
  const actor: Account = { id: "customer", role: "customer", accountStatus: "active", ageVerified: true, brandIds: ["brand"] };
  const quote = { packageId: "pack", pricePaise: 500, creditPaise: 500, bonusPaise: 100 };
  const providerOrders = new Map<string, { id: string; receipt: string; amount: number; currency: string }>();
  const payments = new Map<string, {
    id: string; order_id: string; amount: number; currency: string; status: string; captured: boolean; amount_refunded: number;
  }>();
  let loseResponse = true;
  t.mock.method(globalThis, "fetch", async (input: string, init?: RequestInit) => {
    const url = new URL(input);
    assert.equal(url.origin, "https://api.razorpay.com");
    assert.equal(new Headers(init?.headers).get("Authorization"),
      "Basic " + Buffer.from("rzp_test_fixture:synthetic-checkout-secret").toString("base64"));
    if (init?.method === "POST") {
      const body = JSON.parse(init.body as string);
      assert.equal(url.pathname, "/v1/orders");
      assert.ok([500, 1234].includes(body.amount));
      assert.equal(body.currency, "INR");
      assert.equal(body.partial_payment, false);
      if (providerOrders.has(body.receipt)) return Response.json({}, { status: 400 });
      const stored = { id: `order_fixture${providerOrders.size + 1}`, amount: body.amount, currency: body.currency, receipt: body.receipt };
      providerOrders.set(stored.receipt, stored);
      if (loseResponse) {
        loseResponse = false;
        throw new Error("Connection dropped after the provider created the order");
      }
      return Response.json(stored);
    }
    if (url.pathname === "/v1/orders") {
      const order = providerOrders.get(url.searchParams.get("receipt") ?? "");
      return Response.json({ items: order ? [order] : [] });
    }
    if (url.pathname.startsWith("/v1/payments/")) return Response.json(payments.get(url.pathname.split("/").at(-1)!));
    const remoteId = url.pathname.split("/")[3];
    return Response.json({ items: [...payments.values()].filter(row => row.order_id === remoteId) });
  });

  const sign = (value: string, secret: string) => createHmac("sha256", secret).update(value).digest("hex");
  try {
    const date = new Date();
    for (const name of ["users", "brands", "recharge_packages", "payment_orders", "wallets", "wallet_ledger_entries"] as const) {
      await db.createCollection(name, { validator: schema[name].validator });
      await db.collection(name).createIndexes(schema[name].indexes);
    }
    await db.collection("users").insertOne({ ...actor, displayName: "Customer", isDummy: false, createdAt: date });
    await db.collection("brands").insertOne({ id: "brand", name: "Brand", slug: "brand", enabled: true, theme: {}, createdAt: date });
    const { packageId, ...prices } = quote;
    await db.collection("recharge_packages").insertOne({ id: packageId, brandId: "brand", label: "Test", currency: "INR", enabled: true, ...prices, createdAt: date });

    process.env.RAZORPAY_KEY_ID = "rzp_live_fixture";
    assert.equal(razorpayEnabled(db), false);
    process.env.RAZORPAY_KEY_ID = "rzp_test_fixture";
    assert.equal(razorpayEnabled(db), true);
    await assert.rejects(createRazorpayOrder(db, actor, { ...quote, pricePaise: 100 }, "fixture-adjusted"), { code: "RECHARGE_PRICE_CHANGED" });
    assert.equal(providerOrders.size, 0);
    const attempts = await Promise.all([
      createRazorpayOrder(db, actor, quote, "fixture-one"),
      createRazorpayOrder(db, actor, quote, "fixture-one"),
    ]);
    const order = attempts[0].order;
    assert.equal(attempts[1].order.id, order.id);
    assert.equal(providerOrders.size, 1);
    assert.ok(order.checkout);
    const remote = order.checkout.orderId;
    assert.equal(order.checkout.keyId, "rzp_test_fixture");
    assert.equal((await getWalletBalance(db, actor.id)).totalPaise, 0);
    await assert.rejects(verifyRazorpayOrder(db, { ...actor, id: "other" }, order.id), { code: "RECHARGE_ORDER_NOT_FOUND" });
    await assert.rejects(verifyRazorpayOrder(db, { ...actor, brandIds: ["other"] }, order.id), { code: "RECHARGE_ORDER_NOT_FOUND" });
    const proof = {
      razorpayOrderId: remote, razorpayPaymentId: "pay_fixture1",
      razorpaySignature: sign(`${remote}|pay_fixture1`, "synthetic-checkout-secret"),
    };
    await assert.rejects(verifyRazorpayOrder(db, actor, order.id, { ...proof, razorpaySignature: "0".repeat(64) }), { code: "INVALID_RAZORPAY_SIGNATURE" });
    const record = { id: "pay_fixture1", order_id: remote, amount: 500, currency: "INR", status: "authorized", captured: false, amount_refunded: 0 };
    payments.set(record.id, record);
    assert.equal((await verifyRazorpayOrder(db, actor, order.id, proof)).status, "pending");
    payments.set(record.id, { ...record, status: "captured", captured: true, amount: 501 });
    await assert.rejects(verifyRazorpayOrder(db, actor, order.id, proof), { code: "RAZORPAY_PAYMENT_MISMATCH" });
    payments.set(record.id, { ...record, status: "captured", captured: true, amount_refunded: 1 });
    assert.equal((await verifyRazorpayOrder(db, actor, order.id)).status, "pending");
    assert.equal((await getWalletBalance(db, actor.id)).totalPaise, 0);

    payments.set(record.id, { ...record, status: "captured", captured: true });
    const raw = JSON.stringify({ event: "payment.captured", payload: { payment: { entity: record } } });
    const event = (signature: string) => webhook(new Request("https://example.invalid/api/webhooks/razorpay", {
      method: "POST", body: raw, headers: { "X-Razorpay-Signature": signature },
    }));
    assert.equal((await event("0".repeat(64))).status, 401);
    const webhookSig = sign(raw, "synthetic-webhook-secret");
    const [callback, refresh, webhookResult] = await Promise.all([
      verifyRazorpayOrder(db, actor, order.id, proof), verifyRazorpayOrder(db, actor, order.id), event(webhookSig),
    ]);
    assert.equal(callback.status, "paid");
    assert.equal(refresh.status, "paid");
    assert.equal(webhookResult.status, 200);
    assert.equal((await event(webhookSig)).status, 200);
    assert.deepEqual(await getWalletBalance(db, actor.id), {
      currency: "INR", paidPaise: 500, promoPaise: 100, totalPaise: 600,
    });
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments({ referenceId: order.id }), 1);
    const custom = { amountPaise: 1234, brandId: "brand" };
    await assert.rejects(createRazorpayOrder(db, actor, { ...custom, brandId: "other" }, "custom-other"), { code: "RECHARGE_ORDER_NOT_FOUND" });
    const createdCustom = await createRazorpayOrder(db, actor, custom, "custom-order");
    assert.equal(createdCustom.order.customAmount, true);
    assert.equal(createdCustom.order.bonusPaise, 0);
    assert.equal(createdCustom.order.creditPaise, 1234);
    await assert.rejects(createRazorpayOrder(db, actor, { ...custom, amountPaise: 1300 }, "custom-order"), { code: "RECHARGE_KEY_CONFLICT" });
    assert.ok(createdCustom.order.checkout);
    payments.set("pay_custom", { ...record, id: "pay_custom", order_id: createdCustom.order.checkout.orderId,
      amount: 1234, status: "captured", captured: true });
    const [settled, repeated] = await Promise.all([
      refreshRazorpayOrder(db, createdCustom.order.id),
      refreshRazorpayOrder(db, createdCustom.order.id),
    ]);
    assert.equal(repeated.status, "paid");
    assert.equal(await db.collection("wallet_ledger_entries").countDocuments({ referenceId: createdCustom.order.id }), 1);
    assert.equal(settled.status, "paid");
    assert.deepEqual(await getWalletBalance(db, actor.id), {
      currency: "INR", paidPaise: 1734, promoPaise: 100, totalPaise: 1834,
    });

  } finally {
    try { await db.dropDatabase(); } finally { await closeDatabase(); }
  }
});
