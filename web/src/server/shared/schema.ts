import type { Document, IndexDescription } from "mongodb";

const s = { bsonType: "string", minLength: 1 }, b = { bsonType: "bool" }, d = { bsonType: "date" };
const n = { bsonType: ["int", "long", "double"], multipleOf: 1, minimum: 0, maximum: Number.MAX_SAFE_INTEGER };
const p = { ...n, minimum: 1 }, delta = { ...n, minimum: -Number.MAX_SAFE_INTEGER }, bps = { ...n, maximum: 10000 };
const a = { bsonType: "array", items: s, uniqueItems: true }, o = { bsonType: "object" };
const e = (...values: string[]) => ({ enum: values });
const currency = e("INR"), service = e("chat", "audio", "video"), unit = e("minute", "message"), approval = e("pending", "approved", "rejected");
const u = (key: IndexDescription["key"], name?: string): IndexDescription => ({ key, unique: true, ...(name ? { name } : {}) });
const i = (key: IndexDescription["key"]): IndexDescription => ({ key });
function collection(required: Document, optional: Document, indexes: IndexDescription[]) {
  return { validator: { $jsonSchema: { bsonType: "object", required: Object.keys(required), properties: { ...required, ...optional } } }, indexes };
}
function entity(required: Document, optional: Document = {}, indexes: IndexDescription[] = []) {
  return collection({ id: s, createdAt: d, ...required }, { updatedAt: d, ...optional }, [u({ id: 1 }), ...indexes]);
}
const snapshot = collection({ amountPaise: p, currency, unit, rateVersion: p, hostShareBps: bps, billingIncrementSeconds: p }, {}, []).validator.$jsonSchema;
const profileLocation = collection({ state: s, district: s }, {}, []).validator.$jsonSchema;

