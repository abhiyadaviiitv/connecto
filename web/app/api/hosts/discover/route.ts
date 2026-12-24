import { z } from "zod";
import { discoverHosts, requireDiscoveryCustomer } from "../../../../src/server/modules/discovery/hosts";
import { paidService } from "../../../../src/server/modules/pricing/rates";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const filterText = z.string().trim().min(1).max(100).optional();
const filters = z.object({
  page: z.coerce.number().int().min(1).max(1000).default(1),
  name: filterText,
  favoritesOnly: z.literal("true").transform(() => true).optional(),
  myInterests: z.literal("true").transform(() => true).optional(),
  callsOnly: z.literal("true").transform(() => true).optional(),
  state: filterText, district: filterText,
  languageId: z.string().min(1).max(128).optional(), categoryId: z.string().min(1).max(128).optional(),
  languageIds: z.string().max(1024).transform(value => [...new Set(value.split(","))])
    .pipe(z.array(z.string().min(1).max(128)).max(10)).optional(),
  gender: z.enum(["woman", "man", "non_binary", "self_describe"]).optional(),
  featuredOnly: z.literal("true").transform(() => true).optional(),
  random: z.literal("true").transform(() => true).optional(),
  minimumRating: z.coerce.number().min(1).max(5).optional(),
  availableOnly: z.enum(["true", "false"]).transform((value) => value === "true").optional(),
  service: paidService.optional(), unit: z.enum(["minute", "message"]).optional(),
  minRatePaise: z.coerce.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER).optional(),
  maxRatePaise: z.coerce.number().int().positive().max(Number.MAX_SAFE_INTEGER).optional(),
}).refine(({ service, unit, minRatePaise, maxRatePaise }) =>
  (!unit || !!service) &&
  ((minRatePaise === undefined && maxRatePaise === undefined) || (!!service && !!unit)) &&
  (minRatePaise === undefined || maxRatePaise === undefined || minRatePaise <= maxRatePaise));

export async function GET(request: Request) {
  try {
    const account = await requireDiscoveryCustomer(request);
    const input = filters.safeParse(Object.fromEntries(new URL(request.url).searchParams));
    if (!input.success) throw new HttpError(400, "INVALID_DISCOVERY_FILTERS", "Check your discovery filters and try again");
    const query = input.data.random
      ? { ...input.data, page: 1, availableOnly: true, service: "audio" as const, unit: "minute" as const }
      : input.data;
    return Response.json(await discoverHosts(getDatabase(), account, query), {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
