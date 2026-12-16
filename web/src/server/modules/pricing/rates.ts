import { z } from "zod";
import { getDatabase } from "../../shared/db";

export const paidService = z.enum(["chat", "audio", "video"]);

const rateDocument = z.object({
  hostId: z.string().min(1),
  service: paidService,
  rateVersion: z.number().int().positive(),
  amountPaise: z.number().int().positive(),
  currency: z.literal("INR"),
  unit: z.enum(["minute", "message"]),
  enabled: z.boolean(),
  updatedAt: z.date(),
});

type RateDocument = z.infer<typeof rateDocument>;

export async function getEnabledHostRates(hostId: string, db = getDatabase()) {
  const documents = await db
    .collection<RateDocument>("service_rates")
    .find({ hostId, enabled: true })
    .sort({ service: 1 })
    .toArray();

  return documents.map((document) => {
    const rate = rateDocument.parse(document);
    return {
      service: rate.service,
      rateVersion: rate.rateVersion,
      amountPaise: rate.amountPaise,
      currency: rate.currency,
      unit: rate.unit,
      enabled: rate.enabled,
    };
  });
}
