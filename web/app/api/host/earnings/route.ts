import { randomUUID } from "node:crypto";
import { z } from "zod";
import { authenticate } from "../../../../src/server/modules/auth/identity";
import { getEarningsStatement, holdEarnings } from "../../../../src/server/modules/billing/earnings";
import { selectablePayoutStatus } from "../../../../src/server/modules/withdrawals/payout-methods";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

export const runtime = "nodejs";

const payload = z.strictObject({
  amountPaise: z.number().int().positive().max(Number.MAX_SAFE_INTEGER),
  payoutAccountId: z.string().min(1).max(128),
});

async function requireHost(request: Request) {
  const actor = await authenticate(request);
  if (actor?.role !== "host" || actor.accountStatus !== "active") {
    throw new HttpError(403, "EARNINGS_FORBIDDEN", "An active host account is required");
  }
  return actor.id;
}

const noStore = { "Cache-Control": "no-store" };
const requestFields = { _id: 0, id: 1, amountPaise: 1, status: 1, payoutAccountId: 1, createdAt: 1 };

export async function GET(request: Request) {
  try {
    const hostId = await requireHost(request);
    const db = getDatabase();
    const [statement, withdrawals, payoutAccounts] = await Promise.all([
      getEarningsStatement(db, hostId),
      db.collection("withdrawal_requests").find({ hostId }, { projection: requestFields })
        .sort({ createdAt: -1, id: -1 }).limit(50).toArray(),
      db.collection("payout_accounts").find({ hostId, retiredAt: { $exists: false }, status: { $in: ["approved", "pending", "rejected"] } }, { projection: { _id: 0, id: 1, maskedLabel: 1, status: 1, provider: 1 } }).sort({ createdAt: -1, id: 1 }).toArray(),
    ]);
    return Response.json({ ...statement, withdrawals, payoutAccounts }, { headers: noStore });
  } catch (error) {
    return respondToApiError(error);
  }
}

export async function POST(request: Request) {
  try {
    const hostId = await requireHost(request);
    const operationId = request.headers.get("Idempotency-Key");
    if (!operationId || !/^[A-Za-z0-9_-]{8,128}$/.test(operationId)) {
      throw new HttpError(400, "INVALID_IDEMPOTENCY_KEY", "Provide a valid withdrawal request ID");
    }
    const input = payload.safeParse(await request.json().catch(() => null));
    if (!input.success) throw new HttpError(400, "INVALID_WITHDRAWAL", "Provide an amount and payout account");
    const { amountPaise, payoutAccountId } = input.data;
    const db = getDatabase();
    const withdrawals = db.collection("withdrawal_requests");
    const result = await db.client.withSession((session) => session.withTransaction(async () => {
      const existing = await withdrawals.findOne({ hostId, operationId }, { session, projection: requestFields });
      if (existing) {
        if (existing.amountPaise !== amountPaise || existing.payoutAccountId !== payoutAccountId) {
          throw new HttpError(409, "WITHDRAWAL_CONFLICT", "This request ID was used with different details");
        }
        return { withdrawal: existing, created: false };
      }
      const payout = await db.collection("payout_accounts").findOne({ id: payoutAccountId, hostId, ...selectablePayoutStatus }, { session, projection: { _id: 1 } });
      if (!payout) throw new HttpError(404, "PAYOUT_ACCOUNT_NOT_FOUND", "Select an available payout method");
      const withdrawal = { id: randomUUID(), payoutAccountId, amountPaise, status: "pending", createdAt: new Date() };
      await holdEarnings(db, session, withdrawal.id, hostId, amountPaise);
      await withdrawals.insertOne({ ...withdrawal, hostId, operationId, currency: "INR" }, { session });
      return { withdrawal, created: true };
    }));
    return Response.json(result.withdrawal, { status: result.created ? 201 : 200, headers: noStore });
  } catch (error) {
    return respondToApiError(error);
  }
}
