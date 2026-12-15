# Connecto database v1

MongoDB, one logical database with three branded mobile builds. The authoritative executable schema is `web/src/server/shared/schema.ts`. It defines document fields, validators and indexes; `web/scripts/setup-db.ts` applies it, and `web/scripts/seed-db.ts` supplies reproducible demo records. These are not SQL tables.

## Design decisions

- `id`: stable string application ID, separate from MongoDB `_id` and Firebase or other authentication UID. All entity documents have `id` and `createdAt`; `updatedAt` is optional. `service_rates` retains the existing compound host/service key.
- `hostId`, `customerId`, and `userId` refer to `users.id`, not profile IDs. MongoDB does not enforce these foreign keys; the backend must verify relationships, roles and access in its service layer.
- All amounts are integer paise, all timestamps BSON UTC dates, currency INR, and revenue share in basis points (5,000 = 50%).
- Initial assumption: shared accounts, host catalog and wallet across three brands; `users.brandIds` controls access. Sessions, pricing rules, recharge packages, notifications and content retain brand context. Confirm brand isolation with the client before production.
- Actual registration will create a new user and an `auth_identities` mapping to a verified provider UID. Do not assign real credentials to demo users or merge fictional balances into real accounts. All demo users have `isDummy: true`; production identity lookup must exclude these.

## Collection map

| Collection | Purpose / key relationships |
|---|---|
| brands | Brand slug, enabled flag and theme |
| users | Customer, host or admin account, adult check, brand memberships |
| auth_identities | Verified external identity mapped to user (empty initially) |
| consents | User policy/version acceptance |
| customer_profiles | Customer language preferences, optional bio, and optional state/district |
| host_profiles | Host bio, categories, languages, optional state/district, approval and rating aggregates |
| verification_reviews | Verification decisions and private evidence references |
| languages | Supported language catalog |
| categories | Discovery interests/categories |
| host_availability | Host online state and service switches |
| favorites | Customer-host favorite relation |
| service_rates | Approved host rates by chat, audio, video; versioned |
| rate_rules | Brand/service pricing bounds and billing increments |
| revenue_share_rules | Effective-dated brand/service commission rules |
| rate_change_requests | Proposed rate changes and review |
| interaction_sessions | Chat/audio/video session, lifecycle, immutable pricing snapshot, duration, charges |
| host_reservations | Exclusive participant reservation and expiry; unique host/customer/session indexes |
| session_events | Session status/audit history with idempotent operation keys |
| conversations | Persistent customer-host conversation per brand |
| messages | Message sender, content/media reference, delivery state, client retry key |
| media_assets | Private object storage metadata, purpose and scan state |
| ratings | One customer rating per eligible completed interaction |
| wallets | Customer paid and promotional balances |
| wallet_ledger_entries | Every wallet credit/debit with reference and operation ID |
| recharge_packages | Brand-specific recharge amounts and bonuses |
| offers | Promotional eligibility window and code |
| payment_orders | Payment provider order and confirmation state |
| provider_webhooks | Deduplicated provider events |
| billing_jobs | Durable due work and retry/lease state |
| billing_entries | Customer charge, host share, platform share, funding breakdown |
| earnings_accounts | Host available, held and paid-out earnings |
| earnings_ledger | Host balance changes and operation IDs |
| payout_accounts | Masked provider payout reference; no raw bank credentials |
| withdrawal_requests | Host payout request and review lifecycle |
| withdrawal_holds | Amount reserved for specific withdrawal |
| blocks | Unique blocked user relationship |
| reports | Safety and moderation reports |
| support_tickets | User support workflow |
| device_tokens | Device and brand push registration |
| notifications | In-app notifications and read time |
| notification_preferences | User notification settings |
| staff_roles | Permission sets |
| staff_assignments | Admin-to-role assignments |
| audit_events | Administrative action history |
| outbox_events | Durable event publication/retries |
| cms_content | Localized brand content |
| privacy_requests | Export/deletion requests and their status |

## Seeded development identities

| ID | Role | Display name | State | Chat / audio / video (INR per minute) |
|---|---|---|---|---|
| demo_customer_rahul | Customer | Rahul | Active | — |
| demo_customer_aman | Customer | Aman | Active | — |
| demo_customer_neha | Customer | Neha | Active | — |
| demo_host_priya | Host | Priya | Online, approved | 3 / 5 / 7 |
| demo_host_ananya | Host | Ananya | Online, approved | 4 / 6 / 9 |
| demo_host_riya | Host | Riya | Offline, approved | 2.50 / 4.50 / 6.50 |
| demo_host_meera | Host | Meera | Online, approved | 3 / 5.50 / 8 |
| demo_host_sana | Host | Sana | Offline, video disabled | 2 / 4 / disabled |
| demo_host_isha | Host | Isha | Pending approval, not discoverable | Rates disabled |
| demo_admin | Admin | Demo Admin | Active, demo permissions | — |

Seed includes three brands, four languages and categories, recharge packages, sample interactions, a chat preview, rating, report and support ticket. No provider calls or real verification documents are created. Authentication identities, active reservations and other live job records intentionally begin empty. Demo chat is a zero-charge UI preview, not a production billing example.

### Financial fixture: Rahul calls Priya

| Event | Customer paid balance | Promo balance | Priya available | Priya held |
|---|---:|---:|---:|---:|
| Recharge ₹100 + ₹10 bonus | ₹100 | ₹10 | ₹0 | ₹0 |
| 5 minutes at ₹7/min, 50% share | ₹65 | ₹10 | ₹17.50 | ₹0 |
| Demo withdrawal request ₹5 | ₹65 | ₹10 | ₹12.50 | ₹5 |

The ledger deltas, wallet balance, billing entry and host earning account reconcile. Remaining ₹17.50 belongs to the platform before fees/tax. Example withdrawal minimum, billing increments, revenue share, promo eligibility and refund policy are placeholders pending client decisions.

## Required backend invariants (not implemented by schema alone)

- Verify authentication and permissions on every request when auth is integrated. Never expose direct writes to MongoDB from Flutter. For development keep fixtures private and do not issue real RTC/payment credentials for demo accounts.
- Approve host and adult-verified customer, verify brand, block status, service eligibility and requested rate version before starting an interaction.
- Create session and both participant reservations in the same MongoDB transaction; duplicate-key conflicts mean busy. Expiry requires a worker to transition the session and release its reservation, not an unconditional TTL delete. Use unique indexes and ownership predicates to avoid releasing a newer reservation.
- Use a replica set or Atlas for transactions. Charge only connected/eligible interaction units, snapshot rates at initiation, and atomically update conditional wallet balance, ledgers, billing entry and host earnings. Require unique operation IDs; do not trust client duration or balances.
- Verify and deduplicate provider webhook signatures/events before crediting wallets. No storage of card details, passwords, raw bank credentials or private media in MongoDB. Store only authorized object references and keep private evidence restricted.
- Withdrawals require a transactional hold; release/settle exactly once based on verified payout state. All financial movements must reconcile to ledgers; administrative actions must be audited.
- Face-only video processing happens before transmission; the DB can retain session status and privacy decisions, not raw camera frames. Apply retention and deletion policy to messages, evidence, and personal data.

MongoDB validators enforce field types and required fields; unique indexes enforce duplicate constraints. Cross-document references, role checks, status transitions, snapshot immutability, business limits, and financial arithmetic are service-layer responsibilities. Review versioned migrations before any shared staging or real database upgrade.
