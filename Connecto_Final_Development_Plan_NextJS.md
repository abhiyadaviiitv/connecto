# Connecto: Step-by-Step Development Plan

**Team:** Abhijeet and Arjun  
**Version:** 3.0 — final technology and execution plan (Next.js / TypeScript)  
**Deadline:** 30 calendar days from kickoff; confirm actual working capacity  
**Purpose:** An internal working guide for two developers, including exactly what to build, how it works, who owns it, and how to combine the work.

## 1. What are we actually building?

Connecto is an adult-only social conversation platform. A customer adds money to a wallet, finds an approved host, and pays to communicate with that host through chat, audio calls or video calls. The host earns a portion of the charge. An administrator controls prices, approval, reports and payments.

Imagine this example throughout the document:

1. Rahul registers as a customer and verifies his phone number and age.
2. Priya registers as a host, submits her profile and identity verification, and waits for approval.
3. The administrator approves Priya. She goes online and enables audio and video services.
4. Rahul sees Priya's profile, language and approved video rate of ₹7/minute. He adds ₹100 to his wallet.
5. Rahul taps Video Call. Priya accepts. Their call begins. The agreed face-only privacy mask is applied before video is transmitted.
6. After five connected minutes, Rahul is charged ₹35 under a simple per-minute example. If the agreed host share is 50%, Priya earns ₹17.50 and the platform retains ₹17.50 before other applicable deductions.
7. Rahul can see the interaction and charge in Recent and Wallet. Priya sees her earnings and can later request a withdrawal. The administrator can investigate a dispute using permitted records.

All prices, billing units, revenue shares and withdrawal limits here are examples, not finalized business rules.

### The actual deliverables

| Deliverable | What it means |
|---|---|
| Mobile app A | First brand, Android and iOS, with both customer and host experiences |
| Mobile app B | Second brand with its own name, logo, styling and layout, same features |
| Mobile app C | Third brand with its own name, logo, styling and layout, same features |
| Admin website | A separate web dashboard for authorized client staff |
| Backend | One Next.js application serving mobile REST APIs and the admin website, plus a separate TypeScript worker for durable background jobs |
| Database | One central MongoDB database; sharing of accounts, hosts and wallets across brands still needs client confirmation |

Do not build three separate copies of the entire mobile project. Build the shared functionality once. Six platform builds (three Android and three iOS) will be generated from that shared project.

**What we can promise:** aim for tested release candidates in 30 days. The complete client scope is ambitious for two developers, particularly with custom video masking, payment integration, compliance and six builds. Store approval is not guaranteed. Any features deferred beyond day 30 must be explicitly approved by the client; they are not silently removed.

## 2. Understand our technology before starting

| Technology | What it does in this project | Who leads it |
|---|---|---|
| Flutter (Dart) | Creates the screens and mobile behavior on Android and iOS | Arjun, with Abhijeet building communication/payment screens |
| Next.js + TypeScript | One project for mobile REST APIs, server-side business logic and admin web screens | Abhijeet sets up; both write their modules |
| MongoDB Node.js driver | Typed document access and versioned database changes | Both; Abhijeet coordinates schema and migrations |
| Zod or equivalent | Validates incoming API bodies before processing them | Both |
| Node.js billing worker | Runs independently of HTTP requests; processes due sessions, retries and reconciliation | Abhijeet |
| MongoDB | Permanently stores users, sessions, messages, transactions and settings | Both, under Abhijeet's schema conventions |
| Redis (optional after initial prototype) | Temporary presence/cache or queue coordination; MongoDB remains authoritative for money and reservation | Abhijeet, with Arjun's presence module |
| Managed RTC SDK | Provides real-time audio and video transmission; we do not build a media server | Abhijeet |
| Firebase Authentication or chosen equivalent | Handles supported sign-in methods; backend still verifies users and permissions | Arjun |
| Firebase Cloud Messaging (FCM) | Delivers notifications about incoming calls, messages and account events | Arjun |
| Managed realtime/pub-sub service | Sends session events and chat updates to subscribed Flutter clients; backend still validates and persists messages | Abhijeet |
| Private object storage | Stores permitted chat attachments, photos and identity documents with restricted access | Both within owned modules |
| Next.js App Router (React) | Admin dashboard pages, layouts and server-side authorization within the same project as the API | Both in separate feature folders |
| Git / GitHub | Version control and collaboration | Both |

The exact RTC, identity, realtime and payment providers must be selected after the first technical tests and client approval. Prefer a managed realtime service with Flutter support and server-authorized private channels; for example, evaluate Ably, and switch only if the prototype or commercial terms require it. Do not build a custom Socket.IO server unless necessary. A managed SDK still requires our own call/session logic, permissions and billing. It does not replace the backend.

### How the pieces talk to each other

```mermaid
flowchart TD
    M[Three Flutter brands] --> S[Next.js APIs and admin pages]
    A[Admin browser] --> S
    S --> D[(MongoDB)]
    W[Node.js billing worker] <--> D
    S --> P[Payment and notification providers]
    S --> Q[Managed real-time channels]
    W --> Q
    M <--> Q
    M <--> V[Managed audio/video SDK]
    S --> V
    W --> V
```

The mobile app sends an API request when the user taps a button. The backend validates the request, performs the operation and returns a response. Flutter displays the result. For example, the mobile app does not directly change the database when a customer recharges; the backend credits the wallet only after confirming payment.

**API** means an agreed way for another part of the software to ask for information or request an operation. **Modular monolith** means we keep a single Next.js web/API project but divide its TypeScript server code into independent feature areas. The billing worker is a second process from the same repository and imports the same server business functions; it is not another independent business backend. Arjun does not need to learn Java, Spring annotations or a separate React framework setup.

## 3. Final division: no task without an owner

Abhijeet owns everything about a paid conversation and the money behind it. Arjun owns the people, profiles, discovery, overall mobile application, and operational workflows. Each person builds their feature on the backend and, where assigned below, in Flutter or the Admin website too.

| Feature | Abhijeet builds | Arjun builds |
|---|---|---|
| Project foundation | Next.js server foundation, MongoDB, database conventions, worker and initial shared APIs | Flutter and Next.js admin page foundations, themes and navigation |
| Login and security | Uses the verified identity in his APIs | Authentication backend and all login/onboarding screens |
| Host profile and verification | Uses approved host ID and checks eligibility when starting sessions | Profile backend, verification workflow, customer-facing profiles and admin approval |
| Search and discovery | Supplies the current approved prices and busy state | Search/filter APIs, home and profile screens |
| Availability | Reserves hosts during paid sessions; releases them afterward | Online/offline and per-service switches, visibility and timing |
| Chat | Backend, Flutter chat, attachment workflow, history, paid duration | Notification delivery, report/block workflow |
| Audio/video | Call backend, real-time SDK, both participants' call screens, face filter | Platform navigation, notification delivery and shared UI support |
| Wallet/recharge | Backend, payment provider, Flutter recharge and history, admin finance screens | Link wallet screen into customer navigation |
| Billing/prices/earnings | All calculations, database records, rate rules, finance admin UI | Display rates and host earnings, build editable host-rate form if enabled |
| Withdrawals | Provide safe operations to hold, release and settle earnings | Request API, host withdrawal screens, admin payout review |
| Moderation and privacy | Enforce blocked/suspended users in chat/calls; expose permitted records | Report/block backend and UI, support, moderation queue, privacy settings |
| Notifications | Tell Arjun's notification module when events happen | Build notification module and device delivery |
| Analytics/audit | Provide wallet, session and revenue totals; record financial actions | Dashboard, nonfinancial metrics, staff permissions, common access logs |
| Branding/localization | Enforce agreed brand access rules in backend; make his screens theme-aware | All three brands, localized UI, build configuration and app store assets |
| Testing/release | Backend and owned mobile features | Mobile/admin integration, build and device testing |

