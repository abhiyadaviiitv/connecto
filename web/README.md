# Connecto backend

The admin entry point is `/admin`. Requests without a valid staff session go to `/admin/login`. For local testing only, set `CONNECTO_DEV_STAFF_FIREBASE_API_KEY` to an API key from the same Firebase development project, run `next dev` with `MONGODB_DB=connecto_dev`, and open the login page over loopback (`localhost` or `127.0.0.1`). Sign in using a dedicated verified Firebase test identity linked to an active, non-dummy staff account in that database. This issues a one-hour HTTP-only staff cookie. Production staff session issuance is pending. The authorization check uses `FIREBASE_PROJECT_ID`, Firebase Application Default Credentials, and the linked active admin record in MongoDB.

The staff-only host review queue is at `/admin/host-reviews`. Review an applicant's profile, then approve or reject it. Rejections require a reason. Approval activates a pending host and approves their profile. Rejection records the decision and keeps the account ineligible. Each decision records the reviewer and time in the review and audit log. Age verification remains a separate step. The queue omits private evidence and personal contact details. For a live admin test, use an existing valid `connecto_admin_session` for a linked active staff account.

Mobile token verification also uses `FIREBASE_PROJECT_ID` and Firebase Application Default Credentials. For local Firebase use, point `GOOGLE_APPLICATION_CREDENTIALS` to the service account file outside the repository. Mobile accounts require a verified email or phone. Connecto onboarding links the Firebase UID to a MongoDB account.

To enable onboarding, publish the approved policy documents, then set `ONBOARDING_CONSENT_VERSION=connecto-consent-v1.0.0`, `ONBOARDING_TERMS_URL`, and `ONBOARDING_PRIVACY_URL` to the corresponding HTTPS policy URLs and version. Set `ONBOARDING_BRAND_ID` to an enabled MongoDB `brands.id`. Leave the consent settings empty until the policy is published. New hosts remain pending review. A customer's self-reported birth date establishes the 18+ check during registration, while `ageVerified` remains false and calling stays disabled until age verification.

For development testing, run `next dev` with `MONGODB_DB=connecto_dev` and `ONBOARDING_CONSENT_VERSION=connecto-consent-dev-v1`. Serve `/dev-policies/terms` and `/dev-policies/privacy` through a test-only HTTPS endpoint reachable by the phone, then set the two policy URL variables to those HTTPS links. The drafts are accessible only with that development configuration. The form records Terms acceptance and Privacy Notice acknowledgment separately with the development version and server timestamp. Use fictional profile data and a fresh test identity.

Run `npm run test:calls` with the local Docker MongoDB replica set running. Run `npm run test:auth` with the Firebase Auth emulator on loopback, using project `demo-connecto` and `FIREBASE_AUTH_EMULATOR_HOST` set to its address. Both tests create isolated local MongoDB databases and remove the fixtures when done.

Run `npm run worker:calls` in a separate process to check overdue reservations every second. Unanswered ringing calls become `missed`; accepted calls that fail to connect before their deadline become `failed`. The worker records the transition and releases the reservation in a single transaction. `npm run worker` still runs a one-time database check.

Use Node.js 24.11.1, npm 11.6.2 and MongoDB. From this directory, run the following in PowerShell.

```powershell
Copy-Item .env.example .env
docker compose up -d --wait
npm install
npm run dev
```

For Atlas, add your development machine's public IP to the Atlas project IP access list. Give the application database user read/write access to `connecto`. Set `MONGODB_URI` to the Atlas driver connection string and `MONGODB_DB=connecto` in the ignored `.env`. Skip Docker Compose when using Atlas. Use `npm ci` to install from the lockfile.

```powershell
Invoke-RestMethod http://localhost:3000/api/health
npm run worker
npm run typecheck
npm run build
```

The health route returns HTTP 200 with `{"status":"ok"}` when MongoDB responds to a ping. It returns HTTP 503 if the check fails. The worker runs the same database check in a separate Node.js process and exits. Billing jobs will be added in the billing task.

The local API base URL is `http://localhost:3000/api`. An Android emulator can use `http://10.0.2.2:3000/api`. See the [OpenAPI contract](../contracts/openapi.yaml).

`npm run dev` runs database setup before starting Next.js. Setup creates the collections, validators and indexes defined in `src/server/shared/schema.ts`. For a release, run `npm run db:setup` explicitly once against the approved target database before starting the new web and worker processes. The pricing service reads enabled rates from `service_rates`. The mobile endpoint will call it after applying the shared host visibility and authorization rules.

### Dummy data (before authentication)

Use a separate development database; do not seed production or real accounts. With MongoDB running, run from `web`:

```powershell
$env:MONGODB_DB = 'connecto_dev'
npm run db:setup
npm run db:seed
npm run dev
```

Alternatively set `MONGODB_DB=connecto_dev` in your local ignored `.env` for subsequent terminals. The seed script preserves existing documents and refuses any other database name or production mode. It creates fictional customer, host and admin records, but no authentication identities, real tokens, payments or provider calls. See [database guide](../contracts/database-schema.md) for the collection map and example IDs. Do not implement a public endpoint that accepts an arbitrary user ID as proof of authentication.

