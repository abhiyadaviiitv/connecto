import { requireWalletCustomer } from "../../../../src/server/modules/wallet/access";
import { getDatabase } from "../../../../src/server/shared/db";
import { HttpError, respondToApiError } from "../../../../src/server/shared/http-error";

const limit = 25;
const headers = { "Cache-Control": "no-store" };
const orderPrefix = "order:";

export async function GET(request: Request) {
  try {
    const customer = await requireWalletCustomer(request);
    const db = getDatabase();
    const wallet = await db.collection("wallets").findOne(
      { userId: customer.id, currency: "INR" }, { projection: { id: 1 } },
    );
    const ledger = db.collection<{ id: string; walletId: string; createdAt: Date }>("wallet_ledger_entries");
    const orders = db.collection<{
      id: string; userId: string; brandId: string; status: string; currency: string;
      createdAt: Date; amountPaise: number; provider: string;
    }>("payment_orders");
    const scope = { walletId: wallet?.id };
    const ownership = { userId: customer.id, brandId: { $in: customer.brandIds }, currency: "INR" };
    const after = new URL(request.url).searchParams.get("after");
    const orderCursor = after?.startsWith(orderPrefix) ?? false;
    const cursor = after && after.length <= 128
      ? orderCursor
        ? await orders.findOne({ ...ownership, id: after.slice(orderPrefix.length) }, { projection: { createdAt: 1 } })
        : wallet && await ledger.findOne({ ...scope, id: after }, { projection: { createdAt: 1 } })
      : null;
    if (after !== null && !cursor) throw new HttpError(400, "INVALID_CURSOR", "Refresh the transaction list");

    function before(source: "order" | "ledger") {
      return cursor ? { $or: [
        { createdAt: { $lt: cursor.createdAt } },
        ...(source === "order" && !orderCursor ? [] : [
        source === "ledger" && orderCursor
          ? { createdAt: cursor.createdAt }
          : { createdAt: cursor.createdAt, id: { $lt: orderCursor ? after!.slice(orderPrefix.length) : after! } },
      ]),
      ] } : {};
    }

    const [entries, attempts] = await Promise.all([
      wallet ? ledger.find({ ...scope, ...before("ledger") }, {
        projection: { _id: 0, id: 1, reason: 1, createdAt: 1, paidDeltaPaise: 1, promoDeltaPaise: 1 },
      }).sort({ createdAt: -1, id: -1 }).limit(limit + 1).toArray() : [],
      orders.find({
        ...ownership,
        status: { $in: ["pending", "failed"] },
        ...before("order"),
      }, {
        projection: { _id: 0, id: 1, createdAt: 1, status: 1, amountPaise: 1, provider: 1 },
      }).sort({ createdAt: -1, id: -1 }).limit(limit + 1).toArray(),
    ]);

    // Paid recharges appear in the ledger after crediting. Unsettled attempts
    // have no ledger entry and must be visible even before a wallet exists.
    const rows = [
      ...entries.map(row => ({ ...row, cursor: row.id, attempt: false })),
      ...attempts.map(row => ({ ...row, reason: "recharge", cursor: orderPrefix + row.id, attempt: true })),
    ].sort((a, b) => b.createdAt.getTime() - a.createdAt.getTime()
      || Number(b.attempt) - Number(a.attempt)
      || (a.id < b.id ? 1 : a.id > b.id ? -1 : 0));
    const page = rows.slice(0, limit);
    const transactions = page.map(({ cursor: _cursor, attempt: _attempt, ...row }) => row);
    return Response.json({ transactions, nextCursor: rows.length > limit ? page.at(-1)!.cursor : null }, { headers });
  } catch (error) {
    return respondToApiError(error);
  }
}