This is a balance of technical difficulty rather than number of features. Abhijeet has the hardest uncertain feature (face filtering) and financial correctness. Arjun has a large number of screens plus backend account, moderation and operational modules. Reassess workload every three days. If one person falls behind, transfer a clearly isolated task by agreement; do not have both edit the same feature without coordination.

## 4. Abhijeet's work — explained step by step

### A01. Create the backend foundation

**Why:** both developers need the same server project, database connection and conventions. Set this up once before parallel work.

**Build:** Next.js App Router project in TypeScript, feature folders, server-only services, MongoDB client and connection, environment configuration, schema validation, OpenAPI/API examples, shared error response, health endpoint and versioned MongoDB index and validator changes. Add a Node.js worker entrypoint, documentation and optional local Docker Compose for dependencies. Add `.env.example` and instructions, never actual secrets.

**How Next.js backend works:** `app/api/hosts/route.ts` exports a `GET` handler for Flutter. That handler validates identity, reads the appropriate service and returns JSON. A protected admin page under `app/(admin)/` calls the same server service (with authorization) rather than rewriting the logic. Put decisions such as pricing, billing and eligibility in `src/server/modules/`, not inside UI components. The MongoDB driver executes typed document queries. Route handlers must validate request input and check authorization even if the admin UI hides a button.

**Deployment choice:** use a Node.js-compatible managed host (evaluate Railway or Render) supporting a persistent worker separately from the Next.js process, plus managed MongoDB. Confirm current plan pricing, region, backups, runtime limits and provider availability before purchase. Do not run the billing worker as a Next.js API timer. Keep dependencies and Node version pinned; both developers run the same lockfile.

**Arjun needs from you:** a working backend startup command, database setup, API base URL and examples of adding a feature.

**Finished when:** both can run the same backend and test database on their own laptop; one example endpoint responds; the local replica set starts and the health endpoint verifies database connectivity.

### A02. Pricing system

**Why:** one authoritative price must be used for every screen and charge.

**Build:** database records for service rates, global/per-host limits and fixed or editable pricing. Admin can change permitted rates. The host can propose changes only where allowed. Validate the rules on the backend. Return effective approved rates for chat, audio and video.

**Arjun needs from you:** an API that returns the rates to display and an API that validates a host's requested change. He does not create a second pricing table. See the pricing handoff example in section 6.

**Finished when:** if an administrator sets video to ₹7/minute, the customer sees ₹7 and the billing engine uses ₹7 under the same rule. If the host enters an amount outside allowed limits, the backend rejects it.

### A03. Call requests and host reservation

**Why:** two customers must not accidentally connect to the same host at once.

**Build:** a session record, request/accept/reject/end APIs and events, a short ringing timeout, atomic reservation and release, missed-call status, and reconnect handling. Atomic means only one competing request can successfully take a free host: checking whether someone is available and reserving them must not be two unsafe independent operations. Use a transactional database reservation as the durable source of truth; temporary Redis coordination can supplement it. Agree on a unique active reservation per participant and use database transaction/constraint protection with retry for competing requests. Next.js route handlers and the worker call the same session service.

**Example:** Rahul and Aman tap Call at nearly the same time. Rahul obtains the reservation. Aman's API response says the host is busy; his screen updates and he can choose another host. If Priya rejects or fails to answer before timeout, release the reservation. Do not charge Aman or Rahul for an unconnected call. Do not open two simultaneous paid sessions for the same participant.

**Arjun needs:** a way to display effective status (offline, available, ringing/busy) and session summaries in Recent. Arjun owns whether the host wants to receive calls; you own whether a host is occupied.

**Finished when:** automated tests simulate competing requests and only one succeeds; rejection, cancellation, timeout and ending a call release the host correctly.

### A04. Audio and video SDK

**Why:** a professionally managed real-time communication (RTC) service handles media transport and network adaptation, saving weeks compared with building our own.

**Build:** Flutter integration for audio and video, backend-issued short-lived session credentials that authorize only the participants, call screens for customer and host, incoming-call accept/reject, microphone and camera controls, speaker routing, end, duration, reconnect and clear errors. Use provider events and backend state to establish actual connected call time rather than trusting a user's mobile timer. Validate the provider's ability to stop unauthorized or expired sessions.

**Finished when:** two approved test accounts can call on separate real devices; either can end; declined/failed calls are not charged; the backend records start and end; a lost network can be handled safely. Test foreground and background incoming calls on both platforms.

### A05. Face-only video privacy filter — start before everything else is dependent on it

Normal background blur leaves the body visible. Our requirement is more restrictive: only the chosen face should be visible, and everything else should be masked/blurred. Confirm whether it applies to both participants and whether opaque masking is acceptable in uncertain frames.

**Flow:** camera frame → detect and track face → generate face region → mask outside face → send only processed frame to the SDK. Never deliberately fall back to raw camera output if tracking fails. If no face is reliably detected, fully mask or pause outgoing video. Test startup, poor lighting, movement, multiple faces, rotation, disconnect/reconnect and low-end hardware. Keep report/block/end controls and prohibit inappropriate use independently of the filter.

**First three days:** check the provider supports outgoing custom video processing on Android and iOS, build a small prototype (not the final UI), measure smoothness and verify the remote receiver sees only processed output. If iOS access or custom processing fails, escalate the technical risk to the client immediately before promising the feature. Do not use a cosmetic overlay on the sender's screen as if it protected the received video.

**Finished when:** the filter is consistently applied before transmission in agreed test cases, performance is acceptable on target phones, no unprocessed frame appears during failures, and the behavior is documented. Filtering does not guarantee that all harmful content can be prevented; moderation remains mandatory.

### A06. Real-time chat and images

**Why:** the client requires paid text chat, not only video and audio.

**Build:** chat request and acceptance, authorized subscriptions to managed private realtime channels, message send/receive, delivery state, timestamps, history with pagination, permitted image uploads and download access, retries without duplicate messages, and end-chat control. Validate that the sender belongs to the conversation and that the session permits the message. Use a message ID for deduplication. Flutter submits the message to an authenticated Next.js endpoint; the server validates membership, persists the message, and publishes the permitted event to the recipient's authorized channel. The service is a delivery mechanism, not the message database. On reconnect, fetch missed messages from the API. Never expose a provider master key or permit clients to publish unrestricted paid-session events. Apply content/file limits and retention policy. Arjun builds the notification interface and moderation queue; call his services instead of duplicating them.

**Example:** Rahul starts a chat request while Priya is online. Priya accepts. Their paid chat begins only according to the agreed billing rules. Rahul sends a text and a permitted photo. Priya sees it in real time. If Priya is offline, do not start a paid live session; optionally allow an approved callback/message request without pretending it is live.

**Finished when:** two accounts exchange messages reliably, history updates after reconnect, an unrelated user cannot read the conversation, reports work, and paid duration ends correctly.

### A07. Wallet and recharge

**Why:** a wallet is a record of money, not just a number on a user profile.

**Build:** recharge package APIs and admin configuration, payment checkout integration with an approved provider, transaction history, separate paid and promotional balances, expiry/eligibility rules, and wallet ledger. A ledger is a transaction history in which every balance change has its reason, amount, timestamp and unique reference. Store money as integer paise: ₹7.50 = 750 paise, instead of using binary floating point for financial calculations.

**Payment example:** Rahul buys ₹100 credit. Backend creates a payment order. The provider processes the payment. Backend verifies the provider-confirmed result, then records one +₹100 credit. A repeated confirmation does not create a second credit. Pending or failed payments do not add spendable money. Refunds and adjustments create referenced entries instead of silently deleting history.

