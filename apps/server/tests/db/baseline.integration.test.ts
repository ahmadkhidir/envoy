import { sql } from "drizzle-orm";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createDatabase, type Database } from "../../src/db/client.js";
import { runMigrations } from "../../src/db/migrate.js";
import { createLogger } from "../../src/shared/logger.js";
import {
  enqueuePing,
  registerPingHandler,
  startPingBoss,
  stopPingBoss,
  waitForPingCompletion,
  type PingJobData,
} from "../../src/shared/queue.js";
import type { PgBoss } from "pg-boss";

/**
 * Phase 0 baseline integration: requires a reachable PostgreSQL (docker
 * compose). Skipped when neither DATABASE_URL nor TEST_DATABASE_URL is set
 * so the offline unit suite stays green; the Phase 0 gate runs it against
 * the compose database.
 */
const databaseUrl =
  process.env["TEST_DATABASE_URL"] ?? process.env["DATABASE_URL"];
const describeIntegration = databaseUrl ? describe : describe.skip;

const EXPECTED_TABLES = [
  "accounts",
  "auth_sessions",
  "personal_agents",
  "friendships",
  "friend_groups",
  "friend_group_members",
  "owner_sessions",
  "session_messages",
  "friend_threads",
  "thread_participants",
  "thread_messages",
  "policy_rules",
  "response_designs",
  "approval_requests",
  "connected_accounts",
  "connected_actions",
  "action_log_entries",
  "confirmed_memories",
  "safety_reports",
  "model_usage_records",
];

describeIntegration("server baseline (Postgres)", () => {
  let database: Database;
  let boss: PgBoss;

  beforeAll(async () => {
    database = createDatabase(databaseUrl as string);
  });

  afterAll(async () => {
    if (boss) await stopPingBoss(boss);
    await database?.close();
  });

  it("creates all 19 entity tables plus auth_sessions and migration reruns idempotently", async () => {
    await runMigrations(database);
    // Second run must be a no-op, not an error or duplicate-object failure.
    await runMigrations(database);

    const result = await database.db.execute<{ table_name: string }>(sql`
      select table_name
      from information_schema.tables
      where table_schema = 'public' and table_type = 'BASE TABLE'
      order by table_name
    `);
    const tables = result.rows.map((row) => row.table_name);
    expect(tables).toEqual([...EXPECTED_TABLES].sort());
  });

  it("keeps entity columns from .contracts/schemas/ (Account spot check)", async () => {
    const result = await database.db.execute<{ column_name: string }>(sql`
      select column_name
      from information_schema.columns
      where table_schema = 'public' and table_name = 'accounts'
      order by ordinal_position
    `);
    expect(result.rows.map((row) => row.column_name)).toEqual([
      "id",
      "external_subject_id",
      "email",
      "display_name",
      "status",
      "locale",
      "spend_limit_minor",
      "spend_currency",
      "created_at",
      "updated_at",
    ]);
  });

  it("enqueues a ping job and a worker completes it through pg-boss", async () => {
    const logger = createLogger("silent");
    boss = await startPingBoss(databaseUrl as string);

    let resolvePing: (data: PingJobData) => void = () => undefined;
    const pingHandled = new Promise<PingJobData>((resolve) => {
      resolvePing = resolve;
    });
    await registerPingHandler(boss, logger, (data) => resolvePing(data));

    const { jobId, pingId } = await enqueuePing(boss, logger);
    const handled = await pingHandled;
    expect(handled.pingId).toBe(pingId);

    const output = await waitForPingCompletion(boss, jobId);
    expect(output).toBeTruthy();
  });
});
