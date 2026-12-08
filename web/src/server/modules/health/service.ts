import { DATABASE_TIMEOUT_MS, getDatabase } from "../../shared/db";

export async function checkDatabase() {
  await getDatabase().command({ ping: 1 }, { timeoutMS: DATABASE_TIMEOUT_MS });
}