| Ledger entry | Amount | Running example balance |
|---|---:|---:|
| Confirmed recharge | +₹100 | ₹100 |
| Connected call charge | -₹35 | ₹65 |
| Confirmed refund | +₹5 | ₹70 |

**UI:** customer wallet, add balance, package list, checkout, success/pending/failure and transactions. Admin financial screens: packages, offers, payments, reconciliation, refund/adjustment with reason.

**Finished when:** duplicate callbacks, retries and concurrent charges cannot create incorrect balances. Use payment sandbox before real funds. Verify store payment rules and provider acceptance with client before deciding on wallet top-up method.

### A08. Billing engine and host earnings

**Why:** the same charging logic should work for chat, audio and video; Flutter cannot be trusted as the money authority.

**Build:** one shared `InteractionSession` model with customer, host, service type, agreed rate, billable period, state, connected and ended timestamps, billing-rule snapshot, revenue-share snapshot and final charge. Snapshot means copying the actual approved settings into that specific session, so a later admin price change does not alter an ongoing session unexpectedly.

**Example:** at ₹7/minute, a five-minute connected call costs ₹35. At 50% share, host earns ₹17.50 before applicable adjustments. If billing is per second rather than complete minutes, a formally agreed rounding rule is needed. At insufficient balance, stop the paid interaction through backend/provider control. Reserve/debit allowable amounts safely, never let competing operations spend the same balance, and reconcile the final charge. Repeated end events must settle once.

**Background worker — how it works:** A normal Next.js API route returns after handling a request; it is not a reliable continuous charging timer. Store the session status, connected time, reserved balance, next due time and settlement state in MongoDB. A separately deployed Node.js process wakes to claim due work, invokes shared billing services, persists changes transactionally, and schedules the next due work or closes the session. Jobs survive restarts because the due state is stored in the database. Use transaction/lease-based claims, unique operation references and safe retries so another worker instance or repeated webhook cannot double-charge. Use timestamps and authoritative connected/session events rather than counting how many times a timer fired. Implement recovery for abandoned reservations, provider disconnects and pending settlements; monitor worker health and oldest due job. Choose and test a provider-supported way to stop the media session on balance exhaustion, including missed events/restart scenarios. The client timer is display-only.

For money movements spanning documents, use MongoDB replica-set transactions, conditional balance updates, unique indexes and bounded retries. Do not treat separate read, check and update calls as an atomic transaction.

| Concept | Meaning |
|---|---|
| Idempotent | Repeating the same payment or settlement does not repeat its financial effect |
| Revenue share | Division of an eligible charge into host earnings and platform amount |
| Reconciliation | Checking that provider payment records, wallet entries and earnings agree |
| Pending earnings | Amount not currently withdrawable under the agreed policy |

Arjun builds the host earnings display, so provide readable summary and history APIs: available, pending, paid/held amounts and session-wise breakdown. Admin reporting also consumes the same records.

**Finished when:** tests cover insufficient balance, different rates, duplicate settlement, network loss, refunds, concurrent sessions and rate changes. Settlement totals can be independently checked from the ledger.

### A09. Provide safe withdrawal operations and deploy backend

Arjun owns the withdrawal request and administrator approval process. You own the actual earnings ledger. Expose three operations that his module can call: hold funds when requesting withdrawal; release them if rejected or cancelled; settle the hold exactly once after an authorized payout is confirmed. This prevents a host from requesting the same money twice. Document what happens if payout fails or remains pending.

You also own backend staging and production configuration, private secrets, backups, health checks, monitoring and database migrations. Both must review release checks. Do not use production money in development tests.

## 5. Arjun's work — explained step by step

### B01. Flutter and Admin project foundation

**Build:** common Flutter app entrypoint, navigation, state management (the method for keeping screen data current), shared network client, token handling, error/loading widgets, themes and reusable components. Separate customer and host home navigation. Initialize the admin route group inside the shared Next.js application with login layout, sidebar and protected pages. Implement the admin server-side authorization checks in collaboration with Abhijeet; never rely solely on client navigation guards. Abhijeet creates his own feature screens under separate folders, but uses your common components and navigation conventions.

**Finished when:** both developers can run the Flutter app, navigate to placeholder feature screens and run the admin website. The codebase has a shared styling system and at least a basic brand configuration from day one.

### B02. Authentication, roles and adult checks

**Build:** phone OTP, verified email, Google Sign-In, logout/recovery, consent, date of birth, customer/host selection, and role-based backend authorization. Authentication proves who the person is; authorization controls what they may do. Example: Rahul cannot gain admin access by changing a local Flutter role variable. A host applicant cannot offer paid services until verified and approved. Collect and enforce age requirements according to the agreed verification standard; a simple checked box is not identity verification.

**Handoff:** the backend makes verified user ID, role, account status and age/approval eligibility available to Abhijeet's services. Use the same verified identity in all APIs, not a customer-supplied user ID as proof of identity.

**Finished when:** all agreed sign-in methods work, underage registration is blocked, and customers/hosts/admin staff cannot access unauthorized functions.

### B03. Customer and Host profiles, verification

**Build:** customer profile editing, host registration form, date of birth, gender if required, state/district, languages, categories, biography, photos, preferred working hours, consent and private host verification uploads. Create admin review UI and statuses: pending, approved, rejected, changes requested, suspended. Store verification details privately; only authorized staff can access them. Clarify the client's AI profile-photo wording and avoid misleading identities.

**Finished when:** a host can complete an application, staff can review it with a reason, an approved profile becomes discoverable, and an unapproved or suspended profile cannot start paid interactions.

### B04. Home, discovery, profile details, Recent and pricing interface

**Build:** customer Home with relationship/friendship/conversation categories; list/grid of hosts; filters for state/district, category, languages, availability, rating and price; detailed profile and action buttons. Customer bottom navigation is Home and Recent per the brief. Add links to wallet/settings. Build history displays using Abhijeet's session and message summary APIs. Show the rate and billing rule before a customer starts a paid interaction.

**Important:** Abhijeet returns approved rates; your UI and filter use those values. You can build the screen before his API exists using shared fake data. Do not hard-code prices permanently.

**Finished when:** the customer can find a verified host, see current status and rate, begin the requested service through Abhijeet's API and review previous interactions.

### B05. Host dashboard and availability

**Build:** host status switch, individual chat/audio/video toggles, working schedule, host profile and pricing settings, incoming interaction entry points linked to Abhijeet's screens, earnings overview and withdrawal navigation.

**Example:** Priya enables audio and disables video. Her customer card shows only audio available. If Priya is on an audio call, Abhijeet's reservation takes priority and displays Busy even though she is still willing to receive calls. Ending the call returns her to the appropriate status based on her switches and presence. A disconnected or expired presence should not pretend to be available.

**Finished when:** changes are reflected correctly from a second device, including when the host becomes busy during a session.

### B06. Notifications

**Build:** device token registration, user notification preferences, FCM/push dispatch, templates for messages, incoming/missed calls, payments, host approval, withdrawal and support. Abhijeet tells the notification service when a message arrives or a call rings; your module sends the notification to the correct recipient. Do not expose private message text on a locked device unless the user enables previews. Plan and test platform-specific incoming-call delivery and permissions.

**Finished when:** recipients, including real devices in permitted background states, receive correct notifications; a tap opens the appropriate screen; preference and privacy behavior is correct.

### B07. Earnings display and withdrawals

**Build:** earnings summary and itemized history using Abhijeet's APIs; withdrawal request form with approved payout details, minimum/maximum/frequency validation; request statuses and history; administrator approval/reject/hold/mark-paid pages and audit reasons.

