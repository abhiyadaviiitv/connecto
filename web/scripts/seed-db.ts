import "dotenv/config";
import type { Document } from "mongodb";
import { closeDatabase, getDatabase } from "../src/server/shared/db";
import { schema } from "../src/server/shared/schema";

// Never seed the default or production database. Run setup against this database first.
if (process.env.NODE_ENV === "production" || process.env.MONGODB_DB !== "connecto_dev") {
  throw new Error("Dummy data is allowed only in MONGODB_DB=connecto_dev outside production.");
}
const db = getDatabase();
const now = new Date("2026-12-06T08:00:00Z");
const end = new Date(now.getTime() + 300_000);
const brandIds = ["demo_brand_a", "demo_brand_b", "demo_brand_c"];
const customer = "demo_customer_rahul", host = "demo_host_priya", admin = "demo_admin";
const sessionId = "demo_session_video", walletId = "demo_wallet_rahul", orderId = "demo_order_rahul";
const brandId = brandIds[0];
const rows: Partial<Record<keyof typeof schema, Document[]>> = {};
function add(name: keyof typeof schema, id: string, fields: Document) {
  (rows[name] ??= []).push({ id: `demo_${id}`, createdAt: now, ...fields });
}
for (const [j, id] of brandIds.entries()) {
  add("brands", `brand_${"abc"[j]}`, { name: ["Connecto", "Connecto B", "Connecto C"][j], slug: `demo-${"abc"[j]}`, enabled: true, theme: { primary: ["#7454E8", "#E45082", "#168B83"][j] } });
  for (const svc of ["chat", "audio", "video"]) {
    add("rate_rules", `${id}_${svc}`, { brandId: id, service: svc, minPaise: 100, maxPaise: 2000, hostEditable: true, unit: "minute", billingIncrementSeconds: 60 });
    add("revenue_share_rules", `${id}_${svc}`, { brandId: id, service: svc, hostShareBps: 5000, effectiveAt: now });
  }
  for (const amount of [10000, 25000, 50000]) add("recharge_packages", `package_${id}_${amount}`, { brandId: id, label: `₹${amount / 100} recharge`, pricePaise: amount, creditPaise: amount, bonusPaise: amount === 10000 ? 1000 : 0, currency: "INR", enabled: true });
  add("cms_content", `welcome_${id}`, { brandId: id, key: "welcome", locale: "en", content: "Welcome to Connecto demo", published: true });
}
for (const [code, label] of [["en", "English"], ["hi", "Hindi"], ["mr", "Marathi"], ["ta", "Tamil"]]) add("languages", `lang_${code}`, { code, label, enabled: true });
for (const [slug, label] of [["casual", "Casual conversation"], ["music", "Music"], ["travel", "Travel"], ["movies", "Movies"]]) add("categories", `cat_${slug}`, { slug, label, enabled: true });
const customerIds = [customer, "demo_customer_aman", "demo_customer_neha"];
for (const [j, id] of customerIds.entries()) {
  add("users", id.slice(5), { role: "customer", displayName: ["Rahul", "Aman", "Neha"][j], accountStatus: "active", ageVerified: true, isDummy: true, brandIds, email: `${id}@example.invalid`, locale: "en" });
  add("customer_profiles", `profile_${id}`, { userId: id, languageIds: ["demo_lang_en", "demo_lang_hi"] });
  add("wallets", `wallet_${["rahul", "aman", "neha"][j]}`, { userId: id, currency: "INR", paidPaise: j === 0 ? 6500 : 0, promoPaise: j === 0 ? 1000 : 0 });
  add("notification_preferences", `prefs_${id}`, { userId: id, calls: true, messages: true, promotions: false });
}
const hosts = [
  ["priya", "Priya", true, "approved", 300, 500, 700],
  ["ananya", "Ananya", true, "approved", 400, 600, 900],
  ["riya", "Riya", false, "approved", 250, 450, 650],
  ["meera", "Meera", true, "approved", 300, 550, 800],
  ["sana", "Sana", false, "approved", 200, 400, 600],
  ["isha", "Isha", false, "pending", 300, 500, 700],
] as const;
for (const [j, [slug, name, online, approvalStatus, chat, audio, video]] of hosts.entries()) {
  const id = `demo_host_${slug}`;
  add("users", `host_${slug}`, { role: "host", displayName: name, accountStatus: approvalStatus === "approved" ? "active" : "pending", ageVerified: approvalStatus === "approved", isDummy: true, brandIds, email: `${id}@example.invalid`, locale: "en" });
  add("host_profiles", `profile_${slug}`, { userId: id, bio: `Demo profile: enjoys ${["music", "travel", "movies"][j % 3]} and friendly conversations.`, languageIds: ["demo_lang_en", j % 2 ? "demo_lang_mr" : "demo_lang_hi"], categoryIds: ["demo_cat_casual", `demo_cat_${["music", "travel", "movies"][j % 3]}`], approvalStatus, ratingCount: j === 0 ? 1 : 0, ratingSum: j === 0 ? 5 : 0, featured: j < 2 });
  add("host_availability", `availability_${slug}`, { hostId: id, online, chatEnabled: true, audioEnabled: true, videoEnabled: j !== 4, lastSeenAt: now });
  add("verification_reviews", `verify_${slug}`, { userId: id, status: approvalStatus, kind: "host", evidenceMediaIds: [], ...(approvalStatus === "approved" ? { reviewerId: admin, reviewedAt: now } : {}) });
  for (const [svc, amountPaise] of [["chat", chat], ["audio", audio], ["video", video]] as const) (rows.service_rates ??= []).push({ hostId: id, service: svc, rateVersion: 1, amountPaise, currency: "INR", unit: "minute", enabled: approvalStatus === "approved" && !(slug === "sana" && svc === "video"), updatedAt: now });
  add("earnings_accounts", `earnings_${slug}`, { hostId: id, currency: "INR", availablePaise: j === 0 ? 1250 : 0, heldPaise: j === 0 ? 500 : 0, paidOutPaise: 0 });
}
add("users", "admin", { role: "admin", displayName: "Demo Admin", accountStatus: "active", ageVerified: true, isDummy: true, brandIds });
add("staff_roles", "role_admin", { name: "Demo administrator", permissionKeys: ["hosts.review", "reports.review", "withdrawals.review", "finance.read"] });
add("staff_assignments", "staff_admin", { userId: admin, roleId: "demo_role_admin" });
add("favorites", "favorite_rahul", { customerId: customer, hostId: host });
add("payment_orders", "order_rahul", { userId: customer, brandId, packageId: `demo_package_${brandId}_10000`, amountPaise: 10000, creditPaise: 10000, bonusPaise: 1000, currency: "INR", provider: "demo", providerOrderId: "demo_order_001", providerPaymentId: "demo_payment_001", status: "paid", paidAt: now });
add("wallet_ledger_entries", "ledger_recharge", { walletId, operationId: "demo_recharge_001", paidDeltaPaise: 10000, promoDeltaPaise: 1000, reason: "recharge", referenceId: orderId });
const priceSnapshot = { amountPaise: 700, currency: "INR", unit: "minute", rateVersion: 1, hostShareBps: 5000, billingIncrementSeconds: 60 };
add("interaction_sessions", "session_video", { brandId, customerId: customer, hostId: host, service: "video", status: "completed", priceSnapshot, idempotencyKey: "demo_call_001", chargedPaise: 3500, connectedSeconds: 300, connectedAt: now, endedAt: end, endReason: "customer_ended" });
add("interaction_sessions", "session_missed", { brandId, customerId: customerIds[1], hostId: host, service: "audio", status: "missed", priceSnapshot: { ...priceSnapshot, amountPaise: 500 }, idempotencyKey: "demo_call_002", chargedPaise: 0, connectedSeconds: 0, endedAt: end, endReason: "timeout" });
add("interaction_sessions", "session_chat", { brandId, customerId: customer, hostId: host, service: "chat", status: "completed", priceSnapshot: { ...priceSnapshot, amountPaise: 300 }, idempotencyKey: "demo_chat_001", chargedPaise: 0, connectedSeconds: 0, endedAt: end, endReason: "demo_free_preview" });
add("wallet_ledger_entries", "ledger_call", { walletId, operationId: "demo_bill_001", paidDeltaPaise: -3500, promoDeltaPaise: 0, reason: "session_charge", referenceId: sessionId, createdAt: end });
add("billing_entries", "bill_video", { sessionId, operationId: "demo_bill_001", customerChargePaise: 3500, hostCreditPaise: 1750, platformPaise: 1750, paidPaise: 3500, promoPaise: 0, units: 5, createdAt: end });
add("billing_jobs", "job_video", { sessionId, operationId: "demo_bill_001", dueAt: end, state: "done", attempts: 1 });
add("session_events", "event_video_connected", { sessionId, type: "connected", operationId: "demo_connected", occurredAt: now });
add("session_events", "event_video_ended", { sessionId, type: "completed", operationId: "demo_completed", occurredAt: end });
add("earnings_ledger", "earning_call", { hostId: host, operationId: "demo_bill_001", availableDeltaPaise: 1750, heldDeltaPaise: 0, paidOutDeltaPaise: 0, reason: "session_credit", referenceId: sessionId, createdAt: end });
add("payout_accounts", "payout_priya", { hostId: host, provider: "demo", providerAccountRef: "demo_payout_ref", maskedLabel: "Demo account •••• 0000", status: "approved" });
add("withdrawal_requests", "withdrawal_priya", { hostId: host, payoutAccountId: "demo_payout_priya", amountPaise: 500, currency: "INR", status: "pending", operationId: "demo_withdraw_001" });
add("withdrawal_holds", "hold_priya", { withdrawalId: "demo_withdrawal_priya", hostId: host, amountPaise: 500, state: "held" });
add("earnings_ledger", "earning_hold", { hostId: host, operationId: "demo_withdraw_001", availableDeltaPaise: -500, heldDeltaPaise: 500, paidOutDeltaPaise: 0, reason: "withdrawal_hold", referenceId: "demo_withdrawal_priya" });
add("ratings", "rating_video", { sessionId, customerId: customer, hostId: host, stars: 5, comment: "Friendly conversation." });
add("conversations", "conversation_rahul_priya", { customerId: customer, hostId: host, brandId });
for (const [j, text] of ["Hello!", "Hi, how are you?", "Doing well, thanks!"].entries()) add("messages", `message_${j}`, { conversationId: "demo_conversation_rahul_priya", sessionId: "demo_session_chat", senderId: j === 1 ? host : customer, clientMessageId: `demo_message_${j}`, type: "text", text, deliveryStatus: "read", createdAt: new Date(now.getTime() + j * 1000) });
add("notifications", "notification_rahul", { userId: customer, brandId, type: "payment", title: "Recharge successful", body: "Demo wallet recharged with ₹100 plus ₹10 bonus.", referenceId: orderId });
add("reports", "report_demo", { reporterId: customerIds[1], reportedId: host, reason: "Demo support follow-up", status: "open", sessionId: "demo_session_missed" });
add("support_tickets", "ticket_demo", { userId: customerIds[1], subject: "Missed call", description: "Demo ticket: call was not answered.", status: "open", sessionId: "demo_session_missed" });
add("audit_events", "audit_approval", { actorId: admin, action: "host.approved", targetType: "user", targetId: host });

