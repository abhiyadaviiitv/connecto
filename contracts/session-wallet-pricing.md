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
- `POST /api/sessions` with a bearer token, an `Idempotency-Key` header and `{"brandId":"brand_example","hostId":"host_example","service":"audio","rateVersion":1}` starts a ringing call. The response includes `id`, `status`, `ringingExpiresAt`, and `priceSnapshot`. A replay returns the original call. A changed rate, reused key with a different request, or busy participant returns a conflict.
- `GET /api/sessions` returns `{"call":null}` or the current call for the authenticated customer or host. `GET /api/sessions/{sessionId}` returns the call to its participants.
- `PATCH /api/sessions/{sessionId}` with `{"action":"accept"}`, `{"action":"decline"}`, or `{"action":"end"}` changes the call state. The host answers and either participant can end an accepted call. The customer can also end a ringing request. Calls ring for 30 seconds and accepted calls have two minutes to connect. The expiry worker releases the reservation and records the terminal state. Reads, actions and competing requests also check expiry. Media connection and billing are later work.
- `POST /api/sessions/{sessionId}/rtc-token` takes a Firebase bearer token and returns `{appId, channel, uid, token, expiresAt}` for an eligible customer or host on an accepted call with a live reservation. Each participant gets a distinct Agora UID in the same room. Tokens last at most 60 seconds and expire within the connection window. Ending the call prevents further issuance. Previously issued tokens remain valid until they expire.
- `GET /api/sessions/history?limit=20` returns completed, missed, declined, cancelled, and failed audio/video calls for the signed-in participant and their brands. The response is `{calls, nextCursor}`, newest first. Pass `nextCursor` as the URL-encoded `cursor` query parameter to fetch the next page. The maximum page size is 50. Active calls remain available through `GET /api/sessions`.

The example rate is illustrative. Final billing increments, rounding, minimum charges, and promotion eligibility need product decisions.