**Example:** Priya earns ₹700 and the configured minimum is ₹500. She requests ₹500. Abhijeet's ledger module holds ₹500; only ₹200 remains available. Admin rejects: funds are released back. Admin pays successfully: the held amount is settled, not deducted a second time. Do not edit earnings values directly in your withdrawal code.

**Finished when:** multiple requests cannot exceed available earnings, staff actions are authorized and recorded, and host sees the correct result.

### B08. Reports, safety, privacy and support

**Build:** report and block buttons on profiles and communication views, categories of complaints, moderation queue, staff notes, warnings, feature restrictions, suspension, appeal/support process, urgent safety escalation, account deletion request, privacy settings and consent notices. Make block status available to Abhijeet's call/chat backend. Prohibit harassment, minors, sexual activity, exposure, exploitation, scams and other disallowed conduct. No audio/video recording by default. Message access for support/safety must be authorized, justified, logged and limited to the documented retention policy; coordinate message deletion or legal/safety holds with Abhijeet.

**Finished when:** a blocked pair cannot initiate a new interaction; serious misconduct can be escalated, staff permissions are restricted, and authorized records are accessible only for valid purposes.

### B09. Admin operations and analytics

**Build:** users/hosts listing, verification queue, moderation, withdrawal management, staff roles and 2FA, dashboard, languages/category/content settings, FAQs, banners, notifications, controlled exports and audit log. Abhijeet builds finance pages and provides revenue, wallet, session and earnings data. Your dashboard assembles the metrics using agreed APIs.

**Finished when:** the relevant staff can perform permitted actions, unauthorized staff are denied, actions have reasons and audit entries, and financial analytics come from actual backend records.

### B10. Languages, design and three branded variants

**Build:** common localization system (English, Hindi, Bengali and Telugu as initial scope), reusable components, separate brand names, logos, colors, typography, splash screens, home/profile layouts, Android package IDs, iOS bundle IDs and store assets. Each variant imports the same login, wallet, chat, call and other feature implementations. Ensure all screens including Abhijeet's use the shared theme.

**Finished when:** each brand looks distinct, uses correct configuration, and both roles complete the same tested user journeys on Android and iOS. Do not duplicate business logic or create fake accounts to simulate a separate product. See section 10 for publication risks.

## 6. How the two developers connect their work (API handoffs)

This section is important: a contract is simply an agreement on what one feature provides and what another feature expects. It is not a legal document or additional business feature. It can be an API request/response example or an interface between TypeScript server modules.

### Example 1: Pricing contract

Arjun controls the screen where a customer sees host prices. Abhijeet controls the actual approved prices and charging logic. If both independently store prices, Arjun might show ₹7 and Abhijeet might charge ₹10. To prevent this, Abhijeet provides one API, documented in `contracts/`.

Illustrative API (final endpoint naming agreed on day 2):

```http
GET /api/hosts/123/pricing
```

```json
{
  "hostId": "123",
  "currency": "INR",
  "billingUnit": "MINUTE",
  "chatRatePaise": 200,
  "audioRatePaise": 500,
  "videoRatePaise": 700,
  "hostCanEdit": true
}
```

Arjun converts 700 paise into ₹7 for display. For changing a rate, Arjun builds the form and calls Abhijeet's update API; the backend validates the authenticated host and admin limits. When a session begins, Abhijeet snapshots the agreed price. If discovery needs many hosts, use a batched discovery response with the same authoritative pricing fields rather than making one request for every card.

### Example 2: Authentication handoff

Arjun builds login and account verification. After login a verified token is available to the app. Abhijeet's chat/wallet/call APIs receive this token and obtain the verified identity from shared backend security code. A mobile request asking to read someone else's wallet is denied unless the verified identity is authorized.

### Example 3: Availability handoff

Arjun owns the host's willingness and online presence. Abhijeet owns the reservation while a session is ringing or active. Effective availability is derived using both. For example, `online=true`, `videoEnabled=true`, `occupied=true` means display Busy, not Available. Both consume one shared effective status; do not maintain separate contradictory busy flags.

### Example 4: Withdrawal handoff

Arjun creates the withdrawal request and dashboard. Abhijeet provides ledger operations. Arjun calls `holdEarnings(requestId, amount)`, `releaseHold(requestId)` or `settleHold(requestId, payoutReference)` through the agreed finance service. These names are illustrative. The service validates amounts and rejects duplicate financial effects; Arjun cannot directly change the earnings database.

### Example 5: Notification and safety handoff

When a call request starts, Abhijeet generates a `CALL_RINGING` event containing the session ID and permitted recipient information. Arjun's service dispatches a notification. Conversely, before a call or message, Abhijeet checks Arjun's safety service for account restrictions and blocks. Both features have one source of truth.

### Master handoff checklist

| Data or action | Owner who supplies it | Other developer uses it for |
|---|---|---|
| Verified user ID, role, status | Arjun | Authorization in financial and communication modules |
| Approved host, categories, languages | Arjun | Session eligibility and interaction records |
| Price, billing rules | Abhijeet | Discovery, rate UI, host settings |
| Online intent and service toggles | Arjun | Checking availability |
| Busy status and session history | Abhijeet | Host cards, Recent, admin records |
| Wallet and earnings summary | Abhijeet | Host dashboard and admin metrics |
| Hold/release/settle earnings | Abhijeet | Arjun's withdrawal workflow |
| Block/suspension eligibility | Arjun | Chat/call permission and termination rules |
| Notification delivery | Arjun | Abhijeet's call, chat and wallet events |
| Audit event recording | Arjun | Both record actions, access and reasons |

### How to work before APIs are finished

Suppose Abhijeet has not implemented pricing yet. He and Arjun agree on the JSON shape above. Arjun saves example data in the shared contracts/mock fixtures directory and builds the Flutter screen against a mock repository returning that exact structure. Later he switches to the real API client and runs integration tests. Neither waits for the other to finish their whole module. If the contract must change, discuss it first, update its example and both affected tests in the reviewed change.

## 7. Database plan: start with a simple shared model (MongoDB)

These are planned document collections. Agree on document relationships, indexes and validators before applying versioned database changes. Each collection has one owner.

| Data group | Examples of tables | Owner |
|---|---|---|
| Identity | users, role assignments, consent, host_profiles, verification_reviews | Arjun |
| Discovery | categories, languages, host categories/languages, availability, ratings | Arjun |
| Pricing | service_rates, rate_rules, revenue_share_rules | Abhijeet |
| Communication | interaction_sessions, conversations, messages, media references | Abhijeet |
| Payment and wallet | payment_orders, recharge_packages, offers, wallets, wallet_ledger_entries | Abhijeet |
| Earnings | earnings_ledger, withdrawal_holds | Abhijeet |
| Withdrawals | withdrawal_requests, payout review records | Arjun |
| Operations | reports, blocks, support, device_tokens, staff_roles, permissions, audit_events | Arjun |
| Branding | brand configuration and approved brand access rules | Both, Arjun UI and Abhijeet backend configuration |

Use one durable user ID across modules and agreed brand access. Add durable billing due-work records, operation references and provider webhook receipts so retry/recovery is safe. Typed documents, collection validators, unique indexes and transaction rules represent this data model. Use timestamps in UTC internally; display in the user's local time. Keep identity documents and private message media in restricted storage with database references. Database migrations are shared and must not collide: choose a migration naming/version convention together; Abhijeet coordinates shared migration ordering. Never modify a migration already run in shared staging; add a new correction migration. Back up real data and test recovery before release.

## 8. Repository layout and file ownership

Create one GitHub repository. Git tracks changes to your files; GitHub is the shared place where branches and reviews live. Start with this proposed structure:

