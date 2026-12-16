import { randomUUID } from "node:crypto";
import type { Db } from "mongodb";
import { HttpError } from "../../shared/http-error";
import { creditHostEarnings } from "./earnings";
import { applyWalletOperation } from "../wallet/ledger";

type BillingSnapshot = {
  amountPaise: number;
  currency: "INR";
  unit: "minute";
  rateVersion: number;
  billingIncrementSeconds: number;
  hostShareBps: number;
};

type ConnectedSession = {
  id: string;
  customerId: string;
  hostId: string;
  status: "connected" | "completed";
  rtcEndedAt?: Date;
  service: "audio" | "video";
  connectedAt: Date;
  nextDueAt: Date;
  chargedPaise: number;
  priceSnapshot: BillingSnapshot;
};

const dueSession = (now: Date) => ({
  status: "connected" as const,
  service: { $in: ["audio", "video"] as ConnectedSession["service"][] },
  connectedAt: { $type: "date" as const, $lte: now },
  nextDueAt: { $type: "date" as const, $lte: now },
  endedAt: { $exists: false },
});

const finalizedSession = (now: Date) => ({
  status: "completed" as const,
  service: { $in: ["audio", "video"] as ConnectedSession["service"][] },
  connectedAt: { $type: "date" as const },
  rtcEndedAt: { $type: "date" as const, $lte: now },
  nextDueAt: { $type: "date" as const },
  billingFinalizedAt: { $exists: false },
});

const invalidSnapshot = () => new HttpError(409, "INVALID_BILLING_SNAPSHOT", "The call has invalid billing data");

function calculate(session: ConnectedSession, now: Date, paidPaise: number) {
  const { amountPaise, billingIncrementSeconds: increment, hostShareBps, currency, unit } = session.priceSnapshot;
  if (currency !== "INR" || unit !== "minute" ||
      !Number.isSafeInteger(amountPaise) || amountPaise < 1 ||
      !Number.isSafeInteger(increment) || increment < 1 ||
      !Number.isInteger(hostShareBps) || hostShareBps < 0 || hostShareBps > 10000 ||
      !Number.isSafeInteger(session.chargedPaise) || session.chargedPaise < 0) throw invalidSnapshot();

  const connectedMs = session.connectedAt.getTime();
  const connectedSeconds = Math.max(0, Math.floor((now.getTime() - connectedMs) / 1000));
  const elapsedUnits = Math.floor(connectedSeconds / increment);
  const incrementMs = increment * 1000;
  const previous = Math.max(0, Math.floor((session.nextDueAt.getTime() - connectedMs) / incrementMs) - 1);
  const numerator = BigInt(amountPaise) * BigInt(increment);
  const budget = BigInt(session.chargedPaise) + BigInt(paidPaise);
  // The amount for N units is rounded down to whole paise.
  const affordableUnits = ((budget + 1n) * 60n - 1n) / numerator;
  const exhausted = affordableUnits < BigInt(elapsedUnits);
  const completed = exhausted ? Number(affordableUnits) : elapsedUnits;
  const total = numerator * BigInt(completed) / 60n;
  const before = BigInt(session.chargedPaise);
  const nextDueAt = new Date(connectedMs + (completed + 1) * incrementMs);
  if (total > BigInt(Number.MAX_SAFE_INTEGER) || total < before || Number.isNaN(nextDueAt.getTime())) throw invalidSnapshot();

  const hostCredit = (value: bigint) => value * BigInt(hostShareBps) / 10000n;
  return {
    exhausted, completed, units: completed - previous, connectedSeconds, nextDueAt,
    totalPaise: Number(total), chargePaise: Number(total - before),
    hostPaise: Number(hostCredit(total) - hostCredit(before)),
  };
}

