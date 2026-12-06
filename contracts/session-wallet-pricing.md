# Day 2 draft

| Collection | Initial fields | Indexes |
|---|---|---|
| service_rates | hostId, service, rateVersion, amountPaise, currency, unit, enabled, updatedAt | Unique hostId + service |
| interaction_sessions | customerId, hostId, service, status, priceSnapshot, createdAt, connectedAt, endedAt, nextDueAt | Customer and host history by createdAt, due work by status and nextDueAt |
| host_reservations | hostId, sessionId, expiresAt | Unique hostId, expiry lookup |
| wallets | userId, currency, paidPaise, promoPaise | Unique userId + currency |
| wallet_ledger_entries | walletId, operationId, paidDeltaPaise, promoDeltaPaise, reason, referenceId, createdAt | Unique walletId + operationId, wallet history by createdAt |

Keep timestamps in UTC and money in integer paise. Resolve final ID format and brand access rules with Arjun before adding validators. Snapshot the approved rate and billing rule on session creation. Create the reservation and session in one transaction. Release the reservation only when the session still owns it. Update balances conditionally and append the ledger record in one transaction so retries cannot double-charge or overdraw.

Proposed API examples for review:

- `GET /api/hosts/{hostId}/rates` → `{"rates":[{"service":"audio","amountPaise":500,"currency":"INR","unit":"minute","enabled":true,"rateVersion":1}]}`. The development route is available with `npm run dev` and `MONGODB_DB=connecto_dev` for active demo hosts such as `demo_host_priya`. The example shows one of Priya’s three rates.
- `GET /api/wallet` → `{"currency":"INR","paidPaise":5000,"promoPaise":1000}`. Derive the wallet owner from verified identity.
- `POST /api/sessions` with an `Idempotency-Key` header and `{"hostId":"host_example","service":"audio","rateVersion":1}` → `{"sessionId":"session_example","status":"ringing","priceSnapshot":{"amountPaise":700,"currency":"INR","unit":"minute","rateVersion":1}}`. Scope retries to the verified customer and reject mismatched request bodies for a reused key. Return a conflict for a stale rate or busy host.

The example rate is illustrative. Final billing increments, rounding, minimum charges, and promotion eligibility need product decisions.