```text
connecto/
  web/                           # Next.js: mobile APIs AND admin UI
    app/
      api/
        auth/, users/, hosts/     # Arjun
        discovery/, availability/ # Arjun
        notifications/, reports/  # Arjun
        withdrawals/              # Arjun
        sessions/, chat/, calls/  # Abhijeet
        wallet/, payments/        # Abhijeet
        earnings/, pricing/       # Abhijeet
        admin/                    # separate finance/user subfolders by owner
      (admin)/
        finance/                  # Abhijeet
        users/, hosts/, moderation/, withdrawals/, analytics/ # Arjun
      layout.tsx                  # Arjun, coordinate shared edits
    src/server/modules/
      auth/, profiles/, discovery/, availability/       # Arjun
      moderation/, notifications/, withdrawals/, audit/ # Arjun
      sessions/, chat/, calls/, pricing/, wallet/       # Abhijeet
      payments/, billing/, earnings/                    # Abhijeet
    src/server/shared/           # common config/db/validation; reviewed
    src/server/shared/db.ts      # shared MongoDB client
    worker/
      index.ts                   # Abhijeet: separate Node.js process
    src/components/             # admin UI shared components; Arjun
    package.json                # coordinate dependency changes
  mobile/                       # Flutter shared app
    lib/core/, lib/brands/       # Arjun
    lib/features/auth/, customer/, host/, withdrawals/, settings/ # Arjun
    lib/features/chat/, calls/, wallet/ # Abhijeet
  contracts/                    # both: APIs, events, mock data
  infra/                        # Abhijeet: deployment configuration
  docs/                         # both: decisions, instructions, acceptance
```

Do not create a separate backend for each brand or a separate Git repository for each developer. Use packages/folders inside the same project to reduce overlap. Within Flutter, Arjun owns the global router, theme and package manifest; Abhijeet asks him to add new call/chat/wallet routes or submits a coordinated small PR. Within Next.js, Abhijeet owns shared server configuration, MongoDB and worker setup; Arjun owns shared admin layout and authentication. Both coordinate changes to schema, package.json, lockfile and common interfaces. Mobile code never imports the server modules. The Next.js API and worker share server-only TypeScript functions. Both must communicate before changing those files.

## 9. Git merging strategy for two people (complete beginner workflow)

### What each term means

| Term | Meaning |
|---|---|
| Repository | The project and tracked history of its files |
| Commit | A saved snapshot of a small completed change |
| Branch | A separate line of development where unfinished work does not affect shared code |
| Push | Upload local commits to GitHub |
| Pull | Download and integrate changes from GitHub |
| Pull request (PR) | Request to review and combine one branch into another |
| Merge | Combine compatible changes into the destination branch |
| Conflict | Two changes overlap and Git cannot safely choose the correct combined version |
| CI | Automatic build/test checks on GitHub before merging |
| Staging | Shared test deployment used to try integrated code before production |

### Branch structure

```mermaid
flowchart TD
    D[develop: shared testing] --> A[feature wallet]
    D --> B[feature host onboarding]
    A --> P1[Reviewed pull request]
    B --> P2[Reviewed pull request]
    P1 --> I[develop: integrated updates]
    P2 --> I
    I --> T[Staging acceptance tests]
    T --> M[main: reviewed release]
```

`main` is the stable release branch. `develop` contains integrated work. Each feature gets its own temporary branch; do not keep permanent `abhijeet` and `arjun` branches for an entire month. Protect main and develop with required reviews/checks where available. Do not directly commit to main or force-push shared branches.

### First task: example for Abhijeet

After both clone the repository and develop already exists, Abhijeet creates a wallet feature branch:

```bash
git switch develop
git pull --ff-only origin develop
git switch -c feature/ABH-01-wallet-ledger
```

Implement the feature, run relevant tests and inspect changes. Stage only files belonging to your task (example paths):

```bash
git status
git add web/src/server/modules/wallet/ web/app/api/wallet/  # adjust to actual changed files
git diff --cached
git commit -m "Implement wallet ledger and balance summary"
git push -u origin feature/ABH-01-wallet-ledger
```

Open GitHub → Pull Requests → New Pull Request → base: `develop`, compare: `feature/ABH-01-wallet-ledger`. Include purpose, changes, test results, screenshots for UI, migration/API notes. Request Arjun's review. Fix feedback, wait for tests, then squash merge via GitHub. Squash merge combines multiple feature commits into one clean commit on develop. Delete the feature branch after merge.

Arjun follows the same process for `feature/ARJ-01-host-onboarding`, changing only his feature files.

### Example of parallel work and integration

On Monday, Abhijeet builds rates API, Arjun builds profile UI from example JSON. Abhijeet merges his API PR into develop. Arjun updates his feature branch before switching from fake data to real data. They test that the profile shows the real rate. Arjun then merges his PR. Both branches have stayed independent, and the shared application now contains both features.

### If someone else merges while you are working

Commit your own complete or temporary work safely on your feature branch first. Then:

```bash
git fetch origin
git switch feature/ARJ-01-host-onboarding
git merge origin/develop
```

If there is no conflict, test and push normally. If Git reports a conflict, open the affected file, discuss with the owner, combine the intended changes, remove conflict markers, run tests, stage the resolved files and commit the merge. Do not choose one entire version without understanding what it deletes. If unsure, stop and review together rather than using reset or force-push commands.

### Daily routine (every working day)

1. Morning: look at the issue board together for 15 minutes. Confirm each person's task, dependencies and API changes.
2. Start from current develop; create one feature branch for the task.
3. Develop independently, using agreed fake data when dependencies are unfinished. Commit small coherent changes.
4. Open PRs early; keep changes small enough for a real review. The other person reviews. Automated checks run on the PR.
5. Merge tested compatible changes to develop throughout the day. Deploy integrated develop to staging as appropriate.
6. Evening: jointly test one complete customer-to-host flow and record bugs. Keep develop working; fix blocking regressions before adding more work.

PR is not Done merely because the code compiles. It needs review, meaningful tests and correct contract behavior. Never commit payment keys, service account files, identity documents or production personal data. Keep secrets in protected configuration.

## 10. Why three applications do not require three times the code

Arjun creates three brand configurations. A build flavor is a way of building the same Flutter project with different configuration and resources. Each flavor will have unique Android application ID and iOS bundle ID, app name, icons, colors, images and selected layout components. All features remain common.

Example: brand A uses a card grid, brand B a list and brand C a visually distinct profile presentation. All three call the same host discovery API and open the same reusable call screen adapted to their theme. A bug in the billing engine is fixed once in the shared TypeScript server services, not three times. A bug in common mobile behavior is fixed once and tested in all three flavors.

Before building: ask whether hosts and accounts are shared between brands; whether wallet credit transfers across brands; whether admin policies/rates/branding are per brand. Use authenticated brand context and server-side access checks regardless of the decision. Maintain per-brand signing/configuration and credentials where required.

**Publishing:** Google Play has repetitive-content restrictions, and Apple has spam/duplicate-app design rules. Names, logos and visual changes alone do not establish approval. Discuss genuine differentiation and the fallback of one public app before making promises. Confirm current store policies for paid interactions, wallet purchases, account deletion, moderation and dating/social applications, as well as relevant provider approval, before choosing the launch payment flow. Reference Google Play spam policy: https://support.google.com/googleplay/android-developer/answer/9899034 and Apple App Review Guidelines: https://developer.apple.com/app-store/review/guidelines/.

## 11. Daily development calendar (30 calendar days)

Days are relative to the actual project start. Plan a brief daily review and include testing with each implementation. This schedule is a target; move or split tasks when prototypes uncover blockers. The last days are integration and release stabilization, not the first time the two codebases meet.

