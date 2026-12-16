# Day 2 auth and profile contracts

Mobile requests use a Firebase ID token in the Authorization header. The backend verifies it and resolves its UID through `auth_identities` where provider is `firebase`. The resulting `users.id` is the shared application ID. Compute authorization from the linked account, brand membership, and any required verification state.

| Proposed endpoint | Request | Response |
|---|---|---|
| `GET /api/auth/me` | Bearer token | `{"account":{"id":"user_example","role":"customer","accountStatus":"active","ageVerified":true,"brandIds":["brand_example"]},"onboardingRequired":false}` |
| `GET /api/onboarding` | No request body | Published consent `version`, `termsUrl` and `privacyUrl` |
| `POST /api/onboarding` | Bearer token and `{"birthDate":"1990-01-01","accountType":"host","consent":{"version":"connecto-consent-v1.0.0","termsAccepted":true,"privacyAccepted":true,"processingAccepted":true}}` | `201` with the linked account and `onboardingRequired:false` |
| `GET /api/profiles/me` | Bearer token | Profile fields and the enabled `languages` catalog (`id` and `label`) |
| `PATCH /api/profiles/me` | Bearer token and `{"displayName":"Example","languageIds":["lang_en"],"bio":"Hello","location":{"state":"Gujarat","district":"Surat"}}` | Updated profile |

Missing or invalid identity returns 401. An authenticated account lacking access returns 403. Invalid profile values return 400. Resolve the profile from the verified token for every request. Role, account status, age verification, brand membership, and host approval are server-managed fields.

The auth endpoint is implemented. Verified identities without a linked Connecto account receive `{"account":null,"onboardingRequired":true}`. A verified Firebase identity alone grants no app role or call eligibility. Linked customers and hosts, including pending host applicants, can read and update their own profile. A new account without a profile receives an empty language list and bio, and `location: null`. PATCH preserves omitted fields, accepts `location: null` to clear the location, and requires a nonempty bio to save a host profile. State and district are optional, user-entered values and must be supplied together. Staff authentication uses a Firebase session cookie and checks for an active admin record in MongoDB. Staff cookie issuance is still pending.

Onboarding records the user's application type and the version and time of each acceptance. The server selects the brand and assigns account status. A host starts pending with a host review. Self-reported DOB is used for the minimum age check and leaves `ageVerified` false. Submissions with a superseded consent version or an already linked identity return `409`.

Customer discovery and host detail require an active, linked customer. Both endpoints exclude blocked pairs and hosts without an approved profile, active account, verified age, or shared enabled brand. Discovery supports exact, case-insensitive state and district matching, enabled language and category filters, minimum rating, current availability, and enabled rate filters. The available-now filter uses presence from the last two minutes and excludes unexpired host reservations. Price ceilings compare integer paise within one service and billing unit. Host detail returns the current enabled rates from the pricing module.

Approved, active hosts read and update their own online preference and service switches through `GET` and `PATCH /api/hosts/me/availability`. Going online requires verified age. The foreground app sends presence heartbeats every 40 seconds through `POST` on the same path. A heartbeat cannot turn the online preference on. Presence is stale after two minutes, and an unexpired reservation makes an otherwise online host busy. Switching offline keeps the individual service preferences.

Active customers read and update their own call, message, and promotions preferences at `/api/customers/me/notification-preferences`. Calls and messages default to enabled and promotions to disabled. Android permission is independent of these preferences and is requested only when the customer chooses **Allow** in Settings. Device token registration and push dispatch are separate work.