// Application IDs are strings independent of MongoDB _id and future authentication IDs.
export const schema = {
  brands: entity({ name: s, slug: s, enabled: b, theme: o }, {}, [u({ slug: 1 })]),
  users: entity({ role: e("customer", "host", "admin"), displayName: s, accountStatus: e("active", "pending", "suspended", "deleted"), ageVerified: b, isDummy: b, brandIds: a }, { email: s, phone: s, contactPhone: s, avatarUrl: s, locale: s, birthDate: d }, [i({ role: 1, accountStatus: 1 }), i({ brandIds: 1 })]),
  auth_identities: entity({ userId: s, provider: s, providerUid: s }, {}, [u({ provider: 1, providerUid: 1 }), i({ userId: 1 })]),
  consents: entity({ userId: s, policy: s, version: s, acceptedAt: d }, {}, [u({ userId: 1, policy: 1, version: 1 })]),
  customer_profiles: entity({ userId: s, languageIds: a }, { bio: s, location: profileLocation, categoryIds: a }, [u({ userId: 1 })]),
  host_profiles: entity({ userId: s, bio: s, languageIds: a, categoryIds: a, approvalStatus: approval, ratingCount: n, ratingSum: n, featured: b }, { avatarUrl: s, galleryMediaIds: a, location: profileLocation }, [u({ userId: 1 }), i({ approvalStatus: 1, featured: -1 }), i({ languageIds: 1 }), i({ categoryIds: 1 })]),
  verification_reviews: entity({ userId: s, status: approval, kind: e("age", "identity", "host"), evidenceMediaIds: a }, { reviewerId: s, reviewedAt: d, reason: s, applicationDetails: collection({
    name: s, mobileNumber: s, gender: e("woman", "man", "non_binary", "self_describe", "prefer_not_to_say"),
    timeSlot: e("morning", "afternoon", "evening", "late_night"),
  }, {}, []).validator.$jsonSchema }, [i({ status: 1, createdAt: 1 }), i({ userId: 1 })]),
  languages: entity({ code: s, label: s, enabled: b }, {}, [u({ code: 1 })]),
  categories: entity({ slug: s, label: s, enabled: b }, {}, [u({ slug: 1 })]),
  host_availability: entity({ hostId: s, online: b, chatEnabled: b, audioEnabled: b, videoEnabled: b, lastSeenAt: d }, {}, [u({ hostId: 1 }), i({ online: 1, lastSeenAt: -1 })]),
  favorites: entity({ customerId: s, hostId: s }, {}, [u({ customerId: 1, hostId: 1 })]),
  service_rates: collection({ hostId: s, service, rateVersion: p, amountPaise: p, currency, unit, enabled: b, updatedAt: d }, {}, [u({ hostId: 1, service: 1 }, "unique_host_service")]),
  rate_rules: entity({ brandId: s, service, minPaise: p, maxPaise: p, hostEditable: b, unit, billingIncrementSeconds: p }, {}, [u({ brandId: 1, service: 1 })]),
  revenue_share_rules: entity({ brandId: s, service, hostShareBps: bps, effectiveAt: d }, {}, [u({ brandId: 1, service: 1, effectiveAt: 1 })]),
  rate_change_requests: entity({ hostId: s, service, proposedPaise: p, status: approval }, { reviewerId: s, reviewedAt: d }, [i({ status: 1, createdAt: 1 })]),
  interaction_sessions: entity({ brandId: s, customerId: s, hostId: s, service, status: e("ringing", "accepted", "connected", "completed", "rejected", "cancelled", "missed", "failed"), priceSnapshot: snapshot, idempotencyKey: s, chargedPaise: n, connectedSeconds: n }, { connectedAt: d, rtcEndedAt: d, rtcPresence: o, billingFinalizedAt: d, endedAt: d, ringingExpiresAt: d, nextDueAt: d, rtcRoomId: s, endReason: s }, [u({ customerId: 1, idempotencyKey: 1 }), i({ customerId: 1, createdAt: -1 }), i({ hostId: 1, createdAt: -1 }), i({ status: 1, nextDueAt: 1 })]),
  host_reservations: entity({ hostId: s, customerId: s, sessionId: s, expiresAt: d }, {}, [u({ hostId: 1 }), u({ customerId: 1 }), u({ sessionId: 1 }), i({ expiresAt: 1 })]),
  session_events: entity({ sessionId: s, type: s, operationId: s, occurredAt: d }, { actorId: s, metadata: o }, [u({ sessionId: 1, operationId: 1 }), i({ sessionId: 1, occurredAt: 1 })]),
  conversations: entity({ customerId: s, hostId: s, brandId: s }, { endedAt: d, endedBy: s, messageSequence: n }, [u({ brandId: 1, customerId: 1, hostId: 1 })]),
  messages: entity({ conversationId: s, sessionId: s, senderId: s, clientMessageId: s, type: e("text", "image"), deliveryStatus: e("sent", "delivered", "read") }, { text: s, mediaId: s, imageBytes: { bsonType: "binData" }, payloadHash: s, sequence: p }, [u({ senderId: 1, clientMessageId: 1 }), i({ conversationId: 1, sequence: -1 })]),
  media_assets: entity({ ownerId: s, purpose: e("avatar", "gallery", "chat", "verification", "report"), storageKey: s, mimeType: s, sizeBytes: n, access: e("private", "profile"), scanStatus: e("pending", "clean", "rejected") }, {}, [u({ storageKey: 1 }), i({ ownerId: 1 })]),
  ratings: entity({ sessionId: s, customerId: s, hostId: s, stars: { ...p, maximum: 5 } }, { comment: s }, [u({ sessionId: 1 }), i({ hostId: 1, createdAt: -1 })]),
  wallets: entity({ userId: s, currency, paidPaise: n, promoPaise: n }, {}, [u({ userId: 1, currency: 1 })]),
  wallet_ledger_entries: entity({ walletId: s, operationId: s, paidDeltaPaise: delta, promoDeltaPaise: delta, reason: e("recharge", "bonus", "session_charge", "refund", "adjustment", "expiry"), referenceId: s }, {}, [u({ walletId: 1, operationId: 1 }), i({ walletId: 1, createdAt: -1 })]),
  recharge_packages: entity({ brandId: s, label: s, pricePaise: p, creditPaise: p, bonusPaise: n, currency, enabled: b }, {}, [i({ brandId: 1, enabled: 1 })]),
  offers: entity({ brandId: s, code: s, bonusPaise: n, startsAt: d, endsAt: d, enabled: b }, {}, [u({ brandId: 1, code: 1 })]),
  payment_orders: entity({ userId: s, brandId: s, packageId: s, amountPaise: p, creditPaise: p, bonusPaise: n, currency, provider: s, providerOrderId: s, status: e("pending", "paid", "failed", "refunded") }, { providerPaymentId: s, paidAt: d, razorpayKeyId: s, customAmount: b }, [u({ provider: 1, providerOrderId: 1 }), i({ userId: 1, createdAt: -1 })]),
  provider_webhooks: entity({ provider: s, eventId: s, eventType: s, state: e("received", "processed", "failed"), receivedAt: d }, { processedAt: d, referenceId: s }, [u({ provider: 1, eventId: 1 }), i({ state: 1, receivedAt: 1 })]),
  billing_jobs: entity({ sessionId: s, operationId: s, dueAt: d, state: e("pending", "running", "done", "failed"), attempts: n }, { leaseUntil: d }, [u({ operationId: 1 }), i({ state: 1, dueAt: 1 })]),
  billing_entries: entity({ sessionId: s, operationId: s, customerChargePaise: n, hostCreditPaise: n, platformPaise: n, paidPaise: n, promoPaise: n, units: p }, {}, [u({ operationId: 1 }), i({ sessionId: 1, createdAt: 1 })]),
  earnings_accounts: entity({ hostId: s, currency, availablePaise: n, heldPaise: n, paidOutPaise: n }, {}, [u({ hostId: 1, currency: 1 })]),
  earnings_ledger: entity({ hostId: s, operationId: s, availableDeltaPaise: delta, heldDeltaPaise: delta, paidOutDeltaPaise: delta, reason: e("session_credit", "withdrawal_hold", "withdrawal_release", "payout", "adjustment"), referenceId: s }, {}, [u({ hostId: 1, operationId: 1 }), i({ hostId: 1, createdAt: -1 })]),
  payout_accounts: entity({ hostId: s, provider: s, providerAccountRef: s, maskedLabel: s, status: approval }, { encryptedDetails: s, retiredAt: d }, [u({ provider: 1, providerAccountRef: 1 }), i({ hostId: 1 })]),
  withdrawal_requests: entity({ hostId: s, payoutAccountId: s, amountPaise: p, currency, status: e("pending", "approved", "rejected", "processing", "paid", "failed"), operationId: s }, { reviewerId: s, reviewedAt: d, providerPayoutId: s, reason: s }, [u({ hostId: 1, operationId: 1 }), i({ status: 1, createdAt: 1 }), { key: { providerPayoutId: 1 }, unique: true, sparse: true }]),
  withdrawal_holds: entity({ withdrawalId: s, hostId: s, amountPaise: p, state: e("held", "released", "settled") }, {}, [u({ withdrawalId: 1 })]),
  blocks: entity({ blockerId: s, blockedId: s }, {}, [u({ blockerId: 1, blockedId: 1 })]),
  reports: entity({ reporterId: s, reportedId: s, reason: s, status: e("open", "reviewing", "resolved", "dismissed") }, { sessionId: s, evidenceMediaIds: a, reviewerId: s, resolution: s }, [i({ status: 1, createdAt: 1 })]),
  support_tickets: entity(
    { userId: s, subject: s, description: s, status: e("open", "processing", "in_progress", "waiting_for_customer", "resolved", "closed") },
    { assignedAdminId: s, sessionId: s, category: e("recharge", "safety", "cashback", "takedown", "other", "grievance"),
      priority: e("normal", "high"), transactionId: s, requestId: s, sequence: n, staffSequence: n, customerReadSequence: n, latestMessage: s },
    [i({ userId: 1, createdAt: -1 }), i({ status: 1 }),
      { key: { userId: 1, requestId: 1 }, unique: true, partialFilterExpression: { requestId: { $type: "string" } } }],
  ),
  support_ticket_messages: entity(
    { ticketId: s, sequence: p, author: e("customer", "support", "internal"), text: s },
    { requestId: s, image: { bsonType: "binData" } },
    [u({ ticketId: 1, sequence: 1 }),
      { key: { ticketId: 1, requestId: 1 }, unique: true, partialFilterExpression: { requestId: { $type: "string" } } }],
  ),
  device_tokens: entity({ userId: s, brandId: s, platform: e("android", "ios", "web"), token: s, active: b }, { callActions: b }, [u({ token: 1 }), i({ userId: 1, active: 1 })]),
  notifications: entity({ userId: s, brandId: s, type: s, title: s, body: s }, { readAt: d, referenceId: s }, [i({ userId: 1, createdAt: -1 })]),
  notification_preferences: entity({ userId: s, calls: b, messages: b, promotions: b }, {}, [u({ userId: 1 })]),
  staff_roles: entity({ name: s, permissionKeys: a }, {}, [u({ name: 1 })]),
  staff_assignments: entity({ userId: s, roleId: s }, {}, [u({ userId: 1, roleId: 1 })]),
  audit_events: entity({ actorId: s, action: s, targetType: s, targetId: s }, { metadata: o }, [i({ actorId: 1, createdAt: -1 }), i({ targetType: 1, targetId: 1 })]),
  outbox_events: entity({ eventKey: s, type: s, referenceId: s, payload: o, state: e("pending", "published", "failed"), attempts: n, nextAttemptAt: d }, {}, [u({ eventKey: 1 }), i({ state: 1, nextAttemptAt: 1 })]),
  cms_content: entity({ brandId: s, key: s, locale: s, content: s, published: b }, {}, [u({ brandId: 1, key: 1, locale: 1 })]),
  privacy_requests: entity({ userId: s, kind: e("export", "delete"), status: e("pending", "processing", "completed", "rejected") }, { completedAt: d }, [i({ userId: 1, createdAt: -1 }), i({ status: 1 })]),
} as const;