| Day | Abhijeet | Arjun | Check together |
|---:|---|---|---|
| 1 | Create Next.js/MongoDB skeleton and worker scaffold, start RTC provider feasibility | Set up Flutter, admin and GitHub access | Both can run web and Flutter; client decisions logged |
| 2 | Draft session, wallet and pricing model/API examples; test video SDK | Draft auth/profile APIs, navigation and brand structure | Agree initial contracts and IDs |
| 3 | Two-device face-mask prototype, Android/iOS feasibility | Navigation placeholders, auth setup, assist device test | Decide RTC SDK; escalate masking blockers |
| 4 | Call request and state model | Sign-up/login screens and backend token verification | Verified account reaches app |
| 5 | Reservation/ringing timeout APIs | Roles, OTP/email/Google login integration | Role checks and busy rule tested |
| 6 | RTC room authorization and acceptance | DOB/consent, host applicant onboarding | Test approved-user session flow |
| 7 | Flutter audio screen and controls | Profile creation, locations and languages | Profile and call entry navigates |
| 8 | Flutter video screen and filter integration | Verification review API and admin approval screen | Remote processed video tested |
| 9 | Reconnect/end, missed calls and history | Discovery queries and customer Home | Approved host shown correctly |
| 10 | Managed realtime chat subscription and conversation model | Filters, profile detail and rates display | Mock/real pricing contract matched |
| 11 | Text chat UI, message delivery/history | Host dashboard and service toggles | Two users chat and availability updates |
| 12 | Image sharing, access checks, chat end | Recent and customer settings; notification setup | Chat and Recent integrated |
| 13 | Wallet ledger and balance API | Host and customer screens polished | Wallet ledger tests pass |
| 14 | Recharge packages and sandbox order creation | Earnings and withdrawal screens using mock API | Recharge displays correct amounts |
| 15 | Verify payment results and deduplicate credits | Notification tokens and event delivery | Sandbox recharge credits once |
| 16 | Shared billing service, worker and rate snapshot | Withdrawal request workflow and validation | Connected charges match agreed rules |
| 17 | Insufficient balance and session termination | Withdrawal review/admin processing UI | No duplicate debit or overspend |
| 18 | Revenue split, earnings statement, hold interface | Integrate real earnings and hold workflow | Call and chat earnings agree with ledger |
| 19 | Financial admin pricing controls | Admin customer/host management | Admin change appears in approved rates |
| 20 | Financial admin packages/payments/refunds | Reports, blocking and moderation queue | Refunds and reports audited |
| 21 | Commission/reconciliation UI, payout settlement interface | Withdrawal status notifications and safety checks | Request → reviewed payout demo |
| 22 | Session edge cases, reconciliation tests | Staff roles/2FA and access audit UI | Staff permissions enforced |
| 23 | Financial audit and logging integration, message retention support | Analytics/dashboard, CMS and exports | Metrics and valid record access verified |
| 24 | Next.js and worker staging deployment, backup/recovery checks | Localization, deletion, privacy and notification preferences | Complete core flow on staging |
| 25 | Integrate financial/communication endpoints in all brands | Implement final brand A/B/C layouts, icons and IDs | Three brands use same APIs |
| 26 | Concurrency, payment and network reliability | Android/iOS build configuration and signing readiness | Six platform targets checked |
| 27 | Fix billing and authorization blockers | Real-device calls, notifications and UI fixes | Core regression test |
| 28 | Load/recovery tests within agreed scope, financial reconciliation | Brand, localization, admin and accessibility checks | Acceptance evidence collected |
| 29 | Release configuration, deployment rehearsal | Signed builds and release assets; store policy checklist | Fix release-blocking defects |
| 30 | Backend release/handover and rollback plan | Mobile/admin handover and submission preparation | Joint demo, client sign-off on delivered scope |

**Milestone 1 (day 3):** architecture and highest-risk video requirement validated.  
**Milestone 2 (day 12):** account, host discovery, chat and audio/video basics integrated.  
**Milestone 3 (day 21):** paid interactions, earnings, withdrawals and core admin working.  
**Milestone 4 (day 26):** three integrated brand builds.  
**Milestone 5 (day 30):** tested release candidates and documented acceptance, subject to client/provider/platform dependencies.

## 12. Testing: what both developers must demonstrate

### Carry-over checklist

- [ ] **Call room acceptance.** Test automatic entry from customer and host actions, microphone and camera permissions, masked self-preview and remote video, and a fresh video request after ending audio at its original rate.

- [ ] **Recharge UI acceptance.** Verify payment method handoff with Razorpay, including UPI intent and QR in an enabled account. Coupon redemption needs approved campaign rules and server-side validation.

- [ ] **Notification inbox acceptance.** Send a new chat message, ring a host, and update a test withdrawal. Verify each recipient sees their own events in the bell inbox and Android restores push after signing in again. Verify the inbox on iOS when device testing is available.

- [ ] **Profile photo acceptance.** Signed Cloudinary upload and image delivery returned HTTP 200 with the active development settings. Verify a signed-in customer can upload a photo and see it after reopening the profile on Android and iOS.

- [ ] **Favorites and profile interests.** Featured and minimum-rating remain separate filters. Customers can save visible hosts into Favorites. Both roles can edit their interest tags and customers can match against host tags with My Interests. Isolated database tests and the profile picker test passed. Signed-in device acceptance is pending.

- [ ] **Customer Calls and Chats discovery.** Removed manual test IDs. Calls and chat search use live host names, and the host profile shows explicit Audio call, Video call, and Chat actions. Both roles share the Guftagu ambient background. Sixteen Flutter tests passed. Verify the signed-in customer-to-host journey on two devices.

- [ ] **Guftagu host-only redesign.** Host Home and Availability, My Profile, and Edit Profile use the Stitch layout and the Guftagu theme. Sign-in, account creation, phone sign-in, and onboarding use the updated brand. Nine targeted Flutter tests passed. Brand A build 4016 installed and launched on TECNO. Signed-in acceptance on TECNO and the remaining host screens are pending.
- [ ] **Guftagu Earnings and Withdrawals.** The earnings statement, available and held balances, withdrawal history, and request and review screens use the Guftagu theme. Nine targeted Flutter tests passed, including the demo withdrawal validation and hold. Brand A APK 4017 installed and launched on TECNO. Signed-in acceptance with a development payout method is pending.
- [ ] **Guftagu host application and calls.** Applied the Guftagu theme to the host application and review states, host Calls and active RTC room, and the three in-app incoming prompts. Twelve targeted Flutter tests passed, including decline in each brand. Live approval, call acceptance, camera and audio, and background notification checks are pending. Verified from TECNO that the development backend returns HTTP 200 for health and draft onboarding.
- [ ] **Guftagu Chats, Privacy, and manual payouts.** Host Chats and Privacy use the Guftagu theme and profile languages display with commas. Hosts can save UPI or bank destinations and select saved methods from withdrawal requests. Finance can reveal the destination through an audited action, approve after verification, and record an externally completed transfer with its reference. Brand A build 4019 installed and launched on TECNO. Flutter form and layout checks, production web build, and isolated MongoDB payout and billing tests passed. The signed-in host-to-admin walkthrough is pending.

- [x] **Guftugu public web story.** Uses the four replacement illustrations and the teal and coral call mark. Edge verified the alternating rectangular frames, scroll fades, mobile layout, reduced motion, and smooth scrolling from the story and download links. The fourth illustration spells the name Guftagu on its phone screen.
- [x] **Guftugu admin theme.** The public site and staff dashboard share a teal, cream, and coral palette. Edge verified the branded staff sign-in page and signed-out redirect. The signed-in visual walkthrough remains pending.

