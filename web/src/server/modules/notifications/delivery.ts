import { getMessaging } from "firebase-admin/messaging";
import type { Db } from "mongodb";
import { firebaseAuth } from "../auth/firebase";

const templates = {
  incoming_call: { title: "Incoming call", body: "Open Connecto for your call request.", preference: "calls" },
  new_message: { title: "New message", body: "Open Connecto to view your message.", preference: "messages" },
  promotion: { title: "Connecto offer", body: "Open Connecto to see the offer.", preference: "promotions" },
  withdrawal_status: { title: "Withdrawal update", body: "Open Connecto to see your withdrawal status.", preference: null },
  host_review: { title: "Host application update", body: "Open Connecto to see your application status.", preference: null },
} as const;

export async function deliverNotification(db: Db, userId: string, brandIds: string[], event: keyof typeof templates) {
  const { title, body, preference } = templates[event];
  if (preference) {
    const preferences = await db.collection("notification_preferences").findOne({ userId });
    if (!(preferences?.[preference] ?? (preference !== "promotions"))) return;
  }
  const [account, brands] = await Promise.all([
    db.collection<{ brandIds: string[] }>("users").findOne({
      id: userId,
      isDummy: false,
      accountStatus: event === "host_review" ? { $in: ["active", "pending"] } : "active",
    }),
    db.collection<{ id: string }>("brands").find({ id: { $in: brandIds }, enabled: true }).toArray(),
  ]);
  if (!account) return;
  const devices = db.collection<{ token: string; updatedAt: Date }>("device_tokens");
  const registrations = devices.find({
    userId,
    active: true,
    platform: "android",
    brandId: { $in: brands.map(({ id }) => id).filter((id) => account.brandIds.includes(id)) },
  });
  for await (const registration of registrations) {
    try {
      await getMessaging(firebaseAuth().app).send({
        fid: registration.token,
        notification: { title, body },
        ...(event === "withdrawal_status" ? { data: { event } } : {}),
        android: { notification: { visibility: "private" } },
      });
    } catch (error) {
      const code = typeof error === "object" && error !== null && "code" in error ? error.code : null;
      if (code !== "messaging/registration-token-not-registered") throw error;
      await devices.updateOne(
        { _id: registration._id, userId, updatedAt: registration.updatedAt },
        { $set: { active: false } },
      );
    }
  }
}
