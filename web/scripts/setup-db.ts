import "dotenv/config";
import { MongoServerError } from "mongodb";
import { closeDatabase, getDatabase } from "../src/server/shared/db";

import { schema } from "../src/server/shared/schema";

try {
  const database = getDatabase();
  for (const [collectionName, { validator, indexes }] of Object.entries(schema)) {
  try {
    await database.createCollection(collectionName, { validator });
  } catch (error) {
    if (!(error instanceof MongoServerError) || error.code !== 48) throw error;
    await database.command({ collMod: collectionName, validator });
  }
    await database.collection(collectionName).createIndexes(indexes);
  }
  console.info(`Database schema ready: ${Object.keys(schema).length} collections.`);
} finally {
  await closeDatabase();
}
