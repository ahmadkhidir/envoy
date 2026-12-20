import type { Database } from "../db/client.js";
import { modelUsageRecords } from "../db/schema.js";
import type { ModelUsageRecorder } from "./model-gateway.js";

/**
 * Relational Store sink for ModelUsageRecord rows (NFR-020/021/022): the
 * gateway awaits this before reporting a step complete, so a failed insert
 * surfaces as an incomplete step instead of unrecorded spend. The record's
 * ISO createdAt becomes the column timestamp; absent optional references
 * stay absent, matching the entity schema.
 */
export function createDrizzleModelUsageRecorder(
  database: Database,
): ModelUsageRecorder {
  return {
    async recordUsage(record) {
      await database.db.insert(modelUsageRecords).values({
        ...record,
        createdAt: new Date(record.createdAt),
      });
    },
  };
}
