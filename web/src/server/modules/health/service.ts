import { getDatabase } from "../../shared/db";

export async function checkDatabase() {
  await getDatabase().command({ ping: 1 }, { timeoutMS: 2_000 });
}