- [x] **Public Connecto app page and admin navigation.** Added the responsive app promotion page, Motion effects and platform download cards. Edge verified desktop and mobile layouts, the download anchor, reduced motion and the staff sign-in redirect. The local MongoDB test verifies that staff identity, active account and permissions load in one aggregate.

- [ ] **Public downloads and hosted admin acceptance.** Provide the signed Android APK URL and approved App Store or TestFlight link. Verify both links with release artifacts, time signed-in admin navigation on the hosted environment, and review the existing MongoDB dependency audit finding before public deployment.

- [ ] **Stitch admin dashboard acceptance.** The redesigned sign-in and staff redirects were checked. Navigation loading feedback and per-render staff access deduplication are in place. Eleven targeted regressions passed. Verify signed-in page transition timing and forms on desktop and mobile.

- [x] **Razorpay Test Mode capture recovery.** Verified the 2,000-paise capture against Razorpay, reconciled the development order to paid, and confirmed exactly one 2,000-paise wallet credit after retry. Finance staff can recheck matching pending Razorpay orders. Customer refund requests and gateway refunds remain open.

- [x] **Integrated Android brand UI and custom recharge.** Abhijeet confirmed the three-brand device acceptance passed on build 4013. Arjun?s profile, host application, and discovery update is integrated with Razorpay package and custom checkout. Backend tests also verified exact custom credit and no duplicate settlement.

- [x] **Razorpay local wallet regressions.** Simulated Razorpay API tests verified exact amount and capture checks, an interrupted order response, duplicate webhook and checkout callbacks, and one wallet credit. The Android wallet test verified opening checkout, showing a pending payment, and refreshing the wallet after capture. A read-only request verified the provided Live credentials without creating an order.
- [x] **Razorpay Test Mode API smoke check.** The real gateway accepted the Test Mode keys and created a 100-paise order from an isolated local MongoDB fixture. Retrying the same request returned the same Razorpay order. Checking the unpaid order returned pending with no wallet credit. The running development backend reloaded the Test Mode keys and returned healthy.
- [ ] **Razorpay wallet acceptance.** Order creation, capture verification, manual recovery, and signed webhook handling are implemented. Android Test Mode checkout was confirmed on build 4013. Verify checkout and wallet credit on iOS, and register and retest the webhook when a public HTTPS backend is available. Test Mode keys are active on the development backend. Live charging stays disabled during testing. Razorpay refunds and wallet reversals remain open.

- [x] **Day 29 local release rehearsal.** The pinned Node 24.11.1 runtime built and started the production web app against an isolated loopback MongoDB database. Schema setup ran twice for all 47 collections. Health, the unauthenticated staff redirect, mobile authentication, the production RTC guard, and the independent expiry worker passed. The worker released the reservation and logged one missed call with zero charges.
- [x] **Day 29 release configuration and store checklist.** The config check rejected the development environment and accepted synthetic release settings. The production paid-call regression verified that the API creates neither a session nor a reservation while live RTC billing is unavailable. The backend and mobile runbooks contain the deployment and store checks.
- [x] **Day 29 Android compile check.** Built and inspected the unsigned Brand A release app bundle, build 4011, using a reserved test API hostname. The build is a local compilation artifact.
- [ ] **Day 29 release acceptance.** Hosted rehearsal, published policies and store assets, approved Android upload keys and Apple provisioning, live provider and staff credentials, and signed Android/iOS verification remain open. Production staff session issuance, live recharge/refund processing, and production RTC billing are release blockers.

- [x] **Day 28 local billing recovery and reconciliation.** Two workers processed a 24-call fixture across all three brands. A failed transaction left its wallet and call untouched. A new worker recovered that call exactly once. The report reconciled 14,400 paise in charges, split evenly between host earnings and platform commission, with zero mismatches for the fixture. Separate checks flagged a debit to the wrong wallet and a credit to the wrong host.
- [x] **Day 28 local admin and Android permission checks.** The admin route redirects requests without a session to sign-in. Backend access regressions passed. Brand A build 4010 opened on the emulator and the Android notification permission remained granted. The notification service test verified that signing in again restores registration without another prompt.
- [ ] **Day 28 acceptance still open.** Verify live Firebase delivery after signing out and back in without tapping the bell, repeated heads-up calls over another app, and the reconciliation page with a signed-in admin. Staging, client load targets, full-app localization, and iOS device verification remain pending.

- [x] **Day 27 backend regression.** Type checking and nine local checks passed for brand authorization, call reservations, chat permissions, connected-call billing, notification preferences, recharge, staff access, wallet operations, and withdrawal review.

- [ ] **Cross-brand Android notifications.** The host Home banner regression, all 20 mobile tests, and the backend call integration test passed. On build 4008, Abhijeet confirmed the host Home banner, one heads-up call over another app, and chat notifications. A subsequent background call did not pop up. Recheck repeated background calls and both actions after the Day 27 notification handoff fix. Test within the current two-minute host presence window.

- [x] **Day 13 wallet backend.** Added the authenticated customer balance endpoint and transactional INR ledger. Isolated MongoDB tests passed for retries, concurrent debits, existing balances, and amount limits.

- [x] **Day 12 server-owned chat.** Implemented private text and image sharing, participant checks, retry deduplication, history pagination, and idempotent chat closure. The MongoDB integration test verified text and image access, replay, and read-only history after closure.
- [x] **Day 12 Android acceptance.** Abhijeet confirmed two-way image sharing and completion of the Day 12 device checks.
- [ ] **Day 12 release follow-up.** Day 12 displays new messages persisted in MongoDB. Older Agora Chat messages have not been imported. Release access and iOS verification remain pending.

- [x] **Day 11 Android chat.** Combined Arjun’s host discovery and availability changes with the Agora text chat screen. Verified chat on the development build and profile-name lookup in Atlas. The same Connecto account reuses its Agora identity within a brand.
- [ ] **Day 11 follow-up.** Verify Android two-way delivery, reopened history and token renewal with an independently onboarded customer. Verify conversation restrictions before release and repeat on iOS when available.

Update this checklist after each development or test session. Mark items complete when verified and keep deferred checks visible while later days proceed.

- [x] **Day 3 video baseline.** Two-device Android video track worked in live testing.
- [ ] **Day 3 filter follow-up.** Retest face and hair edges, headphones, hands and objects crossing the face, lighting, rotation, reconnect, and sender backgrounding. Refine the blur and check the iOS implementation on a device when available.
- [x] **Day 4 email baseline.** Verified email and signed in on Android after fixing the backend database health issue.
- [ ] **Day 4 remaining live checks.** Verify that unverified email is rejected. Link authorized development identities to customer and host fixtures and verify role screens, call request, participant-only reads, accept, decline, cancel, and the agreed-rate snapshot.
- [ ] **Day 5 Firebase configuration.** The refreshed `google-services.json` includes Android and web OAuth clients and matches the Android debug SHA-1. Confirm SHA-256 and Phone are configured in Firebase, and verify the fictional test number and code. Follow the [mobile setup](mobile/README.md).
- [ ] **Day 5 remaining live checks.** Verify an incorrect test OTP is rejected and repeat email sign-in after the rebuild. Confirm staff, pending, and age-unverified accounts cannot call. Submit a fresh request after timeout to confirm the host can receive another call.
- [x] **Day 5 live reservation and timeout.** Customer A received a ringing call with a 500 paise/minute price snapshot, and Customer B received `409 CALL_BUSY`. Atlas confirmed the first call became `missed` with `endReason: timeout` and its reservation was removed.
- [x] **Day 5 Google sign-in.** User reported completing the Android Google sign-in test.
- [x] **Day 5 API test fixture setup.** Linked two verified Firebase customers and one verified Firebase host in `connecto_dev` and read back the role and UID mappings. Refresh the development host's presence before call tests if the two-minute window has elapsed.
- [x] **Day 5 fictional OTP.** User confirmed sign-in works with the Firebase-configured test number.
- [ ] **Real SMS delivery.** User reported that sending to a real Indian number fails. Retest once Cloud Billing is linked and India is allowed under the project's SMS region policy.
- [x] **Day 6 backend implementation.** Added RTC token issuance for eligible participants on an accepted call. Type checking, call integration tests, token signing with test values, and unauthenticated route denial passed.
- [ ] **Day 6 live checks.** Configure the Agora App ID and certificate on the backend. Test both participants getting tokens for the same room, distinct UIDs, and denial before acceptance, for an unrelated account, and after end or expiry. Test a live room join once the Flutter call screen consumes the credentials.
- [ ] **Android launch verification.** Confirm the latest shared APK opens on the TECNO and the emulator before the joint test. The emulator previously showed an Android System UI dialog.
- [ ] **iOS setup and verification.** Add the Flutter iOS runner, choose the bundle ID, configure Firebase and platform sign-in, then build and test on a Mac and iPhone. Track camera blur separately from sign-in.

