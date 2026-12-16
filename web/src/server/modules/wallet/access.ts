import { authenticate } from "../auth/identity";
import { HttpError } from "../../shared/http-error";

export async function requireWalletCustomer(request: Request) {
  const actor = await authenticate(request);
  if (actor?.role !== "customer" || actor.accountStatus !== "active") {
    throw new HttpError(403, "WALLET_FORBIDDEN", "An active customer account is required");
  }
  return actor;
}
