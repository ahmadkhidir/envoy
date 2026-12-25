import { randomUUID } from "node:crypto";
import { inArray } from "drizzle-orm";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { buildApp } from "../src/server.js";
import { createLogger } from "../src/shared/logger.js";
import { createDatabase, type Database } from "../src/db/client.js";
import { createDrizzleCoreStore } from "../src/db/core-repository.js";
import { runMigrations } from "../src/db/migrate.js";
import {
  accounts,
  actionLogEntries,
  approvalRequests,
  authSessions,
  confirmedMemories,
  ownerSessions,
  personalAgents,
  policyRules,
  responseDesigns,
  sessionMessages,
} from "../src/db/schema.js";
import {
  createModelGateway,
  type ModelUsageRecord,
} from "../src/model-gateway/model-gateway.js";
import { createCoreService } from "../src/modules/core/core-service.js";
import { createSessionTurnProcessor } from "../src/modules/orchestrator/session-turn.js";
import { createRetrieval } from "../src/modules/retrieval/retrieval.js";
import { createTestFirebase } from "./helpers/firebase.js";

/**
 * Phase 2 gate persistence drill (issue #48, FEAT-003/006/007/010):
 * the owner-control surface end to end against PostgreSQL through
 * the Drizzle store — session create + queued turn persisted,
 * policy rule, confirmed memory create/correct/delete, approval
 * request create + decision — proving the Phase 2 tables and the
 * repository methods behind C-017..C-043 land in the Relational
 * Store, not only in the in-memory double. Skipped without
 * DATABASE_URL/TEST_DATABASE_URL (same gate as core.integration).
 * Rows carry unique emails and are deleted afterwards.
 */
const databaseUrl =
  process.env["TEST_DATABASE_URL"] ?? process.env["DATABASE_URL"];
const describeIntegration = databaseUrl ? describe : describe.skip;

interface SignInResult {
  accessToken: string;
  account: { id: string };
}