export async function billConnectedSession(db: Db, id: string, now = new Date(), finalizedOnly = false) {
  const sessions = db.collection<ConnectedSession>("interaction_sessions");
  return db.client.withSession((session) => session.withTransaction(async () => {
    const call = await sessions.findOne({ id, ...(finalizedOnly ? finalizedSession(now) : dueSession(now)) }, { session });
    if (!call) return false;
    const wallet = await db.collection("wallets").findOne(
      { userId: call.customerId, currency: "INR" }, { session, projection: { paidPaise: 1 } },
    );
    const charge = calculate(call, call.rtcEndedAt ?? now, wallet?.paidPaise ?? 0);
    if (charge.units <= 0 && !finalizedOnly && !charge.exhausted) return false;
    const final = finalizedOnly || charge.exhausted;

    const updated = await sessions.updateOne(
      { id, status: call.status, nextDueAt: call.nextDueAt },
      { $set: {
        chargedPaise: charge.totalPaise, connectedSeconds: charge.connectedSeconds,
        ...(final ? { billingFinalizedAt: now } : { nextDueAt: charge.nextDueAt }), updatedAt: now,
        ...(charge.exhausted && !finalizedOnly ? { status: "completed", endedAt: now, endReason: "insufficient_balance" } : {}),
      }, ...(final ? { $unset: { nextDueAt: "" } } : {}) },
      { session },
    );
    if (updated.matchedCount !== 1) return false;
    if (charge.exhausted && !finalizedOnly) {
      await db.collection("host_reservations").deleteOne({ sessionId: id }, { session });
    }
    if (charge.chargePaise === 0) return true;

    const operationId = `bill:${call.id}:${charge.completed}`;
    await applyWalletOperation(db, call.customerId, {
      operationId, referenceId: call.id, reason: "session_charge",
      paidDeltaPaise: -charge.chargePaise, promoDeltaPaise: 0,
    }, session);
    await creditHostEarnings(db, session, call.hostId, call.id, operationId, charge.hostPaise);
    await db.collection("billing_entries").insertOne({
      id: randomUUID(), operationId, sessionId: call.id,
      customerChargePaise: charge.chargePaise, hostCreditPaise: charge.hostPaise,
      platformPaise: charge.chargePaise - charge.hostPaise,
      paidPaise: charge.chargePaise, promoPaise: 0, units: charge.units, createdAt: now,
    }, { session });
    return true;
  }));
}

export async function endUnaffordableCalls(db: Db, now: Date) {
  const sessions = db.collection<ConnectedSession>("interaction_sessions");
  const pending = await sessions.find(dueSession(now), { projection: { id: 1 } }).limit(100).toArray();
  for (const { id } of pending) {
    await db.client.withSession((session) => session.withTransaction(async () => {
      const call = await sessions.findOne({ id, ...dueSession(now) }, { session });
      if (!call) return;
      const wallet = await db.collection("wallets").findOne({ userId: call.customerId, currency: "INR" }, { session });
      if (!calculate(call, now, wallet?.paidPaise ?? 0).exhausted) return;
      await sessions.updateOne({ id, status: "connected" }, {
        $set: { status: "completed", endedAt: now, endReason: "insufficient_balance", updatedAt: now },
      }, { session });
      await db.collection("host_reservations").deleteOne({ sessionId: id }, { session });
    }));
  }
}

export async function billDueSessions(db: Db, now = new Date(), finalizedOnly = false) {
  const due = await db.collection<ConnectedSession>("interaction_sessions").find(
    finalizedOnly ? finalizedSession(now) : dueSession(now), { projection: { id: 1 }, sort: { nextDueAt: 1, id: 1 }, limit: 100 },
  ).toArray();
  let processed = 0;
  let insufficient = 0;
  let failed = 0;
  for (const { id } of due) {
    try {
      if (await billConnectedSession(db, id, now, finalizedOnly)) processed++;
    } catch (error) {
      if (error instanceof HttpError && error.code === "INSUFFICIENT_WALLET_BALANCE") insufficient++;
      else failed++;
    }
  }
  return { processed, insufficient, failed };
}
