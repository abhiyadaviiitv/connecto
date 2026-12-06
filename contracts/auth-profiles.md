# Day 2 auth and profile contracts

**Draft.** Mobile requests use a Firebase ID token in the Authorization header. The backend verifies it and resolves its UID through `auth_identities` where provider is `firebase`. The resulting `users.id` is the shared application ID. Compute authorization from the linked account, brand membership, and any required verification state.

| Proposed endpoint | Request | Response |
|---|---|---|
| `GET /api/auth/me` | Bearer token | `{"id":"user_example","role":"customer","accountStatus":"active","ageVerified":true,"brandIds":["brand_example"]}` |
| `GET /api/profiles/me` | Bearer token | `{"userId":"user_example","displayName":"Example","languageIds":["lang_en"],"bio":""}` |
| `PATCH /api/profiles/me` | `{"displayName":"Example","languageIds":["lang_en"],"bio":"Hello"}` | Updated profile |

Missing or invalid identity returns 401. An authenticated account lacking access returns 403. Invalid profile values return 400. Resolve the profile from the verified token for every request. Role, account status, age verification, brand membership, and host approval are server-managed fields.

Staff authentication uses a Firebase session cookie and checks for an active admin account in MongoDB. Cookie issuance and mobile authentication endpoints are scheduled separately from these contract drafts.
