import "dotenv/config";
import { allowsTestFinance } from "../src/server/shared/test-finance";
import { setTimeout as delay } from "node:timers/promises";
import { billDueSessions, endUnaffordableCalls } from "../src/server/modules/billing/connected-calls";
import { checkDatabase } from "../src/server/modules/health/service";
import { expireDueCalls } from "../src/server/modules/sessions/calls";
import { closeDatabase, getDatabase } from "../src/server/shared/db";

const stop = new AbortController();
const requestStop = () => stop.abort();
process.once("SIGINT", requestStop);
process.once("SIGTERM", requestStop);

try {
  await checkDatabase();
  console.info("Worker database check passed.");
  const watchCalls = process.argv.includes("--watch-calls");
  const watchBilling = process.argv.includes("--watch-billing");
  const database = getDatabase();
  if (watchBilling && !allowsTestFinance(database.databaseName)) {
    console.error("Billing requires the development or explicitly enabled staging database.");
    process.exitCode = 1;
  } else if (watchCalls || watchBilling) {
    console.info(watchBilling ? "Test billing worker started." : "Call expiry worker started.");
    while (!stop.signal.aborted) {
      try {
        if (watchCalls) {
          const expired = await expireDueCalls(database);
          if (expired > 0) console.info(`Expired ${expired} overdue call(s).`);
        }
        if (watchBilling) {
          const now = new Date();
          await endUnaffordableCalls(database, now);
          const result = await billDueSessions(database, now, true);
          if (result.processed || result.insufficient || result.failed) console.info("Billing pass", result);
        }
      } catch {
        if (!stop.signal.aborted) console.error("Worker pass failed. It will retry.");
      }
      await delay(watchBilling ? 5_000 : 1_000, undefined, { signal: stop.signal }).catch((error: unknown) => {
        if (!stop.signal.aborted) throw error;
      });
    }
  }
} catch {
  console.error("Worker could not verify database connectivity.");
  process.exitCode = 1;
} finally {
  process.off("SIGINT", requestStop);
  process.off("SIGTERM", requestStop);
  await closeDatabase();
}
