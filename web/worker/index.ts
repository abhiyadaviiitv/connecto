import "dotenv/config";
import { setTimeout as delay } from "node:timers/promises";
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
  if (process.argv.includes("--watch-calls")) {
    console.info("Call expiry worker started.");
    while (!stop.signal.aborted) {
      try {
        const expired = await expireDueCalls(getDatabase());
        if (expired > 0) console.info(`Expired ${expired} overdue call(s).`);
      } catch {
        if (!stop.signal.aborted) console.error("Could not expire calls; will retry.");
      }
      await delay(1_000, undefined, { signal: stop.signal }).catch((error: unknown) => {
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
