import type { ClientSession, Db } from "mongodb";

type Totals = { entries: number; charges: number; host: number; platform: number; mismatches: number };

export async function reconcileCallCharges(db: Db, session?: ClientSession): Promise<Totals> {
  const [totals] = await db.collection("billing_entries").aggregate<Totals>([
    { $group: {
      _id: null,
      entries: { $sum: 1 },
      charges: { $sum: "$customerChargePaise" },
      host: { $sum: "$hostCreditPaise" },
      platform: { $sum: "$platformPaise" },
      mismatches: { $sum: { $cond: [
        { $eq: ["$customerChargePaise", { $add: ["$hostCreditPaise", "$platformPaise"] }] }, 0, 1,
      ] } },
    } },
    { $project: { _id: 0 } },
  ], { session }).toArray();
  return totals ?? { entries: 0, charges: 0, host: 0, platform: 0, mismatches: 0 };
}

export async function reconcileCallReport(db: Db) {
  return db.client.withSession(session => session.withTransaction(async () => {
    const totals = await reconcileCallCharges(db, session);
    const ledgers = await reconcileRecentCallLedgers(db, session);
    return { totals, ledgers };
  }, { readConcern: { level: "snapshot" } }));
}

async function reconcileRecentCallLedgers(db: Db, session: ClientSession) {
  const entries = await db.collection("billing_entries").find(
    { operationId: /^bill:/ },
    { session, projection: { _id: 0, operationId: 1, sessionId: 1, paidPaise: 1, promoPaise: 1, hostCreditPaise: 1 } },
  ).sort({ createdAt: -1, id: -1 }).limit(100).toArray();
  if (!entries.length) return { checked: 0, walletMismatches: 0, earningsMismatches: 0 };

  const operationIds = entries.map(entry => entry.operationId);
  const wallet = await db.collection("wallet_ledger_entries").find(
    { operationId: { $in: operationIds }, reason: "session_charge" },
    { session, projection: { operationId: 1, walletId: 1, referenceId: 1, paidDeltaPaise: 1, promoDeltaPaise: 1 } },
  ).toArray();
  const earnings = await db.collection("earnings_ledger").find(
    { operationId: { $in: operationIds }, reason: "session_credit" },
    { session, projection: { operationId: 1, hostId: 1, referenceId: 1, availableDeltaPaise: 1, heldDeltaPaise: 1, paidOutDeltaPaise: 1 } },
  ).toArray();
  const calls = await db.collection("interaction_sessions").find(
    { id: { $in: entries.map(entry => entry.sessionId) } },
    { session, projection: { id: 1, customerId: 1, hostId: 1 } },
  ).toArray();
  const wallets = await db.collection("wallets").find(
    { id: { $in: wallet.map(row => row.walletId) } },
    { session, projection: { id: 1, userId: 1 } },
  ).toArray();
  const callsById = new Map(calls.map(row => [row.id, row]));
  const walletOwners = new Map(wallets.map(row => [row.id, row.userId]));
  const debitsByOperation = Map.groupBy(wallet, row => row.operationId);
  const creditsByOperation = Map.groupBy(earnings, row => row.operationId);

  let walletMismatches = 0;
  let earningsMismatches = 0;
  for (const entry of entries) {
    const call = callsById.get(entry.sessionId);
    const debits = debitsByOperation.get(entry.operationId) ?? [];
    const credits = creditsByOperation.get(entry.operationId) ?? [];
    const debit = debits[0];
    const credit = credits[0];
    if (!call || debits.length !== 1 || walletOwners.get(debit.walletId) !== call.customerId ||
        debit.referenceId !== entry.sessionId || debit.paidDeltaPaise !== -entry.paidPaise ||
        debit.promoDeltaPaise !== -entry.promoPaise) walletMismatches++;
    if (!call || (entry.hostCreditPaise === 0 ? credits.length !== 0 :
        credits.length !== 1 || credit.hostId !== call.hostId || credit.referenceId !== entry.sessionId ||
        credit.availableDeltaPaise !== entry.hostCreditPaise || credit.heldDeltaPaise !== 0 ||
        credit.paidOutDeltaPaise !== 0)) earningsMismatches++;
  }
  return { checked: entries.length, walletMismatches, earningsMismatches };
}
