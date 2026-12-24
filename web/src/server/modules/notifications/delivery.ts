import { randomUUID } from "node:crypto";
import { getMessaging } from "firebase-admin/messaging";
import type { Db } from "mongodb";
import { firebaseAuth } from "../auth/firebase";

const templates = {
  incoming_call: { title: "Incoming call", body: "Open Guftagu for your call request.", preference: "calls" },
  new_message: { title: "New message", body: "Open Guftagu to view your message.", preference: "messages" },
  promotion: { title: "Guftagu offer", body: "Open Guftagu to see the offer.", preference: "promotions" },
  withdrawal_status: { title: "Withdrawal update", body: "Open Guftagu to see your withdrawal status.", preference: null },
  host_review: { title: "Host application update", body: "Open Guftagu to see your application status.", preference: null },
} as const;

export async function deliverNotification(db: Db, userId: string, brandIds: string[], event: keyof typeof templates, details: Record<string, string> = {}) {
  const { title: defaultTitle, body: defaultBody, preference } = templates[event];
  const title = event === "withdrawal_status" && details.status
    ? `Withdrawal ${details.status}`
    : defaultTitle;
  const body = event === "incoming_call" && details.callerName
    ? `${details.callerName} requested a ${details.service === "video" ? "video" : "voice"} call.`
    : defaultBody;
  const crossBrand = event === "incoming_call" || event === "new_message";
  const account = await
    db.collection<{ brandIds: string[] }>("users").findOne({
      id: userId,
      isDummy: false,
      accountStatus: event === "host_review" ? { $in: ["active", "pending"] } : "active",
    });
  if (!account) return;
  const brands = await db.collection<{ id: string }>("brands").find({
    id: { $in: crossBrand ? account.brandIds : brandIds }, enabled: true,
  }).toArray();
  const brandId = brands.find(({ id }) => account.brandIds.includes(id))?.id;
  if (!brandId) return;
  const referenceId = details.callId ?? details.conversationId ?? details.withdrawalId;
  if (event !== "promotion") await db.collection("notifications").insertOne({
    id: randomUUID(), userId, brandId, type: event, title, body, createdAt: new Date(),
    ...(referenceId ? { referenceId } : {}),
  });

  if (preference) {
    const preferences = await db.collection("notification_preferences").findOne({ userId });
    if (!(preferences?.[preference] ?? (preference !== "promotions"))) return;
  }
  const expiresAt = event === "incoming_call" ? Date.parse(details.expiresAt) : undefined;
  if (expiresAt !== undefined && (!Number.isFinite(expiresAt) || expiresAt <= Date.now())) return;
  const devices = db.collection<{ token: string; updatedAt: Date; callActions?: boolean }>("device_tokens");
  const registrations = devices.find({
    userId,
    active: true,
    platform: "android",
    brandId: { $in: brands.map(({ id }) => id).filter((id) => account.brandIds.includes(id)) },
  }).sort({ updatedAt: -1 });
  for await (const registration of registrations) {
    const ttl = expiresAt === undefined ? undefined : expiresAt - Date.now();
    if (ttl !== undefined && ttl <= 0) break;
    const nativeCall = event === "incoming_call" && registration.callActions === true;
    try {
      await getMessaging(firebaseAuth().app).send({
        fid: registration.token,
        ...(nativeCall ? {} : { notification: { title, body } }),
        data: { ...details, event },
        android: {
          ...(crossBrand ? { priority: "high" as const } : {}),
          ...(ttl === undefined ? {} : { ttl }),
          ...(!nativeCall ? { notification: {
            visibility: "private",
            ...(crossBrand ? { channelId: event === "incoming_call" ? "connecto_incoming_calls" : "connecto_messages", sound: "default" } : {}),
          } } : {}),
        },
      });
    } catch (error) {
      const code = typeof error === "object" && error !== null && "code" in error ? error.code : null;
      if (code !== "messaging/registration-token-not-registered") {
        console.error("Push delivery failed", event, typeof code === "string" ? code : "UNKNOWN");
        continue;
      }
      await devices.updateOne(
        { _id: registration._id, userId, updatedAt: registration.updatedAt },
        { $set: { active: false } },
      );
    }
  }
}