describeIntegration("phase 2 gate (Postgres)", () => {
  let database: Database;
  let app: ReturnType<typeof buildApp>;
  let firebase: ReturnType<typeof createTestFirebase>;
  const suffix = randomUUID().slice(0, 8);
  const mayaEmail = `gate2-maya-${suffix}@example.com`;
  const accountIds: string[] = [];

  beforeAll(async () => {
    database = createDatabase(databaseUrl as string);
    await runMigrations(database);
    firebase = createTestFirebase();
    const store = createDrizzleCoreStore(database);
    let sequence = 0;
    const createId = () => `gate2-${suffix}-${++sequence}`;
    const usage: ModelUsageRecord[] = [];
    const gateway = createModelGateway({
      config: { mode: "live", apiKey: "test-key", timeoutMs: 5000 },
      recorder: {
        recordUsage: async (record) => {
          usage.push(record);
        },
      },
      liveCaller: async () => ({
        text: "Persisted answer from your personal agent.",
        finishReason: "stop",
        usage: { inputTokens: 10, outputTokens: 5 },
      }),
      createId,
    });
    const processor = createSessionTurnProcessor({
      store,
      retrieval: createRetrieval(store),
      gateway,
      telemetryLogger: { info: () => undefined },
      createId,
    });
    const core = createCoreService({
      store,
      providerVerifier: firebase.verifier,
      logger: createLogger("silent"),
      createId,
      submitSessionTurn: async (job) => {
        await processor.processOwnerSessionTurn(job);
      },
    });
    app = buildApp({ logger: createLogger("silent"), core });
  });

  afterAll(async () => {
    await app?.close();
    if (database && accountIds.length > 0) {
      const ids = [...new Set(accountIds)];
      const db = database.db;
      await db
        .delete(actionLogEntries)
        .where(inArray(actionLogEntries.accountId, ids));
      await db
        .delete(approvalRequests)
        .where(inArray(approvalRequests.accountId, ids));
      await db
        .delete(confirmedMemories)
        .where(inArray(confirmedMemories.accountId, ids));
      await db
        .delete(sessionMessages)
        .where(inArray(sessionMessages.senderAccountId, ids));
      await db
        .delete(ownerSessions)
        .where(inArray(ownerSessions.accountId, ids));
      await db
        .delete(policyRules)
        .where(inArray(policyRules.accountId, ids));
      await db
        .delete(responseDesigns)
        .where(inArray(responseDesigns.accountId, ids));
      await db.delete(authSessions).where(inArray(authSessions.accountId, ids));
      await db
        .delete(personalAgents)
        .where(inArray(personalAgents.accountId, ids));
      await db.delete(accounts).where(inArray(accounts.id, ids));
    }
    await database?.close();
  });

  it("owner sessions, policy, memory, and approvals persist through the Drizzle store", async () => {
    const signIn = await app.inject({
      method: "POST",
      url: "/auth/sign-in",
      payload: {
        email: mayaEmail,
        providerAccessToken: firebase.tokenFor(mayaEmail, { name: "Maya" }),
      },
    });
    expect(signIn.statusCode).toBe(200);
    const maya = signIn.json() as SignInResult;
    accountIds.push(maya.account.id);
    const auth = { authorization: `Bearer ${maya.accessToken}` };

    const sessionRes = await app.inject({
      method: "POST",
      url: "/owner-sessions",
      headers: auth,
    });
    expect(sessionRes.statusCode).toBe(201);
    const session = sessionRes.json() as { id: string };

    // Confirmed memory correction is what a later turn's context carries.
    const memoryRes = await app.inject({
      method: "POST",
      url: "/confirmed-memory",
      headers: auth,
      payload: {
        label: "Allergy",
        detailText: "peanut allergy",
        sourceOwnerSessionId: session.id,
      },
    });
    expect(memoryRes.statusCode).toBe(201);
    const memory = memoryRes.json() as { id: string };
    const corrected = await app.inject({
      method: "PATCH",
      url: `/confirmed-memory/${memory.id}`,
      headers: auth,
      payload: { detailText: "severe peanut allergy" },
    });
    expect(corrected.statusCode).toBe(200);

    const sent = await app.inject({
      method: "POST",
      url: `/owner-sessions/${session.id}/messages`,
      headers: auth,
      payload: { body: "anything I should avoid eating?" },
    });
    expect(sent.statusCode).toBe(202);
    const listed = await app.inject({
      method: "GET",
      url: `/owner-sessions/${session.id}/messages`,
      headers: auth,
    });
    const messages = listed.json() as { senderKind: string; body: string }[];
    expect(messages.map((m) => m.senderKind)).toEqual([
      "owner",
      "personalAgent",
    ]);

    // Search boundary against the persisted rows.
    const probe = await app.inject({
      method: "GET",
      url: `/owner-sessions/${session.id}/search?query=peanut`,
      headers: auth,
    });
    expect(probe.statusCode).toBe(200);

    const rule = await app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth,
      payload: {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "approvalRequired",
      },
    });
    expect(rule.statusCode).toBe(201);

    await app.inject({
      method: "POST",
      url: `/owner-sessions/${session.id}/messages`,
      headers: auth,
      payload: { body: "buy a birthday gift" },
    });
    const approvalsRes = await app.inject({
      method: "GET",
      url: "/approval-requests?status=pending",
      headers: auth,
    });
    const approvals = approvalsRes.json() as {
      id: string;
      requesterDisplayName?: string;
      approvalReason?: string;
    }[];
    expect(approvals).toHaveLength(1);
    expect(approvals[0]).toMatchObject({ requesterDisplayName: "Maya" });
    expect(approvals[0]).not.toHaveProperty("approvalReason");
    const decided = await app.inject({
      method: "POST",
      url: `/approval-requests/${approvals[0]?.id}/decision`,
      headers: auth,
      payload: { status: "denied" },
    });
    expect(decided.statusCode).toBe(200);
    expect(decided.json()).toMatchObject({ requesterDisplayName: "Maya" });

    const limited = await app.inject({
      method: "PATCH",
      url: "/me",
      headers: auth,
      payload: { spendLimitMinor: 1000, spendCurrency: "USD" },
    });
    expect(limited.statusCode).toBe(200);
    const overLimitSent = await app.inject({
      method: "POST",
      url: `/owner-sessions/${session.id}/messages`,
      headers: auth,
      payload: { body: "buy a bike for $500" },
    });
    expect(overLimitSent.statusCode).toBe(202);
    const pendingRes = await app.inject({
      method: "GET",
      url: "/approval-requests?status=pending",
      headers: auth,
    });
    const pendingApprovals = pendingRes.json() as {
      id: string;
      requesterDisplayName?: string;
      approvalReason?: string;
    }[];
    expect(pendingApprovals).toHaveLength(1);
    expect(pendingApprovals[0]).toMatchObject({
      requesterDisplayName: "Maya",
      approvalReason: "overSpendLimit",
    });

    // Persisted rows are really in Postgres, not only in projections.
    const db = database.db;
    const memoryRows = await db
      .select()
      .from(confirmedMemories)
      .where(inArray(confirmedMemories.accountId, [maya.account.id]));
    expect(memoryRows).toHaveLength(1);
    expect(memoryRows[0]?.detailText).toBe("severe peanut allergy");
    const approvalRows = await db
      .select()
      .from(approvalRequests)
      .where(inArray(approvalRequests.accountId, [maya.account.id]));
    const deniedRow = approvalRows.find(
      (row) => row.id === approvals[0]?.id,
    );
    expect(deniedRow?.status).toBe("denied");
    expect(deniedRow?.approvalReason).toBeNull();
    const overLimitRow = approvalRows.find(
      (row) => row.id === pendingApprovals[0]?.id,
    );
    expect(overLimitRow?.approvalReason).toBe("overSpendLimit");
    const sessionRows = await db
      .select()
      .from(sessionMessages)
      .where(inArray(sessionMessages.senderAccountId, [maya.account.id]));
    expect(sessionRows.length).toBeGreaterThanOrEqual(3);
  });
});
