import { describe, expect, it } from "vitest";
import type { Database } from "../db/client.js";
import type { ModelUsageRecord } from "./model-gateway.js";
import { createDrizzleModelUsageRecorder } from "./usage-recorder.js";

const RECORD: ModelUsageRecord = {
  id: "usage-1",
  featureId: "FEAT-005",
  accountId: "account-1",
  personalAgentId: "agent-1",
  friendThreadId: "thread-1",
  provider: "opencode-go",
  modelVersion: "muse-ember-1.1",
  inputTokens: 1200,
  outputTokens: 300,
  costMinor: 1,
  costCurrency: "USD",
  createdAt: "2026-12-20T00:00:00.000Z",
};

describe("createDrizzleModelUsageRecorder", () => {
  it("inserts the record with createdAt converted to a timestamp", async () => {
    const inserted: unknown[] = [];
    const database = {
      db: {
        insert: () => ({
          values: async (value: unknown): Promise<void> => {
            inserted.push(value);
          },
        }),
      },
    } as unknown as Database;

    await createDrizzleModelUsageRecorder(database).recordUsage(RECORD);

    expect(inserted).toEqual([
      { ...RECORD, createdAt: new Date("2026-12-20T00:00:00.000Z") },
    ]);
  });
});
