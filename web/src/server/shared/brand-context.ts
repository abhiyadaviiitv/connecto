import { HttpError } from "./http-error";

export function requestedBrand(request: Request) {
  const values = new URL(request.url).searchParams.getAll("brand");
  if (!values.length) return undefined;
  if (values.length !== 1 || !/^[a-zA-Z0-9_-]{1,128}$/.test(values[0])) {
    throw new HttpError(400, "INVALID_BRAND", "Provide one valid brand ID");
  }
  return values[0];
}

export function scopeBrandMembership(brandIds: string[], brandId?: string) {
  if (brandId === undefined) return brandIds;
  if (!brandIds.includes(brandId)) throw new HttpError(403, "BRAND_FORBIDDEN", "This account cannot access the requested brand");
  return [brandId];
}

export function onboardingBrand(request: Request, env: Record<string, string | undefined> = process.env) {
  const fallback = env.ONBOARDING_BRAND_ID?.trim();
  const brand = requestedBrand(request) ?? fallback;
  const allowed = (env.ONBOARDING_ALLOWED_BRAND_IDS ?? "").split(",").map(value => value.trim());
  if (!brand || (brand !== fallback && !allowed.includes(brand))) {
    throw new HttpError(503, "ONBOARDING_UNAVAILABLE", "Onboarding is unavailable for this brand");
  }
  return brand;
}
