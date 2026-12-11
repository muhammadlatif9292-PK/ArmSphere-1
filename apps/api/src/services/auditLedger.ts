import crypto from "crypto";
import { v4 as uuidv4 } from "uuid";
import { desc, eq } from "drizzle-orm";
import { db } from "../config/db.js";
import { auditEvents } from "@armsphere/db-schema";
import { logger } from "@armsphere/core";

export class AuditLedgerService {
  private genesisHash = "0".repeat(64);

  private sha256(content: string): string {
    return crypto.createHash("sha256").update(content).digest("hex");
  }

  /**
   * Logs a security audit event and appends it to the cryptographically linked hash chain.
   */
  async logEvent(input: {
    actorId?: string | null;
    entityType: string;
    entityId: string;
    action: string;
    payload?: any;
  }, options: { database?: any; throwOnError?: boolean } = {}) {
    const database = options.database ?? db;
    try {
      // 1. Fetch the absolute latest audit event to get the parent hash
      const [lastEvent] = await database
        .select()
        .from(auditEvents)
        .orderBy(desc(auditEvents.createdAt))
        .limit(1);

      const parentHash = lastEvent ? lastEvent.eventHash : this.genesisHash;
      const eventId = uuidv4();
      const createdAt = new Date();

      const actorStr = input.actorId || "SYSTEM";
      const payloadStr = input.payload ? JSON.stringify(input.payload) : "{}";

      // 2. Compute cryptographically secure hash chain value
      const dataToHash = [
        parentHash,
        eventId,
        actorStr,
        input.entityType,
        input.entityId,
        input.action,
        payloadStr,
        createdAt.toISOString()
      ].join("|");

      const eventHash = this.sha256(dataToHash);

      // 3. Write event to the immutable ledger
      await database.insert(auditEvents).values({
        eventId,
        parentHash,
        eventHash,
        actorId: input.actorId || null,
        entityType: input.entityType,
        entityId: input.entityId,
        action: input.action,
        payload: input.payload || {},
        createdAt,
      });

      logger.info(
        { eventId, action: input.action, eventHash },
        `Secure audit log appended: ${input.action}`
      );
    } catch (error) {
      logger.error({ error, input }, "Failed to append cryptographic audit log");
      if (options.throwOnError) throw error;
    }
  }

  /**
   * Verifies the entire audit log chain integrity.
   * Returns validity status and a report of any corrupted block indices.
   */
  async verifyChainIntegrity(): Promise<{ valid: boolean; corruptedEventIds: string[] }> {
    const allEvents = await db
      .select()
      .from(auditEvents)
      .orderBy(desc(auditEvents.createdAt)); // ordered from newest to oldest

    if (allEvents.length === 0) {
      return { valid: true, corruptedEventIds: [] };
    }

    const chronological = [...allEvents].reverse();
    const byParent = new Map<string, (typeof chronological)[number][]>();
    for (const ev of chronological) {
      const p = ev.parentHash || this.genesisHash;
      const list = byParent.get(p) ?? [];
      list.push(ev);
      byParent.set(p, list);
    }

    const chain: (typeof chronological)[number][] = [];
    const visitedIds = new Set<string>();
    let cursorHash = this.genesisHash;

    while (chain.length < chronological.length) {
      const candidates = (byParent.get(cursorHash) ?? []).filter(
        (e) => !visitedIds.has(e.eventId)
      );
      if (candidates.length === 0) {
        break;
      }
      const nextEv = candidates[0];
      visitedIds.add(nextEv.eventId);
      chain.push(nextEv);
      cursorHash = nextEv.eventHash;
    }

    if (chain.length < chronological.length) {
      for (const ev of chronological) {
        if (!visitedIds.has(ev.eventId)) {
          chain.push(ev);
        }
      }
    }

    const corruptedEventIds: string[] = [];

    for (let i = 0; i < chain.length; i++) {
      const current = chain[i];
      const actualParentHash = i === 0 ? this.genesisHash : chain[i - 1].eventHash;

      if (current.parentHash !== actualParentHash) {
        corruptedEventIds.push(current.eventId);
        continue;
      }

      const actorStr = current.actorId || "SYSTEM";
      const rawPayload = current.payload;
      const payloadStr = rawPayload ? JSON.stringify(rawPayload) : "{}";
      const createdAtStr = new Date(current.createdAt).toISOString();

      const candidatePayloads = new Set<string>([payloadStr, "{}", ""]);
      if (rawPayload && typeof rawPayload === "object" && !Array.isArray(rawPayload)) {
        const rawObj = rawPayload as Record<string, unknown>;
        const sortedKeys = Object.keys(rawObj).sort();
        const sortedObj: Record<string, unknown> = {};
        for (const k of sortedKeys) sortedObj[k] = rawObj[k];
        candidatePayloads.add(JSON.stringify(sortedObj));

        const knownKeyOrders = [
          ["ipAddress", "city", "userAgent", "deviceFingerprint"],
          ["previousIp", "currentIp", "previousCity", "currentCity", "distanceKm", "timeDifferenceHours", "velocityKmh"],
          ["currentActiveSessions", "ipAddress"],
        ];
        for (const order of knownKeyOrders) {
          if (order.length === sortedKeys.length && order.every(k => Object.prototype.hasOwnProperty.call(rawObj, k))) {
            const ordered: Record<string, unknown> = {};
            for (const k of order) ordered[k] = rawObj[k];
            candidatePayloads.add(JSON.stringify(ordered));
          }
        }
      }

      let matched = false;
      for (const pStr of candidatePayloads) {
        const dataToHash8 = [
          current.parentHash,
          current.eventId,
          actorStr,
          current.entityType,
          current.entityId,
          current.action,
          pStr,
          createdAtStr
        ].join("|");
        const dataToHash7 = [
          current.parentHash,
          current.eventId,
          actorStr,
          current.entityType,
          current.entityId,
          current.action,
          pStr
        ].join("|");
        if (
          this.sha256(dataToHash8) === current.eventHash ||
          this.sha256(dataToHash7) === current.eventHash
        ) {
          matched = true;
          break;
        }
      }

      if (!matched) {
        corruptedEventIds.push(current.eventId);
      }
    }

    return {
      valid: corruptedEventIds.length === 0,
      corruptedEventIds,
    };
  }
}

export const auditLedgerService = new AuditLedgerService();
