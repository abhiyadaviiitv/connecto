import { randomUUID } from "node:crypto";
import { MongoServerError, type ClientSession, type Db } from "mongodb";
import { z } from "zod";
import { HttpError } from "../../shared/http-error";

const currency = "INR" as const;
const maximum = Number.MAX_SAFE_INTEGER;
const paise = z.number().int().min(-maximum).max(maximum);
const reference = z.string().trim().min(1).max(128);

const ledgerOperation = z.strictObject({
  operationId: reference,
  referenceId: reference,
  paidDeltaPaise: paise,
  promoDeltaPaise: paise,
  reason: z.enum(["recharge", "bonus", "session_charge", "refund", "adjustment", "expiry"]),
});

type Operation = z.infer<typeof ledgerOperation>;
type Wallet = {
  id: string;
  userId: string;
  currency: typeof currency;
  paidPaise: number;
  promoPaise: number;
  createdAt: Date;
};
type LedgerEntry = Operation & { id: string; walletId: string; createdAt: Date };

function validateOperation(input: Operation) {
  const operation = ledgerOperation.safeParse(input);
  if (!operation.success) throw new HttpError(400, "INVALID_WALLET_OPERATION", "Provide valid wallet amounts and references");
  const { paidDeltaPaise: paid, promoDeltaPaise: promo, reason } = operation.data;
  const allowed = {
    recharge: paid > 0 && promo >= 0,
    bonus: paid === 0 && promo > 0,
    session_charge: paid <= 0 && promo <= 0,
    refund: paid >= 0 && promo >= 0,
    adjustment: true,
    expiry: paid === 0 && promo < 0,
  };
  if ((!paid && !promo) || !allowed[reason]) {
    throw new HttpError(400, "INVALID_WALLET_OPERATION", "The balance change is invalid for this operation");
  }
  return operation.data;
}

function summarize(balance: Pick<Wallet, "paidPaise" | "promoPaise">) {
  const { paidPaise, promoPaise } = balance;
  if (paidPaise < 0 || promoPaise < 0) {
    throw new HttpError(409, "INSUFFICIENT_WALLET_BALANCE", "Insufficient wallet balance");
  }
  const totalPaise = paidPaise + promoPaise;
  if (![paidPaise, promoPaise, totalPaise].every(Number.isSafeInteger)) {
    throw new HttpError(409, "WALLET_BALANCE_LIMIT", "Wallet balance exceeds the supported limit");
  }
  return { currency, paidPaise, promoPaise, totalPaise };
}

export async function getWalletBalance(db: Db, userId: string) {
  const wallet = await db.collection<Wallet>("wallets").findOne({ userId, currency });
  return summarize(wallet ?? { paidPaise: 0, promoPaise: 0 });
}

function replay(entry: LedgerEntry, operation: Operation) {
  if (entry.paidDeltaPaise !== operation.paidDeltaPaise ||
      entry.promoDeltaPaise !== operation.promoDeltaPaise ||
      entry.reason !== operation.reason || entry.referenceId !== operation.referenceId) {
    throw new HttpError(409, "WALLET_OPERATION_CONFLICT", "This wallet operation ID was already used");
  }
  return entry;
}

// Trusted server-side callers supply a stable operation ID, such as an approved
// payment reference. The wallet snapshot and ledger entry commit together.
export async function applyWalletOperation(db: Db, userId: string, input: Operation, transaction?: ClientSession) {
  const operation = validateOperation(input);
  const wallets = db.collection<Wallet>("wallets");
  const ledger = db.collection<LedgerEntry>("wallet_ledger_entries");
  const selector = { userId, currency };
  const createdAt = new Date();
  const newWalletId = randomUUID();
  const entryId = randomUUID();

  const write = async (session: ClientSession) => {
    const options = { session, projection: { _id: 0 } };
    const owner = await db.collection("users").findOne({ id: userId, role: "customer", isDummy: false }, options);
    if (!owner) throw new HttpError(404, "WALLET_OWNER_NOT_FOUND", "Wallet owner unavailable");

    const wallet = await wallets.findOne(selector, options);
    const walletId = wallet?.id ?? newWalletId;
    if (wallet) {
      const existing = await ledger.findOne({ walletId, operationId: operation.operationId }, options);
      if (existing) return { entry: replay(existing, operation), applied: false };
    }

    const { paidPaise, promoPaise } = summarize({
      paidPaise: (wallet?.paidPaise ?? 0) + operation.paidDeltaPaise,
      promoPaise: (wallet?.promoPaise ?? 0) + operation.promoDeltaPaise,
    });
    if (wallet) {
      await wallets.updateOne({ id: walletId }, { $set: { paidPaise, promoPaise, updatedAt: createdAt } }, { session });
    } else {
      await wallets.insertOne({ id: walletId, ...selector, paidPaise, promoPaise, createdAt }, { session });
    }

    const entry = { ...operation, id: entryId, walletId, createdAt };
    await ledger.insertOne({ ...entry }, { session });
    return { entry, applied: true };
  };
  if (transaction) return write(transaction);
  const apply = () => db.client.withSession((session) => session.withTransaction(() => write(session)));

  try {
    return await apply();
  } catch (error) {
    // Concurrent first operations can race on the unique wallet index.
    if (!(error instanceof MongoServerError) || error.code !== 11000) throw error;
    return apply();
  }
}
