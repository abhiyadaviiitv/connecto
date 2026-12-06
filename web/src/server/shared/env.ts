import { z } from "zod";

const environment = z.object({
  MONGODB_URI: z.string().regex(/^mongodb(?:\+srv)?:\/\/.+/),
  MONGODB_DB: z.string().regex(/^[A-Za-z0-9_-]{1,63}$/),
});

export function readEnvironment() {
  const result = environment.safeParse(process.env);
  if (!result.success) {
    throw new Error("Set MONGODB_URI and a valid MONGODB_DB name");
  }
  return result.data;
}