For a new feature, put the Route Handler in `app/api/<feature>/route.ts` and business logic in `src/server/modules/<feature>/`. Validate inputs at the route boundary, authorize access using verified identity, and return failures with the shared `apiError` helper. Coordinate and version document, index and validator changes.
# Day 10 discovery fixtures

For local phone testing, run `npm run db:seed -- --day10-discovery` against the loopback `connecto_dev` database. This adds ten fictional customers and ten fictional hosts with varied profiles and rates. Set `CONNECTO_DEV_DISCOVERY_FIXTURES=true` in the local `.env` and use `next dev` to show those hosts in discovery. Sign in with an existing Firebase test customer. The fixtures have no Firebase identities or live availability.

## Day 29 release rehearsal

From `web`, run the local MongoDB replica set and then the production-mode rehearsal.

```powershell
docker compose up -d --wait
npm.cmd run release:rehearse
```

The rehearsal uses a fresh database on loopback and a separate build directory. It runs the schema setup twice, starts the production web build, checks health and authentication, and starts a separate worker to expire a synthetic call. The script stops the processes it started and drops its test database on exit.

For a hosted rehearsal, configure the target database and provider credentials using the host's environment settings. Run `npm run release:check`, `npm run build`, then the reviewed `npm run db:setup` once. Start the web with `npm start` and run `npm run worker:calls` as a separate persistent process. Verify `/api/health` and the worker's startup log. Keep the previous build available before switching traffic. [Next.js deployment guide](https://nextjs.org/docs/app/getting-started/deploying)

The configuration check validates settings without contacting providers. Production staff session issuance, the live recharge and refund provider, and production RTC billing are still release dependencies. The production API rejects new paid calls while billing is unavailable. Use staging and development accounts for paid-flow verification. Separate release verification is also needed for chat earnings and payout settlement.

## Profile photos

Set `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, and `CLOUDINARY_API_SECRET` in the local backend environment. Keep these values on the server. The authenticated profile API accepts a JPEG, PNG, or WebP photo up to 5 MB and stores its HTTPS URL on the user's record in MongoDB.

## Razorpay wallet recharge

Set `RAZORPAY_KEY_ID` and `RAZORPAY_KEY_SECRET` from **Test Mode** in the backend checkout's ignored `web/.env`. Keep `RAZORPAY_ENABLE_LIVE=false` for testing. If both test checkout and the legacy sandbox simulator are configured, Razorpay takes priority. Configure automatic capture and use the native Android or iOS build to open **Wallet**, choose an enabled recharge package for that brand, then pay with a Razorpay test payment method. [Razorpay Flutter integration](https://razorpay.com/docs/payments/payment-gateway/flutter-integration/standard/integration-steps/)

Choose **Custom amount** to recharge INR 1.00 or more, subject to Razorpay limits. Custom recharges credit the amount paid. Package bonuses apply when you choose a package. The backend creates packaged orders using the stored price. Checkout returns a payment signature, which the backend verifies before fetching Razorpay's payment details. Wallet credit posts only after Razorpay confirms capture of the full order amount. **Check payment** looks up payments for an existing order if the app closes before it can verify the callback. These steps work with local ADB forwarding and require no public callback URL. [Fetch payments for an order](https://razorpay.com/docs/api/orders/fetch-payments/)

When a public HTTPS backend is available, register `https://YOUR_API_HOST/api/webhooks/razorpay` for `payment.captured`. Set `RAZORPAY_WEBHOOK_SECRET` to the same webhook signing secret entered in the dashboard. The webhook, app callback, and manual check use the same wallet settlement. Verify Test Mode delivery before enabling real payments. Razorpay refunds still need a separate wallet reversal workflow. [Razorpay webhook documentation](https://razorpay.com/docs/webhooks/)

## Public app website and staff dashboard

Open the public website at `/`. The download section shows the availability of each platform separately. Set `CONNECTO_ANDROID_DOWNLOAD_URL` to the approved HTTPS URL for the signed Android APK. Set `CONNECTO_IOS_DOWNLOAD_URL` to the Guftugu listing on `apps.apple.com` or the approved public `testflight.apple.com/join/...` link. Set these on the web host before building. A missing or invalid link displays **Release pending**. Keep loopback debug builds for local testing.

Staff use `/admin`. For navigation checks, use a production build with the rehearsal script below or an approved staging environment. Next.js development can compile routes on their first visit. The staff dashboard keeps the Firebase revocation check and reads current permissions from MongoDB on each request.

The public Guftugu story at `/#story` uses four illustrated panels in `public/guftugu` with copy in `app/(public)/story-scenes.json`.

## Manual host payouts

Configure `MANUAL_PAYOUT_DETAILS_KEY` with a persistent 32-byte key encoded as 64 hex characters. Store the key in the environment secret store and back it up securely alongside the environment recovery procedures. Changing the key without migrating existing payout records makes the saved details unreadable. Use separate keys for development and production.

A host saves a UPI ID or bank account from **Earnings ? Request withdrawal ? Add payout method**. The host receives a masked label. A new method can be selected immediately and is marked pending until finance verifies the beneficiary as part of approving the first withdrawal.

Finance staff use **Admin ? Withdrawals ? Reveal payout details**. The reveal is audited. Verify the beneficiary in the payment service before approving, mark the withdrawal as processing when starting the external transfer, and record its reference after verifying completion. Rejection requires a reason and restores the earnings hold. Use fictional destinations and test balances in development.
