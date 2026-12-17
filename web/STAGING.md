# Connecto staging

Deploy the Next.js service and a persistent worker from the same Git commit. Use a separate Atlas database, staging Firebase configuration, and a staging Agora project. Store credentials in the hosting platform's secret settings. Set MONGODB_DB to connecto_staging, NODE_ENV to production, and CONNECTO_DEPLOYMENT to staging on both services. Set CONNECTO_SANDBOX_RECHARGE to true in the web service for sandbox checkout.

## Deploy and check health

1. Install locked dependencies with npm ci and build the web service with npm run build.
2. Review database validators and indexes before running npm run db:setup against connecto_staging. Seed test fixtures only.
3. Start the web process with npx next start and the worker with npm run worker:billing -- --watch-calls. The worker needs a persistent process and no public endpoint.
4. Check that the HTTPS origin returns HTTP 200 from /api/health and that the worker reports successful database startup. Configure the Agora RTC signing secret and events 107 and 108 for the staging callback at /api/webhooks/agora-rtc. Run Agora's signed health check.
5. The existing staff login is loopback development only. Configure an authenticated staging staff session flow before testing withdrawal review over HTTPS.
6. Build Flutter with CONNECTO_API_ORIGIN set to the staging HTTPS URL. Verify sign-in, sandbox recharge, a billed two-device call, host earnings and withdrawal. Record the call ID and verify access from the expected accounts.

## Backup and recovery

Take a backup using the configured Atlas backup service or MongoDB Database Tools with an approved staging operator account. Keep the artifact in restricted storage. Restore into a newly provisioned isolated database with its own credentials and no live worker or webhook. Compare collection counts, sample BSON dates and binaries, indexes, validators, wallet balances, and billing totals. Verify that held funds still match their withdrawal records. Record the backup time, restore target, and verification result before closing the drill.

For a code rollback, redeploy the previous compatible Git commit for both services and repeat the health checks. Review any schema changes before rollback. Use the isolated restore as the recovery verification target.