if (process.argv.includes("--day10-discovery")) {
  if (!process.env.MONGODB_URI?.startsWith("mongodb://127.0.0.1:27017/")) {
    throw new Error("Day 10 discovery fixtures require the local MongoDB replica set.");
  }
  const examples = [
    ["Gujarat", "Surat", "hi", "music"], ["Gujarat", "Ahmedabad", "en", "travel"],
    ["Maharashtra", "Pune", "mr", "movies"], ["Maharashtra", "Mumbai Suburban", "mr", "casual"],
    ["Tamil Nadu", "Chennai", "ta", "music"], ["Tamil Nadu", "Coimbatore", "ta", "travel"],
    ["Karnataka", "Bengaluru Urban", "en", "movies"], ["Karnataka", "Mysuru", "en", "casual"],
    ["Delhi", "New Delhi", "hi", "movies"], ["Rajasthan", "Jaipur", "hi", "travel"],
  ] as const;
  for (const [index, [state, district, language, category]] of examples.entries()) {
    const number = String(index + 1).padStart(2, "0");
    const customerId = `demo_day10_customer_${number}`;
    const hostId = `demo_day10_host_${number}`;
    const profileFields = { languageIds: [`demo_lang_${language}`], location: { state, district } };
    const accountFields = { accountStatus: "active", ageVerified: true, isDummy: true, brandIds };
    add("users", `day10_customer_${number}`, { ...accountFields, role: "customer", displayName: `Demo Customer ${number}` });
    add("users", `day10_host_${number}`, { ...accountFields, role: "host", displayName: `Demo Host ${number}` });
    add("customer_profiles", `day10_customer_profile_${number}`, { userId: customerId, ...profileFields });
    add("host_profiles", `day10_host_profile_${number}`, { userId: hostId, ...profileFields,
      bio: `Fictional Day 10 test profile for ${category === "casual" ? "casual conversation" : category}.`,
      categoryIds: [`demo_cat_${category}`], approvalStatus: "approved", ratingCount: 2,
      ratingSum: 6 + index % 5, featured: index < 2,
    });
    for (const [service, unit, amountPaise] of [["chat", "message", 150 + index * 25],
      ["audio", "minute", 500 + index * 75], ["video", "minute", 700 + index * 100]] as const) {
      (rows.service_rates ??= []).push({ hostId, service, rateVersion: 1, amountPaise, currency: "INR", unit, enabled: true, updatedAt: now });
    }
  }
}

try {
  const collections = new Set((await db.listCollections({}, { nameOnly: true }).toArray()).map(c => c.name));
  for (const name of Object.keys(schema)) if (!collections.has(name)) throw new Error(`Run db:setup first (missing ${name})`);
  let inserted = 0;
  for (const [name, documents] of Object.entries(rows)) {
    for (const document of documents) {
      const filter = name === "service_rates" ? { hostId: document.hostId, service: document.service } : { id: document.id };
      const result = await db.collection(name).updateOne(filter, { $setOnInsert: document }, { upsert: true });
      inserted += result.upsertedCount;
    }
  }
  console.info(`Seed complete: ${inserted} new documents; existing records preserved.`);
} finally {
  await closeDatabase();
}
