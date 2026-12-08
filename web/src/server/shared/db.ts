import { MongoClient } from "mongodb";
import { readEnvironment } from "./env";

export const DATABASE_TIMEOUT_MS = 8_000;

const shared = globalThis as typeof globalThis & {
  connectoMongo?: MongoClient;
};

export function getDatabase() {
  const environment = readEnvironment();
  shared.connectoMongo ??= new MongoClient(environment.MONGODB_URI, {
    serverSelectionTimeoutMS: DATABASE_TIMEOUT_MS,
  });
  return shared.connectoMongo.db(environment.MONGODB_DB);
}

export async function closeDatabase() {
  const client = shared.connectoMongo;
  delete shared.connectoMongo;
  await client?.close();
}