| Test case | Expected result | Lead |
|---|---|---|
| Underage signup or unapproved host | Prevent prohibited registration/interaction | Arjun |
| Customer tries to enter Admin | Backend denies request | Arjun |
| Customer sees rate and starts call | Final charge follows agreed price and billing rule | Both |
| Two customers call same host | One wins; other sees Busy without charge | Abhijeet |
| Host rejects or misses call | No connected-duration billing; reservation released | Abhijeet |
| Face disappears while camera enabled | Outgoing frame masked or paused; no raw fallback | Abhijeet |
| Chat messages retry on poor network | No unauthorized or duplicate records | Abhijeet |
| Duplicate payment confirmation | Exactly one wallet credit | Abhijeet |
| Two operations spend wallet | Cannot double-spend or create incorrect negative balance | Abhijeet |
| Rate changes during ongoing call | Original agreed price remains | Abhijeet |
| Wallet runs out | Paid session stops safely and settles once | Abhijeet |
| Worker restarts or processes a repeated job | Durable due work resumes and no charge is duplicated | Abhijeet |
| Realtime event lost or duplicated | Persisted API state recovers correct chat/session activity | Abhijeet |
| Network disconnect | Correct termination/reconnect and charge | Abhijeet |
| Withdrawal requested twice | No over-withdrawal; holds settled/released correctly | Both |
| User blocks/reports another | Prevent prohibited contact and provide moderation | Both |
| Unauthorized staff reads messages | Deny access; justified authorized access is logged | Both |
| Language changed | Correct local UI without affecting actual financial data | Arjun |
| All six platform builds | Branding, roles and shared features work consistently | Both |

Test each feature on your own laptop first, then run the real API on staging, then test the complete journey on two actual phones. Do not wait until day 27 to test integrations. Unit tests check small functions; integration tests check components together; acceptance tests check client-visible behavior. Run automated checks on pull requests. Use synthetic test users and sandbox payments.

## 13. Questions and prerequisites before starting

Obtain client decisions in writing. These directly affect code, timelines and acceptance criteria:

| Question / dependency | Why it matters | Driver |
|---|---|---|
| Are accounts, hosts and wallets shared across brands? | Determines data access and brand configuration | Both |
| Can a host choose prices? Fixed prices, ranges, service rules? | Defines rate APIs and form behavior | Abhijeet |
| Chat unit, billing increments, rounding, minimum and failed connection rules? | Determines actual charges | Abhijeet |
| Revenue split, payout limits, withdrawal timing, promotional eligibility? | Defines finance calculations and request workflow | Both |
| Which payment provider is approved and how will mobile purchases comply with stores? | Determines checkout integration and launch readiness | Abhijeet/client |
| Mask host, customer or both? What if there is no face or multiple faces? | Defines privacy behavior and video acceptance | Abhijeet |
| Verification standard, accepted documents and age checks? | Determines safe host/customer onboarding | Arjun/client |
| Retention period, support access, moderation/escalation and legal policy? | Determines deletion, evidence and permissions | Both/client |
| Brand names, logos, distinct designs and store listings? | Needed to make six release builds | Arjun/client |
| Apple developer account, macOS/hosted build access and iPhone test device? | Required to test and sign iOS builds | Arjun/client |
| Android developer account, SDK accounts, cloud and payment access? | Required for staging and release | Both/client |

Keep the client brief as the baseline. Potential second-phase candidates — if approved — include extra gateways, elaborate offers, scheduled campaigns, advanced exports/analytics, expanded language/brand UI and automated payouts. They are not automatically excluded. Safety, authorization, money integrity, necessary moderation and required video behavior cannot be deferred as shortcuts.

## 14. Deployment and practical working rules with AI tools

### Deploy the project without managing a full server yourself

Recommended target: one managed Node.js web service running Next.js, a separate persistent Node.js worker from the same repo, and managed MongoDB. Select a provider after validating support for continuous background processes, database connection limits, environment secrets, health checks and backup/restore. The web service serves both admin and mobile APIs; the worker has no public UI. Firebase authentication and push, managed realtime and managed RTC run as external services. Keep staging separate from production, with sandbox provider credentials. Run reviewed migrations once per release, avoid automatic destructive schema changes, deploy compatible code, verify web and worker health, then test a complete interaction. Keep a release rollback and data recovery plan. Mobile release builds remain separate from web hosting.

Useful official references for developers: Next.js Route Handlers (https://nextjs.org/docs/app/getting-started/route-handlers); Next.js backend guidance (https://nextjs.org/docs/app/guides/backend-for-frontend); Next.js deployment (https://nextjs.org/docs/pages/getting-started/deploying); MongoDB transactions (https://www.mongodb.com/docs/drivers/node/current/fundamentals/transactions/).

### Working with AI

Use AI to generate scaffolding, UI components, mock fixtures, unit tests, documents and initial API code. Give it one task with the module owner and agreed contract; avoid asking it to rewrite unrelated folders. Review generated code before merging. Test actual SDK and provider behavior rather than assuming generated code compiles or works on physical devices. Never paste production secrets or private user information into AI prompts. Allocate time for learning Flutter, Firebase, Next.js Route Handlers, TypeScript, MongoDB and native SDK behavior as needed, especially during the first week.

Maintain a shared issue board. Example issue: `ABH-14 — Implement call request and atomic host reservation`; acceptance criteria: verified eligible users only, one successful reservation, timeout release, no charge before connection, and integration tests. A task is Done when code, tests, API examples, required migrations, review and staging smoke test all pass, not simply when AI generates code.

## 15. What to do immediately (first joint meeting)

1. Confirm responsibilities in section 3 and client questions in section 13.
2. Create the shared GitHub repository and issue board; agree on branch rules and folder ownership. Pin Node.js/package manager versions, Next.js and MongoDB driver dependencies and agree local startup instructions.
3. Abhijeet prepares Next.js APIs, MongoDB and a worker scaffold and starts the RTC/face-filter feasibility test. Arjun prepares Flutter/Admin and authentication setup.
4. Together draft the first data model and API request/response examples for identity, host details, pricing, availability, sessions, wallet and earnings.
5. Both run the same project locally, create the first feature branches, and submit the first small PRs.
6. On day 3, review the working face-filter demo and only then commit to the selected RTC implementation and final scope.

**One sentence to remember:** Abhijeet is responsible for communication and the movement of money; Arjun is responsible for users, their app experience and platform operations; they share one reviewed repository and connect their features through documented interfaces.
