import { z } from "zod";
import { discoverHosts, requireDiscoveryCustomer } from "../../../../src/server/modules/discovery/hosts";
import { paidService } from "../../../../src/server/modules/pricing/rates";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";
const filterText = z.string().trim().min(1).max(100).optional();
const filters = z.object({
  page: z.coerce.number().int().min(1).max(1000).default(1),
  state: filterText, district: filterText,
  languageId: z.string().min(1).max(128).optional(), categoryId: z.string().min(1).max(128).optional(),
  minimumRating: z.coerce.number().min(1).max(5).optional(),
  availableOnly: z.enum(["true", "false"]).transform((value) => value === "true").optional(),
  service: paidService.optional(), unit: z.enum(["minute", "message"]).optional(),
  maxRatePaise: z.coerce.number().int().positive().max(Number.MAX_SAFE_INTEGER).optional(),
}).refine(({ service, unit, maxRatePaise }) => (!unit || !!service) && (maxRatePaise === undefined || (!!service && !!unit)));

export async function GET(request: Request) {
  try {
    const account = await requireDiscoveryCustomer(request);
    const input = filters.safeParse(Object.fromEntries(new URL(request.url).searchParams));
    if (!input.success) throw new HttpError(400, "INVALID_DISCOVERY_FILTERS", "Check your discovery filters and try again");
    return Response.json(await discoverHosts(getDatabase(), account, input.data), {
      headers: { "Cache-Control": "no-store" },
    });
  } catch (error) {
    return respondToApiError(error);
  }
}
