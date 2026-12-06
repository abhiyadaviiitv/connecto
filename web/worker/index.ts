import "dotenv/config";
import { checkDatabase } from "../src/server/modules/health/service";
import { closeDatabase } from "../src/server/shared/db";

try {
  await checkDatabase();
  console.info("Worker database check passed.");
} catch {
  console.error("Worker could not verify database connectivity.");
  process.exitCode = 1;
} finally {
  await closeDatabase();
}
