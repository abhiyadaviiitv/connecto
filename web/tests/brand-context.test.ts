import assert from "node:assert/strict";
import test from "node:test";
import { onboardingBrand, requestedBrand, scopeBrandMembership } from "../src/server/shared/brand-context";

const brands = ["demo_brand_a", "demo_brand_b", "demo_brand_c"];
const request = (query = "") => new Request("https://connecto.example/api/sessions" + query);

test("each brand selects its own authorized membership and onboarding target", () => {
  const env = { ONBOARDING_BRAND_ID: brands[0], ONBOARDING_ALLOWED_BRAND_IDS: brands.join(",") };
  for (const brand of brands) {
    const incoming = request("?brand=" + brand);
    assert.equal(onboardingBrand(incoming, env), brand);
    assert.deepEqual(scopeBrandMembership(brands, requestedBrand(incoming)), [brand]);
    assert.throws(() => scopeBrandMembership(brands.filter(id => id !== brand), brand), { code: "BRAND_FORBIDDEN" });
  }

  assert.equal(onboardingBrand(request(), env), brands[0]);
  assert.deepEqual(scopeBrandMembership(brands, requestedBrand(request())), brands);
  assert.throws(() => onboardingBrand(request("?brand=other"), env), { code: "ONBOARDING_UNAVAILABLE" });
  assert.throws(() => requestedBrand(request("?brand=demo_brand_a&brand=demo_brand_b")), { code: "INVALID_BRAND" });
});
