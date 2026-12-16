import { randomUUID } from "node:crypto";
import type { ClientSession, Db } from "mongodb";
import { HttpError } from "../../shared/http-error";

type Reason = "session_credit" | "withdrawal_hold" | "withdrawal_release" | "payout";
type Balances = { availablePaise: number; heldPaise: number; paidOutPaise: number };
type Hold = { id: string; withdrawalId: string; hostId: string; amountPaise: number; state: "held" | "released" | "settled"; createdAt: Date; updatedAt?: Date };

const zero: Balances = { availablePaise: 0, heldPaise: 0, paidOutPaise: 0 };
const conflict = () => new HttpError(409, "WITHDRAWAL_HOLD_CONFLICT", "Withdrawal hold is unavailable for this action");

async function post(db: Db, session: ClientSession, hostId: string, referenceId: string, operationId: string, reason: Reason, deltas: Balances) {
  const ledger = db.collection("earnings_ledger");
  const existing = await ledger.findOne({ hostId, operationId }, { session });
  const { availablePaise: availableDeltaPaise, heldPaise: heldDeltaPaise, paidOutPaise: paidOutDeltaPaise } = deltas;
  if (existing) {
    if (existing.referenceId !== referenceId || existing.reason !== reason ||
        existing.availableDeltaPaise !== availableDeltaPaise || existing.heldDeltaPaise !== heldDeltaPaise ||
        existing.paidOutDeltaPaise !== paidOutDeltaPaise) throw conflict();
    return;
  }

  const accounts = db.collection("earnings_accounts");
  const selector = { hostId, currency: "INR" };
  const account = await accounts.findOne(selector, { session }) ?? zero;
  const next = {
    availablePaise: account.availablePaise + availableDeltaPaise,
    heldPaise: account.heldPaise + heldDeltaPaise,
    paidOutPaise: account.paidOutPaise + paidOutDeltaPaise,
  };
  if (Object.values(next).some((value) => !Number.isSafeInteger(value) || value < 0)) {
    throw new HttpError(409, "EARNINGS_BALANCE_CONFLICT", "Earnings balance cannot cover this operation");
  }
  const now = new Date();
  await accounts.updateOne(selector, {
    $setOnInsert: { id: randomUUID(), createdAt: now },
    $set: { ...next, updatedAt: now },
  }, { upsert: true, session });
  await ledger.insertOne({
    id: randomUUID(), hostId, operationId, referenceId, reason,
    availableDeltaPaise, heldDeltaPaise, paidOutDeltaPaise, createdAt: now,
  }, { session });
}

export async function creditHostEarnings(db: Db, session: ClientSession, hostId: string, referenceId: string, operationId: string, amountPaise: number) {
  if (amountPaise === 0) return;
  if (!Number.isSafeInteger(amountPaise) || amountPaise < 0) throw new Error("Invalid host credit");
  await post(db, session, hostId, referenceId, operationId, "session_credit", { ...zero, availablePaise: amountPaise });
}

export async function getEarningsStatement(db: Db, hostId: string) {
  return db.client.withSession((session) => session.withTransaction(async () => {
    const account = await db.collection("earnings_accounts").findOne({ hostId, currency: "INR" }, { session });
    const { availablePaise, heldPaise, paidOutPaise } = account ?? zero;
    const entries = await db.collection("earnings_ledger").find({ hostId }, {
      session, projection: { _id: 0, id: 1, referenceId: 1, reason: 1, availableDeltaPaise: 1, heldDeltaPaise: 1, paidOutDeltaPaise: 1, createdAt: 1 },
    }).sort({ createdAt: -1, id: -1 }).limit(50).toArray();
    return { currency: "INR", availablePaise, heldPaise, paidOutPaise, entries };
  }, { readConcern: { level: "snapshot" } }));
}

// The withdrawal workflow supplies its transaction so the request and hold commit together.
export async function holdEarnings(db: Db, session: ClientSession, withdrawalId: string, hostId: string, amountPaise: number) {
  if (!Number.isSafeInteger(amountPaise) || amountPaise <= 0) {
    throw new HttpError(400, "INVALID_WITHDRAWAL_AMOUNT", "Enter a positive amount in paise");
  }
  const holds = db.collection<Hold>("withdrawal_holds");
  const existing = await holds.findOne({ withdrawalId }, { session });
  if (existing) {
    if (existing.hostId !== hostId || existing.amountPaise !== amountPaise || existing.state !== "held") throw conflict();
    return;
  }
  await post(db, session, hostId, withdrawalId, `hold:${withdrawalId}`, "withdrawal_hold", {
    ...zero, availablePaise: -amountPaise, heldPaise: amountPaise,
  });
  await holds.insertOne({ id: randomUUID(), withdrawalId, hostId, amountPaise, state: "held", createdAt: new Date() }, { session });
}

async function closeHold(db: Db, session: ClientSession, withdrawalId: string, state: "released" | "settled", payoutReference?: string) {
  const holds = db.collection<Hold>("withdrawal_holds");
  const hold = await holds.findOne({ withdrawalId }, { session });
  if (!hold || (hold.state !== "held" && hold.state !== state)) throw conflict();
  const { hostId, amountPaise } = hold;
  const settled = state === "settled";
  await post(db, session, hostId, payoutReference ?? withdrawalId, `${state}:${withdrawalId}`, settled ? "payout" : "withdrawal_release", {
    availablePaise: settled ? 0 : amountPaise,
    heldPaise: -amountPaise,
    paidOutPaise: settled ? amountPaise : 0,
  });
  if (hold.state === "held") await holds.updateOne({ withdrawalId, state: "held" }, { $set: { state, updatedAt: new Date() } }, { session });
}

export function releaseHold(db: Db, session: ClientSession, withdrawalId: string) {
  return closeHold(db, session, withdrawalId, "released");
}

export function settleHold(db: Db, session: ClientSession, withdrawalId: string, payoutReference: string) {
  if (!payoutReference.trim()) throw new HttpError(400, "PAYOUT_REFERENCE_REQUIRED", "A confirmed payout reference is required");
  return closeHold(db, session, withdrawalId, "settled", payoutReference.trim());
}
