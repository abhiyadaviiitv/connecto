import { randomUUID } from "node:crypto";
import type { Db } from "mongodb";
import { z } from "zod";
import { HttpError } from "../../shared/http-error";
import { recordAuditEvent } from "../../shared/audit";
import type { StaffPermission } from "../auth/staff-access";

export async function operationalMetrics(db: Db, permissions: StaffPermission[], now = new Date()) {
  const since = new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000);
  const openReports = permissions.includes("reports.review")
    ? db.collection("reports").countDocuments({ status: "open" })
    : null;
  const metrics: { label: string; value: number }[] = [];
  const [counts, reports] = await Promise.all([
    permissions.includes("accounts.read") ? Promise.all([
      db.collection("users").countDocuments({ role: "customer", accountStatus: "active", isDummy: false }),
      db.collection("users").countDocuments({ role: "host", accountStatus: "active", isDummy: false }),
      db.collection("users").countDocuments({ role: { $in: ["customer", "host"] }, isDummy: false, createdAt: { $gte: since, $lte: now } }),
    ]) : null,
    openReports,
  ]);
  if (counts) {
    const [customers, hosts, recent] = counts;
    metrics.push({ label: "Active customers", value: customers }, { label: "Active hosts", value: hosts },
      { label: "New accounts in the last 7 days", value: recent });
  }
  if (reports !== null) metrics.push({ label: "Open reports", value: reports });
  return metrics;
}

const contentInput = z.strictObject({
  brandId: z.string().min(1).max(128),
  key: z.string().trim().regex(/^[a-z][a-z0-9_.-]{0,79}$/),
  locale: z.string().trim().regex(/^[a-z]{2,3}(?:-[A-Z]{2})?$/),
  content: z.string().trim().min(1).max(10000),
  published: z.boolean(),
  reason: z.string().trim().min(5).max(500),
});

type Content = Omit<z.infer<typeof contentInput>, "reason"> & { id: string; createdAt: Date; updatedAt?: Date };

export async function listAdminContent(db: Db, brandId?: string) {
  const brands = await db.collection<{ id: string; name: string }>("brands")
    .find({ enabled: true }, { projection: { _id: 0, id: 1, name: 1 } }).sort({ name: 1, id: 1 }).toArray();
  const selected = brands.find(({ id }) => id === brandId) ?? brands[0];
  const entries = selected ? await db.collection<Content>("cms_content")
    .find({ brandId: selected.id }, { projection: { _id: 0, id: 1, key: 1, locale: 1, published: 1, content: 1 } })
    .sort({ key: 1, locale: 1 }).limit(51).toArray() : [];
  return { brands, selected, entries: entries.slice(0, 50), truncated: entries.length > 50 };
}

export async function saveAdminContent(db: Db, adminId: string, input: unknown) {
  const parsed = contentInput.safeParse(input);
  if (!parsed.success) throw new HttpError(400, "INVALID_CONTENT", "Check the content fields and change reason");
  const { brandId, key, locale, content, published, reason } = parsed.data;
  await db.client.withSession((session) => session.withTransaction(async () => {
    if (!await db.collection("brands").findOne({ id: brandId, enabled: true }, { session })) {
      throw new HttpError(404, "CONTENT_BRAND_UNAVAILABLE", "Select an enabled brand");
    }
    const now = new Date();
    const row = await db.collection<Content>("cms_content").findOneAndUpdate(
      { brandId, key, locale },
      { $set: { content, published, updatedAt: now }, $setOnInsert: { id: randomUUID(), createdAt: now } },
      { session, upsert: true, returnDocument: "after" },
    );
    if (!row) throw new HttpError(503, "CONTENT_UNAVAILABLE", "Could not save content");
    await recordAuditEvent(db, session, {
      actorId: adminId, action: "cms_content_saved", targetType: "cms_content", targetId: row.id,
      createdAt: now, metadata: { brandId, key, locale, published, reason },
    });
  }));
}

export const maxAuditExportRows = 1000;

function csvField(value: string) {
  const safe = /^[\s\uFEFF]*[=+\-@\t\r\n]/.test(value) ? "'" + value : value;
  return '"' + safe.replaceAll('"', '""') + '"';
}

export async function exportAuditCsv(db: Db, adminId: string, reason: string) {
  const note = reason.trim();
  if (note.length < 5 || note.length > 500) throw new HttpError(400, "EXPORT_REASON_REQUIRED", "Enter a reason for this export");
  return db.client.withSession((session) => session.withTransaction(async () => {
    const rows = await db.collection<{ actorId: string; action: string; targetType: string; targetId: string; createdAt: Date }>("audit_events")
      .find({}, { session, projection: { _id: 0, actorId: 1, action: 1, targetType: 1, targetId: 1, createdAt: 1 } })
      .sort({ createdAt: -1, id: -1 }).limit(maxAuditExportRows).toArray();
    await recordAuditEvent(db, session, {
      actorId: adminId, action: "audit_csv_exported", targetType: "audit_log", targetId: "recent",
      createdAt: new Date(), metadata: { rowCount: rows.length, reason: note },
    });
    return [
      "created_at_utc,actor_id,action,target_type,target_id",
      ...rows.map((row) => [row.createdAt.toISOString(), row.actorId, row.action, row.targetType, row.targetId].map(csvField).join(",")),
    ].join("\r\n") + "\r\n";
  }));
}
