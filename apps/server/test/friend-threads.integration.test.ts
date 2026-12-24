import { randomUUID } from "node:crypto";
import { eq, inArray, or } from "drizzle-orm";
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
  friendThreads,
  friendships,
  modelUsageRecords,
  ownerSessions,
  personalAgents,
  policyRules,
  threadMessages,
  threadParticipants,
} from "../src/db/schema.js";
import { createModelGateway } from "../src/model-gateway/model-gateway.js";
import { createDrizzleModelUsageRecorder } from "../src/model-gateway/usage-recorder.js";
import { createCoreService } from "../src/modules/core/core-service.js";
import { createFriendThreadNegotiationProcessor } from "../src/modules/orchestrator/friend-thread-negotiation.js";
import { createTestFirebase } from "./helpers/firebase.js";

/**
 * Friend-thread persistence drill (issue #90, C-023..C-031,
 * FEAT-004/FEAT-005) against PostgreSQL through the Drizzle store:
 * proposal and participants, joining confirmation, negotiated agent
 * messages and usage records, escalation approval requests, add
 * participant reopening, and owner takeover message. Skipped without
 * DATABASE_URL/TEST_DATABASE_URL. Model transport is stubbed only at
 * the AI SDK boundary; no test makes a live model call. Rows carry
 * unique emails and are deleted afterwards.
 */
const databaseUrl =
  process.env["TEST_DATABASE_URL"] ?? process.env["DATABASE_URL"];
const describeIntegration = databaseUrl ? describe : describe.skip;

const CONFIRMED_JSON = JSON.stringify({
  negotiationStatus: "confirmed",
  messages: ["Saturday afternoon works for me."],
  actionCategory: "scheduling",
  actionType: "calendar",
  actionSummary: "Dinner on Saturday afternoon",
});

interface SignInResult {
  accessToken: string;
  account: { id: string };
}

function body<T>(response: { json(): unknown }): T {
  return response.json() as T;
}

