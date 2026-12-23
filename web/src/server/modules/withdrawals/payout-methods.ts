import { createCipheriv, createDecipheriv, createHmac, hkdfSync, randomBytes, randomUUID } from "node:crypto";
import { MongoServerError, type Db } from "mongodb";
import { z } from "zod";
import { recordAuditEvent } from "../../shared/audit";
import { HttpError } from "../../shared/http-error";

export const manualPayoutProvider = "manual";
export const selectablePayoutStatus = {
  retiredAt: { $exists: false },
  $or: [
    { status: "approved" },
    { provider: manualPayoutProvider, status: "pending" },
  ],
};

const payoutInput = z.discriminatedUnion("type", [
  z.strictObject({
    type: z.literal("upi"),
    upiId: z.string().trim().toLowerCase().max(120).regex(/^[a-z0-9._-]+@[a-z0-9._-]+$/),
  }),
  z.strictObject({
    type: z.literal("bank"),
    bank: z.string().trim().min(2).max(100),
    branch: z.string().trim().min(2).max(100),
    holder: z.string().trim().min(2).max(100),
    accountNumber: z.string().trim().regex(/^\d{6,34}$/),
    ifsc: z.string().trim().toUpperCase().regex(/^[A-Z]{4}0[A-Z0-9]{6}$/),
    accountType: z.enum(["savings", "current"]),
  }),
]);

export type ManualPayoutDetails = z.infer<typeof payoutInput>;

function encryptionKey() {
  const value = process.env.MANUAL_PAYOUT_DETAILS_KEY ?? "";
  if (!/^[a-fA-F0-9]{64}$/.test(value)) {
    throw new HttpError(503, "PAYOUT_SETUP_UNAVAILABLE", "Payout method setup is currently unavailable");
  }
  return Buffer.from(value, "hex");
}

function additionalData(hostId: string, accountId: string) {
  return Buffer.from(JSON.stringify(["manual-payout-v1", hostId, accountId]));
}

function seal(details: ManualPayoutDetails, key: Buffer, hostId: string, accountId: string) {
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", key, iv);
  cipher.setAAD(additionalData(hostId, accountId));
  const data = Buffer.concat([cipher.update(JSON.stringify(details), "utf8"), cipher.final()]);
  return [iv, cipher.getAuthTag(), data].map((value) => value.toString("base64url")).join(".");
}

function unseal(encrypted: string, hostId: string, accountId: string) {
  try {
    const parts = encrypted.split(".");
    if (parts.length !== 3) throw new Error("Invalid payout record");
    const [iv, tag, data] = parts.map((value) => Buffer.from(value, "base64url"));
    const decipher = createDecipheriv("aes-256-gcm", encryptionKey(), iv, { authTagLength: 16 });
    decipher.setAAD(additionalData(hostId, accountId));
    decipher.setAuthTag(tag);
    const payload = Buffer.concat([decipher.update(data), decipher.final()]).toString("utf8");
    return payoutInput.parse(JSON.parse(payload));
  } catch {
    throw new HttpError(503, "PAYOUT_DETAILS_UNAVAILABLE", "Payout details are unavailable");
  }
}

export async function saveManualPayoutMethod(db: Db, hostId: string, input: unknown) {
  const result = payoutInput.safeParse(input);
  if (!result.success) {
    throw new HttpError(400, "INVALID_PAYOUT_METHOD", "Check the UPI ID or bank account details");
  }
  const details = result.data;
  const key = encryptionKey();
  const fingerprintKey = hkdfSync("sha256", key, Buffer.alloc(0), "manual-payout-fingerprint-v1", 32);
  const destination = details.type === "upi" ? details.upiId : [details.ifsc, details.accountNumber];
  const providerAccountRef = createHmac("sha256", Buffer.from(fingerprintKey))
    .update(JSON.stringify([hostId, details.type, destination])).digest("hex");
  const id = randomUUID();
  const label = details.type === "upi"
    ? `UPI · ${details.upiId[0]}•••@${details.upiId.split("@")[1]}`
    : `${details.bank} · •••• ${details.accountNumber.slice(-4)}`;
  const payout = db.collection("payout_accounts");
  const filter = { provider: manualPayoutProvider, providerAccountRef, hostId };
  const returning = { projection: { _id: 0, id: 1, maskedLabel: 1, status: 1 } };
  const record = {
    id, maskedLabel: label, status: "pending", createdAt: new Date(),
    encryptedDetails: seal(details, key, hostId, id),
  };
  const saved = await payout.findOneAndUpdate(filter, { $setOnInsert: { ...filter, ...record } }, {
    ...returning, upsert: true, returnDocument: "after",
  }).catch((error: unknown) => {
    if (error instanceof MongoServerError && error.code === 11000) return payout.findOne(filter, returning);
    throw error;
  });
  if (!saved) throw new HttpError(503, "PAYOUT_SETUP_UNAVAILABLE", "Could not save the payout method. Try again");
  if (saved.status === "rejected") throw new HttpError(409, "PAYOUT_METHOD_REJECTED", "This payout method is unavailable. Use another method");
  return { id: String(saved.id), maskedLabel: String(saved.maskedLabel), status: String(saved.status) };
}

export async function revealManualPayout(db: Db, adminId: string, withdrawalId: string) {
  return db.client.withSession((session) => session.withTransaction(async () => {
    const withdrawal = await db.collection("withdrawal_requests").findOne({
      id: withdrawalId, status: { $in: ["pending", "approved", "processing"] },
    }, { session, projection: { hostId: 1, payoutAccountId: 1 } });
    const account = withdrawal && await db.collection<{ encryptedDetails: string }>("payout_accounts").findOne({
      id: withdrawal.payoutAccountId, hostId: withdrawal.hostId, provider: manualPayoutProvider,
      status: { $in: ["pending", "approved"] },
    }, { session, projection: { encryptedDetails: 1 } });
    if (!withdrawal || !account?.encryptedDetails) throw new HttpError(404, "PAYOUT_DETAILS_UNAVAILABLE", "Payout details are unavailable");
    const details = unseal(account.encryptedDetails, withdrawal.hostId as string, withdrawal.payoutAccountId as string);
    await recordAuditEvent(db, session, {
      actorId: adminId, action: "withdrawal_payout_details_viewed", targetType: "withdrawal_request",
      targetId: withdrawalId, createdAt: new Date(),
    });
    return details;
  }));
}
