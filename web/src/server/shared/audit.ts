import { randomUUID } from "node:crypto";
import type { ClientSession, Db } from "mongodb";

type AuditEvent = {
  actorId: string;
  action: string;
  targetType: string;
  targetId: string;
  metadata?: Record<string, unknown>;
  createdAt: Date;
};

export async function recordAuditEvent(db: Db, session: ClientSession, event: AuditEvent) {
  await db.collection("audit_events").insertOne({ id: randomUUID(), ...event }, { session });
}