describeIntegration("friend threads (Postgres, C-023..C-031)", () => {
  let database: Database;
  let app: ReturnType<typeof buildApp>;
  let firebase: ReturnType<typeof createTestFirebase>;
  const suffix = randomUUID().slice(0, 8);
  const accountIds: string[] = [];

  beforeAll(async () => {
    database = createDatabase(databaseUrl as string);
    await runMigrations(database);
    firebase = createTestFirebase();
    const store = createDrizzleCoreStore(database);
    let sequence = 0;
    const createId = () => `gate3-${suffix}-${++sequence}`;
    let tick = Date.parse("2026-12-20T10:00:00.000Z");
    const now = () => new Date((tick += 1000));
    const gateway = createModelGateway({
      config: { mode: "live", apiKey: "test-key", timeoutMs: 5000 },
      recorder: createDrizzleModelUsageRecorder(database),
      liveCaller: async () => ({
        text: CONFIRMED_JSON,
        finishReason: "stop",
        usage: { inputTokens: 20, outputTokens: 10 },
      }),
      createId,
      now,
    });
    const negotiation = createFriendThreadNegotiationProcessor({
      store,
      gateway,
      telemetryLogger: { info: () => undefined },
      createId,
      now,
      logger: createLogger("silent"),
    });
    const core = createCoreService({
      store,
      providerVerifier: firebase.verifier,
      logger: createLogger("silent"),
      createId,
      now,
      submitFriendThreadNegotiation: async (job) => {
        await negotiation.processFriendThreadNegotiation(job);
      },
    });
    app = buildApp({ logger: createLogger("silent"), core });
  });

  afterAll(async () => {
    await app?.close();
    if (database && accountIds.length > 0) {
      const ids = [...new Set(accountIds)];
      const db = database.db;
      const threadRows = await db
        .select({ id: friendThreads.id })
        .from(friendThreads)
        .innerJoin(
          threadParticipants,
          eq(threadParticipants.friendThreadId, friendThreads.id),
        )
        .where(inArray(threadParticipants.accountId, ids));
      const threadIds = [...new Set(threadRows.map((row) => row.id))];
      await db
        .delete(modelUsageRecords)
        .where(
          or(
            inArray(modelUsageRecords.accountId, ids),
            threadIds.length > 0
              ? inArray(modelUsageRecords.friendThreadId, threadIds)
              : undefined,
          ),
        );
      await db
        .delete(actionLogEntries)
        .where(
          or(
            inArray(actionLogEntries.accountId, ids),
            threadIds.length > 0
              ? inArray(actionLogEntries.friendThreadId, threadIds)
              : undefined,
          ),
        );
      await db
        .delete(approvalRequests)
        .where(
          or(
            inArray(approvalRequests.accountId, ids),
            threadIds.length > 0
              ? inArray(approvalRequests.friendThreadId, threadIds)
              : undefined,
          ),
        );
      if (threadIds.length > 0) {
        await db
          .delete(threadMessages)
          .where(inArray(threadMessages.friendThreadId, threadIds));
        await db
          .delete(threadParticipants)
          .where(inArray(threadParticipants.friendThreadId, threadIds));
      }
      await db
        .delete(ownerSessions)
        .where(inArray(ownerSessions.accountId, ids));
      await db.delete(policyRules).where(inArray(policyRules.accountId, ids));
      await db
        .delete(friendships)
        .where(
          or(
            inArray(friendships.accountAId, ids),
            inArray(friendships.accountBId, ids),
          ),
        );
      await db.delete(authSessions).where(inArray(authSessions.accountId, ids));
      await db
        .delete(personalAgents)
        .where(inArray(personalAgents.accountId, ids));
      await db.delete(accounts).where(inArray(accounts.id, ids));
    }
    await database?.close();
  });

  async function signIn(email: string, name: string): Promise<SignInResult> {
    const response = await app.inject({
      method: "POST",
      url: "/auth/sign-in",
      payload: {
        email,
        providerAccessToken: firebase.tokenFor(email, { name }),
      },
    });
    expect(response.statusCode).toBe(200);
    const result = body<SignInResult>(response);
    accountIds.push(result.account.id);
    return result;
  }

  function auth(token: string) {
    return { authorization: `Bearer ${token}` };
  }

  async function befriend(inviter: SignInResult, email: string, invitee: SignInResult) {
    const invited = await app.inject({
      method: "POST",
      url: "/friendships",
      headers: auth(inviter.accessToken),
      payload: { email },
    });
    expect(invited.statusCode).toBe(201);
    const friendship = body<{ id: string }>(invited);
    const accepted = await app.inject({
      method: "POST",
      url: `/friendships/${friendship.id}/consent-response`,
      headers: auth(invitee.accessToken),
      payload: { consentStatus: "consented" },
    });
    expect(accepted.statusCode).toBe(200);
  }

  async function allow(actor: SignInResult, category: string) {
    const response = await app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(actor.accessToken),
      payload: { actionCategory: category, scopeType: "allFriends", effect: "allow" },
    });
    expect(response.statusCode).toBe(201);
  }

  it("persists threads, joins, negotiation messages, approvals, add participant, and takeover", async () => {
    const mayaEmail = `gate3-maya-${suffix}@example.com`;
    const jonasEmail = `gate3-jonas-${suffix}@example.com`;
    const elenaEmail = `gate3-elena-${suffix}@example.com`;
    const maya = await signIn(mayaEmail, "Maya");
    const jonas = await signIn(jonasEmail, "Jonas");
    const elena = await signIn(elenaEmail, "Elena");
    await befriend(maya, jonasEmail, jonas);
    await befriend(maya, elenaEmail, elena);
    await allow(maya, "messaging");
    await allow(maya, "scheduling");
    await allow(jonas, "messaging");
    await allow(jonas, "scheduling");

    const sessionRes = await app.inject({
      method: "POST",
      url: "/owner-sessions",
      headers: auth(maya.accessToken),
    });
    expect(sessionRes.statusCode).toBe(201);
    const session = body<{ id: string }>(sessionRes);

    const proposed = await app.inject({
      method: "POST",
      url: "/friend-threads",
      headers: auth(maya.accessToken),
      payload: {
        ownerSessionId: session.id,
        purpose: "Dinner on Saturday",
        participantAccountIds: [jonas.account.id],
      },
    });
    expect(proposed.statusCode).toBe(201);
    const thread = body<{ id: string; status: string; negotiationStatus: string }>(
      proposed,
    );
    expect(thread).toMatchObject({ status: "pending", negotiationStatus: "proposed" });

    // Confirm joining persists and triggers the queued negotiation step
    // through the real Drizzle store and usage recorder.
    const joined = await app.inject({
      method: "POST",
      url: `/friend-threads/${thread.id}/joining-decision`,
      headers: auth(jonas.accessToken),
      payload: { joiningStatus: "confirmed" },
    });
    expect(joined.statusCode).toBe(200);
    expect(body<{ joiningStatus: string }>(joined).joiningStatus).toBe("confirmed");

    const fetched = await app.inject({
      method: "GET",
      url: `/friend-threads/${thread.id}`,
      headers: auth(maya.accessToken),
    });
    expect(fetched.statusCode).toBe(200);
    expect(body<{ status: string; negotiationStatus: string }>(fetched)).toMatchObject({
      status: "active",
      negotiationStatus: "confirmed",
    });

    const messagesRes = await app.inject({
      method: "GET",
      url: `/friend-threads/${thread.id}/messages`,
      headers: auth(jonas.accessToken),
    });
    expect(messagesRes.statusCode).toBe(200);
    const messages = body<{ senderKind: string; body: string }[]>(messagesRes);
    expect(messages).toHaveLength(2);
    expect(messages.every((m) => m.senderKind === "personalAgent")).toBe(true);
    expect(messages.every((m) => m.body.includes("personal agent (AI)"))).toBe(true);

    const usageRows = await database.db
      .select()
      .from(modelUsageRecords)
      .where(eq(modelUsageRecords.friendThreadId, thread.id));
    expect(usageRows).toHaveLength(2);
    expect(
      usageRows.every(
        (row) =>
          row.featureId === "FEAT-005" &&
          row.modelVersion === "muse-ember-1.1" &&
          row.provider === "opencode-go",
      ),
    ).toBe(true);

    const auditRows = await database.db
      .select()
      .from(actionLogEntries)
      .where(eq(actionLogEntries.friendThreadId, thread.id));
    expect(auditRows.length).toBeGreaterThanOrEqual(4);

    // Escalation on a policy-gated scheduling plan records an
    // ApprovalRequest originating from the thread (FEAT-007).
    const approvalRule = await app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(jonas.accessToken),
      payload: {
        actionCategory: "scheduling",
        scopeType: "friend",
        scopeAccountId: maya.account.id,
        effect: "approvalRequired",
      },
    });
    expect(approvalRule.statusCode).toBe(201);
    const secondProposed = await app.inject({
      method: "POST",
      url: "/friend-threads",
      headers: auth(maya.accessToken),
      payload: {
        ownerSessionId: session.id,
        purpose: "Plan Sunday brunch",
        participantAccountIds: [jonas.account.id],
      },
    });
    const secondThread = body<{ id: string }>(secondProposed);
    const secondJoined = await app.inject({
      method: "POST",
      url: `/friend-threads/${secondThread.id}/joining-decision`,
      headers: auth(jonas.accessToken),
      payload: { joiningStatus: "confirmed" },
    });
    expect(secondJoined.statusCode).toBe(200);
    const escalated = body<{ negotiationStatus: string }>(
      await app.inject({
        method: "GET",
        url: `/friend-threads/${secondThread.id}`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(escalated.negotiationStatus).toBe("needsApproval");
    const approvalRows = await database.db
      .select()
      .from(approvalRequests)
      .where(eq(approvalRequests.friendThreadId, secondThread.id));
    expect(approvalRows.length).toBeGreaterThanOrEqual(1);
    expect(approvalRows.every((row) => row.status === "pending")).toBe(true);

    // Add participant on the confirmed thread reopens it to proposed;
    // takeover and owner message persist through owner-scoped writes.
    const added = await app.inject({
      method: "POST",
      url: `/friend-threads/${thread.id}/participants`,
      headers: auth(maya.accessToken),
      payload: { accountId: elena.account.id },
    });
    expect(added.statusCode).toBe(201);
    const reopened = body<{ negotiationStatus: string }>(
      await app.inject({
        method: "GET",
        url: `/friend-threads/${thread.id}`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(reopened.negotiationStatus).toBe("proposed");

    const takeover = await app.inject({
      method: "PATCH",
      url: `/friend-threads/${thread.id}/participants/me/control-mode`,
      headers: auth(maya.accessToken),
      payload: { controlMode: "ownerTakeover" },
    });
    expect(takeover.statusCode).toBe(200);
    const ownerMessage = await app.inject({
      method: "POST",
      url: `/friend-threads/${thread.id}/messages`,
      headers: auth(maya.accessToken),
      payload: { body: "Let's switch to Sunday." },
    });
    expect(ownerMessage.statusCode).toBe(201);
    expect(body<{ senderKind: string }>(ownerMessage).senderKind).toBe("owner");
  });
});
