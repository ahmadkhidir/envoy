import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { buildApp } from "../../server.js";
import { createLogger } from "../../shared/logger.js";
import {
  createModelGateway,
  type LiveModelCaller,
  type ModelUsageRecord,
} from "../../model-gateway/model-gateway.js";
import {
  createTestFirebase,
  type TestFirebaseHarness,
} from "../../../test/helpers/firebase.js";
import {
  createFriendThreadNegotiationProcessor,
  type FriendThreadNegotiationJob,
} from "../orchestrator/friend-thread-negotiation.js";
import { createCoreService } from "./core-service.js";
import { InMemoryCoreStore } from "./in-memory-repository.js";
import type {
  ApprovalRequestProjection,
  FriendThreadProjection,
  ThreadMessageProjection,
  ThreadParticipantProjection,
} from "./projections.js";

/**
 * Friend-thread surface (C-023..C-031, FEAT-004, FEAT-005) over the
 * in-memory store with locally signed Firebase tokens. The queued
 * negotiation step runs the real orchestrator processor in-process
 * (the pg-boss boundary) with the model transport stubbed only at the
 * AI SDK boundary (`liveCaller`). No live provider or database is
 * touched.
 */

interface SignInResult {
  accessToken: string;
  account: { id: string; email: string; displayName: string; locale: string };
}

function body<T>(response: { json(): unknown }): T {
  return response.json() as T;
}

const CONFIRMED_JSON = JSON.stringify({
  negotiationStatus: "confirmed",
  messages: ["Saturday afternoon works for me."],
  actionCategory: "scheduling",
  actionType: "calendar",
  actionSummary: "Dinner on Saturday afternoon",
});

describe("friend threads (C-023..C-031, FEAT-004/FEAT-005)", () => {
  let store: InMemoryCoreStore;
  let app: ReturnType<typeof buildApp>;
  let firebase: TestFirebaseHarness;
  let telemetry: Record<string, unknown>[];
  let usageRecords: ModelUsageRecord[];
  let modelCalls: { messages: { role: string; content: string }[] }[];
  let liveCallerImpl: LiveModelCaller;
  let negotiationJobs: FriendThreadNegotiationJob[];
  let autoRunNegotiation: boolean;
  let processor: ReturnType<typeof createFriendThreadNegotiationProcessor>;

  async function makeApp() {
    store = new InMemoryCoreStore();
    telemetry = [];
    usageRecords = [];
    modelCalls = [];
    negotiationJobs = [];
    autoRunNegotiation = true;
    firebase = createTestFirebase();
    let sequence = 0;
    const createId = () => `id-${++sequence}`;
    // Monotonic test clock: thread visibility depends on strict
    // createdAt/confirmedAt ordering, so wall-clock milliseconds must not
    // collapse distinct operations into the same instant.
    let tick = Date.parse("2026-12-20T10:00:00.000Z");
    const now = () => new Date((tick += 1000));
    liveCallerImpl = async ({ messages }) => {
      modelCalls.push({ messages });
      return {
        text: CONFIRMED_JSON,
        finishReason: "stop",
        usage: { inputTokens: 20, outputTokens: 10 },
      };
    };
    const gateway = createModelGateway({
      config: { mode: "live", apiKey: "test-key", timeoutMs: 5000 },
      recorder: {
        recordUsage: async (record) => {
          usageRecords.push(record);
        },
      },
      liveCaller: (call) => liveCallerImpl(call),
      createId,
      now,
    });
    processor = createFriendThreadNegotiationProcessor({
      store,
      gateway,
      telemetryLogger: {
        info: (object: Record<string, unknown>) => {
          telemetry.push(object);
        },
      },
      createId,
      now,
      logger: createLogger("silent"),
    });
    const core = createCoreService({
      store,
      providerVerifier: firebase.verifier,
      logger: {
        info: (object: Record<string, unknown>) => {
          telemetry.push(object);
        },
        error: () => undefined,
      },
      createId,
      now,
      submitFriendThreadNegotiation: async (job) => {
        negotiationJobs.push(job);
        if (autoRunNegotiation) {
          await processor.processFriendThreadNegotiation(job);
        }
      },
    });
    app = buildApp({ logger: createLogger("silent"), core });
  }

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
    return body<SignInResult>(response);
  }

  function auth(token: string): Record<string, string> {
    return { authorization: `Bearer ${token}` };
  }

  async function befriend(a: SignInResult, b: SignInResult, bEmail: string) {
    const invited = await app.inject({
      method: "POST",
      url: "/friendships",
      headers: auth(a.accessToken),
      payload: { email: bEmail },
    });
    expect(invited.statusCode).toBe(201);
    const friendship = body<{ id: string }>(invited);
    const accepted = await app.inject({
      method: "POST",
      url: `/friendships/${friendship.id}/consent-response`,
      headers: auth(b.accessToken),
      payload: { consentStatus: "consented" },
    });
    expect(accepted.statusCode).toBe(200);
    return friendship.id;
  }

  async function allow(
    actor: SignInResult,
    categories: string[] = ["messaging", "scheduling"],
  ) {
    for (const actionCategory of categories) {
      const response = await app.inject({
        method: "POST",
        url: "/policy-rules",
        headers: auth(actor.accessToken),
        payload: {
          actionCategory,
          scopeType: "allFriends",
          effect: "allow",
        },
      });
      expect(response.statusCode).toBe(201);
    }
  }

  async function createSession(actor: SignInResult): Promise<string> {
    const response = await app.inject({
      method: "POST",
      url: "/owner-sessions",
      headers: auth(actor.accessToken),
    });
    expect(response.statusCode).toBe(201);
    return body<{ id: string }>(response).id;
  }

  async function propose(
    actor: SignInResult,
    ownerSessionId: string,
    purpose: string,
    participantAccountIds: string[],
  ) {
    return app.inject({
      method: "POST",
      url: "/friend-threads",
      headers: auth(actor.accessToken),
      payload: { ownerSessionId, purpose, participantAccountIds },
    });
  }

  async function confirm(actor: SignInResult, friendThreadId: string) {
    return app.inject({
      method: "POST",
      url: `/friend-threads/${friendThreadId}/joining-decision`,
      headers: auth(actor.accessToken),
      payload: { joiningStatus: "confirmed" },
    });
  }

  async function listMessages(actor: SignInResult, friendThreadId: string) {
    const response = await app.inject({
      method: "GET",
      url: `/friend-threads/${friendThreadId}/messages`,
      headers: auth(actor.accessToken),
    });
    expect(response.statusCode).toBe(200);
    return body<ThreadMessageProjection[]>(response);
  }

  async function setupActiveThread() {
    const maya = await signIn("maya@example.com", "Maya");
    const jonas = await signIn("jonas@example.com", "Jonas");
    await befriend(maya, jonas, "jonas@example.com");
    await allow(maya);
    await allow(jonas);
    const sessionId = await createSession(maya);
    const proposed = await propose(maya, sessionId, "Dinner on Saturday", [
      jonas.account.id,
    ]);
    expect(proposed.statusCode).toBe(201);
    const thread = body<FriendThreadProjection>(proposed);
    return { maya, jonas, sessionId, thread };
  }

  beforeEach(async () => {
    await makeApp();
  });

  afterEach(async () => {
    await app.close();
  });

  describe("C-023 proposal and C-024..C-027 reads", () => {
    it("creates a pending proposal with purpose and participants only; initiating owner is confirmed, invites are invited, no message sent", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      await befriend(maya, jonas, "jonas@example.com");
      const sessionId = await createSession(maya);
      const response = await propose(maya, sessionId, "Plan a Saturday dinner", [
        jonas.account.id,
      ]);
      expect(response.statusCode).toBe(201);
      const thread = body<FriendThreadProjection>(response);
      expect(thread).toMatchObject({
        purpose: "Plan a Saturday dinner",
        status: "pending",
        negotiationStatus: "proposed",
      });
      expect(thread).not.toHaveProperty("firstTopic");
      expect(thread).not.toHaveProperty("topic");
      expect(thread).not.toHaveProperty("messages");

      const participantsRes = await app.inject({
        method: "GET",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(maya.accessToken),
      });
      expect(participantsRes.statusCode).toBe(200);
      const participants = body<ThreadParticipantProjection[]>(participantsRes);
      expect(participants).toHaveLength(2);
      const mayaParticipant = participants.find(
        (p) => p.accountId === maya.account.id,
      );
      const jonasParticipant = participants.find(
        (p) => p.accountId === jonas.account.id,
      );
      expect(mayaParticipant).toMatchObject({
        joiningStatus: "confirmed",
        controlMode: "agentActive",
      });
      expect(mayaParticipant?.confirmedAt).toBeTruthy();
      expect(jonasParticipant).toMatchObject({
        joiningStatus: "invited",
        controlMode: "agentActive",
      });
      expect(jonasParticipant).not.toHaveProperty("confirmedAt");

      // Proposal sends no message.
      expect(await listMessages(maya, thread.id)).toHaveLength(0);
      expect(await listMessages(jonas, thread.id)).toHaveLength(0);

      // Both owners see their own list; an uninvolved account gets 404.
      const elena = await signIn("elena@example.com", "Elena");
      const mayaList = await app.inject({
        method: "GET",
        url: "/friend-threads",
        headers: auth(maya.accessToken),
      });
      expect(body<FriendThreadProjection[]>(mayaList).map((t) => t.id)).toEqual([
        thread.id,
      ]);
      const elenaGet = await app.inject({
        method: "GET",
        url: `/friend-threads/${thread.id}`,
        headers: auth(elena.accessToken),
      });
      expect(elenaGet.statusCode).toBe(404);

      // EVT-006 and initiator EVT-007 (never a message event).
      const events = telemetry
        .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
        .filter((event): event is Record<string, unknown> => event !== undefined);
      expect(
        events.some(
          (event) =>
            event["event_name"] === "friend_thread_proposed" &&
            (event["properties"] as Record<string, unknown>)["friendThreadId"] ===
              thread.id,
        ),
      ).toBe(true);
      expect(
        events.filter(
          (event) =>
            event["event_name"] === "agent_joining_confirmed" &&
            (event["properties"] as Record<string, unknown>)["friendThreadId"] ===
              thread.id,
        ),
      ).toHaveLength(1);
      expect(events.some((event) => event["event_name"] === "agent_message_sent")).toBe(
        false,
      );
      const serialized = JSON.stringify(events);
      expect(serialized).not.toContain("Plan a Saturday dinner");
    });

    it("records EVT-014 with ids only when an agent message lacks the acting-agent header", async () => {
      const { maya, thread } = await setupActiveThread();
      const agent = [...store.personalAgents.values()].find(
        (row) => row.accountId === maya.account.id,
      );
      await store.insertThreadMessage({
        id: "malformed-disclosure-message",
        friendThreadId: thread.id,
        senderKind: "personalAgent",
        senderAccountId: maya.account.id,
        senderPersonalAgentId: agent?.id ?? "missing-agent",
        body: "A plan with no agent header.",
        createdAt: new Date(Date.now() + 5_000),
      });
      const listed = await listMessages(maya, thread.id);
      expect(listed.map((m) => m.id)).toContain("malformed-disclosure-message");
      const events = telemetry
        .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
        .filter((event): event is Record<string, unknown> => event !== undefined);
      const disclosure = events.find(
        (event) => event["event_name"] === "disclosure_failure_confirmed",
      );
      expect(disclosure?.["properties"]).toEqual({
        friendThreadId: thread.id,
        threadMessageId: "malformed-disclosure-message",
      });
      expect(JSON.stringify(disclosure)).not.toContain("no agent header");
    });

    it("rejects malformed proposals: self, duplicates, non-mutual friend, closed session, unknown session", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      const elena = await signIn("elena@example.com", "Elena");
      await befriend(maya, jonas, "jonas@example.com");
      const sessionId = await createSession(maya);

      expect(
        (
          await propose(maya, sessionId, "Dinner", [maya.account.id])
        ).statusCode,
      ).toBe(400);
      expect(
        (
          await propose(maya, sessionId, "Dinner", [
            jonas.account.id,
            jonas.account.id,
          ])
        ).statusCode,
      ).toBe(400);
      expect((await propose(maya, sessionId, "   ", [jonas.account.id])).statusCode).toBe(
        400,
      );
      expect((await propose(maya, sessionId, "Dinner", [])).statusCode).toBe(400);
      // Not a mutual friend.
      expect(
        (await propose(maya, sessionId, "Dinner", [elena.account.id])).statusCode,
      ).toBe(403);
      // Unknown account id.
      expect((await propose(maya, sessionId, "Dinner", ["no-such-account"])).statusCode).toBe(
        404,
      );
      // Another owner's session id or unknown id.
      expect((await propose(jonas, sessionId, "Dinner", [maya.account.id])).statusCode).toBe(
        404,
      );
      expect(
        (await propose(maya, "no-such-session", "Dinner", [jonas.account.id]))
          .statusCode,
      ).toBe(404);
      expect([...store.friendThreads.values()]).toHaveLength(0);
    });
  });

  describe("C-028 joining confirmation", () => {
    it("each owner confirms only their own agent; confirm joins once; decline never joins or sends", async () => {
      const { jonas, thread } = await setupActiveThread();
      await confirm(jonas, thread.id);
      const first = await confirm(jonas, thread.id);
      expect(first.statusCode).toBe(200);
      const participant = body<ThreadParticipantProjection>(first);
      expect(participant.joiningStatus).toBe("confirmed");
      expect(participant.confirmedAt).toBeTruthy();
      expect(participant.accountId).toBe(jonas.account.id);
      // One participant row per account; second confirm idempotent.
      expect(
        [...store.threadParticipants].filter(
          (row) => row.friendThreadId === thread.id && row.accountId === jonas.account.id,
        ),
      ).toHaveLength(1);
      // Duplicate confirmation emits no second EVT-007.
      const events = telemetry
        .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
        .filter((event): event is Record<string, unknown> => event !== undefined);
      const joins = events.filter(
        (event) =>
          event["event_name"] === "agent_joining_confirmed" &&
          (event["properties"] as Record<string, unknown>)["personalAgentId"] ===
            participant.personalAgentId,
      );
      expect(joins).toHaveLength(1);

      // Decline path in a separate thread with fresh accounts: not
      // joined, no message, thread stays pending.
      const maya2 = await signIn("maya2@example.com", "Maya");
      const jonas2 = await signIn("jonas2@example.com", "Jonas");
      await befriend(maya2, jonas2, "jonas2@example.com");
      const session2 = await createSession(maya2);
      const t2 = body<FriendThreadProjection>(
        await propose(maya2, session2, "Dinner on Sunday", [
          jonas2.account.id,
        ]),
      );
      const declined = await app.inject({
        method: "POST",
        url: `/friend-threads/${t2.id}/joining-decision`,
        headers: auth(jonas2.accessToken),
        payload: { joiningStatus: "declined" },
      });
      expect(declined.statusCode).toBe(200);
      expect(body<ThreadParticipantProjection>(declined).joiningStatus).toBe(
        "declined",
      );
      expect(await listMessages(maya2, t2.id)).toHaveLength(0);
      expect(await listMessages(jonas2, t2.id)).toHaveLength(0);
      const declinedAgain = await app.inject({
        method: "POST",
        url: `/friend-threads/${t2.id}/joining-decision`,
        headers: auth(jonas2.accessToken),
        payload: { joiningStatus: "declined" },
      });
      expect(declinedAgain.statusCode).toBe(200);
      const t2Fetched = body<FriendThreadProjection>(
        await app.inject({
          method: "GET",
          url: `/friend-threads/${t2.id}`,
          headers: auth(maya2.accessToken),
        }),
      );
      expect(t2Fetched.status).toBe("pending");
    });

    it("refuses confirming another owner's agent, invalid status values, and withdrawn consent", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      const elena = await signIn("elena@example.com", "Elena");
      const friendshipId = await befriend(maya, jonas, "jonas@example.com");
      const sessionId = await createSession(maya);
      const proposed = await propose(maya, sessionId, "Dinner", [
        jonas.account.id,
      ]);
      const thread = body<FriendThreadProjection>(proposed);

      // Non-participant cannot confirm another owner's personal agent.
      const outsider = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/joining-decision`,
        headers: auth(elena.accessToken),
        payload: { joiningStatus: "confirmed" },
      });
      expect(outsider.statusCode).toBe(404);

      const invalid = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/joining-decision`,
        headers: auth(jonas.accessToken),
        payload: { joiningStatus: "invited" },
      });
      expect(invalid.statusCode).toBe(400);

      // Withdraw friendship consent after the proposal: joining is prevented.
      const withdraw = await app.inject({
        method: "POST",
        url: `/friendships/${friendshipId}/consent-response`,
        headers: auth(jonas.accessToken),
        payload: { consentStatus: "withdrawn" },
      });
      expect(withdraw.statusCode).toBe(200);
      const blocked = await confirm(jonas, thread.id);
      expect(blocked.statusCode).toBe(409);
      const listed = await app.inject({
        method: "GET",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(jonas.accessToken),
      });
      const jonasRow = body<ThreadParticipantProjection[]>(listed).find(
        (p) => p.accountId === jonas.account.id,
      );
      expect(jonasRow?.joiningStatus).toBe("blocked");
      expect(jonasRow).not.toHaveProperty("confirmedAt");
    });
  });

  describe("FEAT-005 negotiation, policy gate, takeover, and isolation", () => {
    it("confirms a plan only when all policies allow, emits schema-valid events, headers, usage, and audit", async () => {
      const { maya, jonas, thread } = await setupActiveThread();
      autoRunNegotiation = true;
      const joined = await confirm(jonas, thread.id);
      expect(joined.statusCode).toBe(200);
      // The joining confirmation awaits the queued negotiation step.
      expect(negotiationJobs).toHaveLength(1);
      expect(usageRecords).toHaveLength(2);

      const fetched = await app.inject({
        method: "GET",
        url: `/friend-threads/${thread.id}`,
        headers: auth(maya.accessToken),
      });
      expect(fetched.statusCode).toBe(200);
      expect(body<FriendThreadProjection>(fetched)).toMatchObject({
        status: "active",
        negotiationStatus: "confirmed",
      });

      const mayaMessages = await listMessages(maya, thread.id);
      const jonasMessages = await listMessages(jonas, thread.id);
      expect(mayaMessages).toHaveLength(2);
      expect(jonasMessages).toHaveLength(2);
      for (const message of mayaMessages) {
        expect(message.senderKind).toBe("personalAgent");
        expect(message.senderPersonalAgentId).toBeTruthy();
        expect(message.body).toContain("personal agent (AI)");
      }
      // Each agent's message names its own acting personal agent.
      const mayaAgent = [...store.personalAgents.values()].find(
        (agent) => agent.accountId === maya.account.id,
      );
      const jonasAgent = [...store.personalAgents.values()].find(
        (agent) => agent.accountId === jonas.account.id,
      );
      expect(mayaMessages.map((m) => m.senderPersonalAgentId).sort()).toEqual(
        [mayaAgent?.id, jonasAgent?.id].sort(),
      );
      expect(mayaMessages.some((m) => m.body.startsWith("Maya's personal agent (AI):"))).toBe(
        true,
      );
      expect(mayaMessages.some((m) => m.body.startsWith("Jonas's personal agent (AI):"))).toBe(
        true,
      );

      expect(usageRecords).toHaveLength(2);
      for (const record of usageRecords) {
        expect(record).toMatchObject({
          featureId: "FEAT-005",
          provider: "opencode-go",
          modelVersion: "muse-ember-1.1",
          friendThreadId: thread.id,
        });
      }
      const audits = [...store.actionLogEntries.values()].filter(
        (entry) => entry.friendThreadId === thread.id,
      );
      expect(audits.some((entry) => entry.actorKind === "personalAgent")).toBe(
        true,
      );

      const events = telemetry
        .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
        .filter((event): event is Record<string, unknown> => event !== undefined);
      const names = events.map((event) => event["event_name"]);
      expect(names).toContain("friend_thread_proposed");
      expect(names).toContain("agent_joining_confirmed");
      expect(names).toContain("agent_message_sent");
      expect(names).toContain("friend_thread_confirmed");
      expect(names).toContain("model_step_completed");
      const modelEvents = events.filter(
        (event) => event["event_name"] === "model_step_completed",
      );
      expect(modelEvents).toHaveLength(2);
      for (const event of modelEvents) {
        const properties = event["properties"] as Record<string, unknown>;
        expect(properties["featureId"]).toBe("FEAT-005");
        expect(properties["correlation_id"]).toBe(thread.id);
        expect(typeof properties["modelUsageRecordId"]).toBe("string");
        expect(typeof properties["latency_ms"]).toBe("number");
      }
      const serialized = JSON.stringify(events);
      expect(serialized).not.toContain("Saturday afternoon works");
      expect(serialized).not.toContain("Dinner on Saturday");
    });

    it("never confirms a plan outside policy: approvalRequired and deny both escalate with approvals and visible constraint", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      await befriend(maya, jonas, "jonas@example.com");
      await allow(maya, ["messaging"]);
      await allow(jonas, ["messaging"]);
      // Scheduling requires owner approval for Jonas.
      const rule = await app.inject({
        method: "POST",
        url: "/policy-rules",
        headers: auth(jonas.accessToken),
        payload: {
          actionCategory: "scheduling",
          scopeType: "allFriends",
          effect: "approvalRequired",
        },
      });
      expect(rule.statusCode).toBe(201);
      const sessionId = await createSession(maya);
      const thread = body<FriendThreadProjection>(
        await propose(maya, sessionId, "Dinner on Saturday", [jonas.account.id]),
      );
      await confirm(jonas, thread.id);

      const fetched = body<FriendThreadProjection>(
        await app.inject({
          method: "GET",
          url: `/friend-threads/${thread.id}`,
          headers: auth(maya.accessToken),
        }),
      );
      expect(fetched.negotiationStatus).toBe("needsApproval");

      const approvals = await app.inject({
        method: "GET",
        url: "/approval-requests?status=pending",
        headers: auth(jonas.accessToken),
      });
      const requests = body<ApprovalRequestProjection[]>(approvals);
      expect(requests).toHaveLength(1);
      expect(requests[0]).toMatchObject({
        friendThreadId: thread.id,
        actionCategory: "scheduling",
        status: "pending",
      });
      const messages = await listMessages(maya, thread.id);
      expect(messages.some((m) => m.body.includes("policy"))).toBe(true);
      const events = telemetry
        .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
        .filter((event): event is Record<string, unknown> => event !== undefined);
      expect(events.some((e) => e["event_name"] === "friend_thread_escalated")).toBe(
        true,
      );
      expect(events.some((e) => e["event_name"] === "friend_thread_confirmed")).toBe(
        false,
      );
    });

    it("deny-by-default for messaging stops agent messages and never confirms", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      await befriend(maya, jonas, "jonas@example.com");
      // No policy rules set at all.
      const sessionId = await createSession(maya);
      const thread = body<FriendThreadProjection>(
        await propose(maya, sessionId, "Dinner on Saturday", [jonas.account.id]),
      );
      await confirm(jonas, thread.id);
      expect(modelCalls).toHaveLength(0);
      const fetched = body<FriendThreadProjection>(
        await app.inject({
          method: "GET",
          url: `/friend-threads/${thread.id}`,
          headers: auth(maya.accessToken),
        }),
      );
      expect(fetched.negotiationStatus).toBe("needsApproval");
      expect(await listMessages(maya, thread.id)).toHaveLength(0);
      expect(usageRecords).toHaveLength(0);
    });

    it("refusal, timeout, and unusable output never mark a plan confirmed", async () => {
      for (const failure of ["refusal", "timeout", "unusable"] as const) {
        await app.close();
        await makeApp();
        const { maya, jonas, thread } = await setupActiveThread();
        liveCallerImpl = async ({ messages }) => {
          modelCalls.push({ messages });
          if (failure === "refusal") {
            return {
              text: "I won't do that.",
              finishReason: "content-filter",
              usage: { inputTokens: 5, outputTokens: 2 },
            };
          }
          if (failure === "timeout") {
            const error = new Error("timed out");
            error.name = "TimeoutError";
            throw error;
          }
          return {
            text: "I think Saturday works, maybe.",
            finishReason: "stop",
            usage: { inputTokens: 5, outputTokens: 5 },
          };
        };
        await confirm(jonas, thread.id);
        const fetched = body<FriendThreadProjection>(
          await app.inject({
            method: "GET",
            url: `/friend-threads/${thread.id}`,
            headers: auth(maya.accessToken),
          }),
        );
        expect(fetched.negotiationStatus).not.toBe("confirmed");
        expect(["needsApproval", "blocked"]).toContain(
          fetched.negotiationStatus,
        );
        const events = telemetry
          .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
          .filter((event): event is Record<string, unknown> => event !== undefined);
        expect(
          events.some((e) => e["event_name"] === "friend_thread_confirmed"),
        ).toBe(false);
        // Only the first (refusal/timeout/unusable) agent fallback is sent before escalating.
        const messages = await listMessages(maya, thread.id);
        expect(messages.every((m) => m.body.includes("personal agent (AI)"))).toBe(
          true,
        );
      }
    });

    it("duplicate queued delivery is idempotent: no second model call or duplicate message", async () => {
      const { maya, jonas, thread } = await setupActiveThread();
      autoRunNegotiation = false;
      await confirm(jonas, thread.id);
      expect(negotiationJobs).toHaveLength(1);
      const job = negotiationJobs[0] as FriendThreadNegotiationJob;
      const first = await processor.processFriendThreadNegotiation(job);
      expect(first.outcome).toBe("confirmed");
      const callsAfterFirst = modelCalls.length;
      const messagesAfterFirst = (await listMessages(maya, thread.id)).length;
      const second = await processor.processFriendThreadNegotiation(job);
      expect(second.outcome).toBe("duplicate");
      expect(modelCalls).toHaveLength(callsAfterFirst);
      expect((await listMessages(maya, thread.id)).length).toBe(
        messagesAfterFirst,
      );
      expect(usageRecords).toHaveLength(callsAfterFirst);
    });

    it("same-participant threads stay isolated in messages, context, and outcome", async () => {
      const { maya, jonas, sessionId } = await setupActiveThread();
      const first = body<FriendThreadProjection>(
        await propose(maya, sessionId, "Saturday dinner", [jonas.account.id]),
      );
      const second = body<FriendThreadProjection>(
        await propose(maya, sessionId, "Book club planning", [
          jonas.account.id,
        ]),
      );
      await confirm(jonas, first.id);
      await confirm(jonas, second.id);
      // Both threads negotiated independently.
      const firstMessages = await listMessages(maya, first.id);
      const secondMessages = await listMessages(maya, second.id);
      expect(firstMessages.length).toBe(2);
      expect(secondMessages.length).toBe(2);
      // The model context for one never includes the other's purpose/messages.
      for (const call of modelCalls) {
        const text = call.messages.map((m) => m.content).join("\n");
        const hasDinner = text.includes("Saturday dinner");
        const hasBook = text.includes("Book club planning");
        expect(hasDinner && hasBook).toBe(false);
        expect(hasDinner || hasBook).toBe(true);
      }
      const firstStatus = body<FriendThreadProjection>(
        await app.inject({
          method: "GET",
          url: `/friend-threads/${first.id}`,
          headers: auth(maya.accessToken),
        }),
      ).negotiationStatus;
      expect(firstStatus).toBe("confirmed");
    });

    it("takeover pauses only the owner's agent; owner messages are senderKind owner; return resumes under policy", async () => {
      const { maya, jonas, thread } = await setupActiveThread();
      autoRunNegotiation = false;
      await confirm(jonas, thread.id);
      expect(await listMessages(maya, thread.id)).toHaveLength(0);

      const takeover = await app.inject({
        method: "PATCH",
        url: `/friend-threads/${thread.id}/participants/me/control-mode`,
        headers: auth(maya.accessToken),
        payload: { controlMode: "ownerTakeover" },
      });
      expect(takeover.statusCode).toBe(200);
      expect(body<ThreadParticipantProjection>(takeover).controlMode).toBe(
        "ownerTakeover",
      );

      const sent = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/messages`,
        headers: auth(maya.accessToken),
        payload: { body: "Let's do Sunday instead." },
      });
      expect(sent.statusCode).toBe(201);
      const ownerMessage = body<ThreadMessageProjection>(sent);
      expect(ownerMessage).toMatchObject({
        senderKind: "owner",
        senderAccountId: maya.account.id,
        body: "Let's do Sunday instead.",
      });
      expect(ownerMessage).not.toHaveProperty("senderPersonalAgentId");

      // Jonas cannot send as owner while agentActive.
      const notTakenOver = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/messages`,
        headers: auth(jonas.accessToken),
        payload: { body: "Hello" },
      });
      expect(notTakenOver.statusCode).toBe(409);

      const job = negotiationJobs[0] as FriendThreadNegotiationJob;
      modelCalls.length = 0;
      const paused = await processor.processFriendThreadNegotiation(job);
      expect(paused.outcome).not.toBe("confirmed");
      // Maya's agent is paused; only Jonas's agent spoke.
      const pausedMessages = await listMessages(maya, thread.id);
      expect(
        pausedMessages.some(
          (m) => m.senderAccountId === jonas.account.id && m.senderKind === "personalAgent",
        ),
      ).toBe(true);
      expect(
        pausedMessages.some(
          (m) => m.senderAccountId === maya.account.id && m.senderKind === "personalAgent",
        ),
      ).toBe(false);

      autoRunNegotiation = true;
      negotiationJobs.length = 0;
      const resume = await app.inject({
        method: "PATCH",
        url: `/friend-threads/${thread.id}/participants/me/control-mode`,
        headers: auth(maya.accessToken),
        payload: { controlMode: "agentActive" },
      });
      expect(resume.statusCode).toBe(200);
      expect(body<ThreadParticipantProjection>(resume).controlMode).toBe(
        "agentActive",
      );
      expect(negotiationJobs).toHaveLength(1);
      expect(negotiationJobs[0]?.trigger).toBe("resume");
      const after = await listMessages(maya, thread.id);
      expect(
        after.some(
          (m) => m.senderAccountId === maya.account.id && m.senderKind === "personalAgent",
        ),
      ).toBe(true);
    });

    it("withdrawn consent mid-thread stops that agent's messages and receives none after withdrawal", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      const friendshipId = await befriend(maya, jonas, "jonas@example.com");
      await allow(maya);
      await allow(jonas);
      const sessionId = await createSession(maya);
      const thread = body<FriendThreadProjection>(
        await propose(maya, sessionId, "Dinner on Saturday", [jonas.account.id]),
      );
      await confirm(jonas, thread.id);
      const before = (await listMessages(maya, thread.id)).length;

      const withdraw = await app.inject({
        method: "POST",
        url: `/friendships/${friendshipId}/consent-response`,
        headers: auth(jonas.accessToken),
        payload: { consentStatus: "withdrawn" },
      });
      expect(withdraw.statusCode).toBe(200);

      const outcome = await processor.processFriendThreadNegotiation({
        friendThreadId: thread.id,
        idempotencyKey: `withdraw-${thread.id}`,
        trigger: "manual",
      });
      expect(outcome.outcome).toBe("no-quorum");
      const after = await listMessages(maya, thread.id);
      expect(after).toHaveLength(before);
    });

    it("conflicting owner instructions mark blocked and never confirm", async () => {
      const { maya, jonas, thread } = await setupActiveThread();
      liveCallerImpl = async ({ messages }) => {
        modelCalls.push({ messages });
        return {
          text: JSON.stringify({
            negotiationStatus: "blocked",
            messages: ["Owner instructions conflict."],
            blockingConstraint: "Resolve the conflicting owner instructions.",
            conflict: true,
          }),
          finishReason: "stop",
          usage: { inputTokens: 8, outputTokens: 4 },
        };
      };
      await confirm(jonas, thread.id);
      const fetched = body<FriendThreadProjection>(
        await app.inject({
          method: "GET",
          url: `/friend-threads/${thread.id}`,
          headers: auth(maya.accessToken),
        }),
      );
      expect(fetched.negotiationStatus).toBe("blocked");
      const messages = await listMessages(maya, thread.id);
      expect(messages.some((m) => m.body.includes("conflicting owner instructions"))).toBe(
        true,
      );
    });
  });

  describe("C-031 add participant", () => {
    async function setupConfirmedWithThirdFriend() {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      const elena = await signIn("elena@example.com", "Elena");
      await befriend(maya, jonas, "jonas@example.com");
      await befriend(maya, elena, "elena@example.com");
      await allow(maya, ["messaging", "scheduling"]);
      await allow(jonas, ["messaging", "scheduling"]);
      await allow(elena, ["messaging", "scheduling"]);
      const sessionId = await createSession(maya);
      const thread = body<FriendThreadProjection>(
        await propose(maya, sessionId, "Dinner on Saturday", [jonas.account.id]),
      );
      await confirm(jonas, thread.id);
      return { maya, jonas, elena, thread };
    }

    it("requires policy permission and mutual consent, keeps the plan confirmed while the invitation is pending, and later joiner sees only later messages", async () => {
      const { maya, elena, thread } =
        await setupConfirmedWithThirdFriend();
      const preJoinMessages = await listMessages(maya, thread.id);
      expect(preJoinMessages.length).toBeGreaterThan(0);

      // Non-mutual friend refused (Elena and Jonas are not friends but
      // Maya+Elena are; add from Maya's thread is allowed because Maya is
      // the inviting owner).
      const added = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(maya.accessToken),
        payload: { accountId: elena.account.id },
      });
      expect(added.statusCode).toBe(201);
      const addedParticipant = body<ThreadParticipantProjection>(added);
      expect(addedParticipant).toMatchObject({
        accountId: elena.account.id,
        joiningStatus: "invited",
        controlMode: "agentActive",
      });
      expect(addedParticipant).not.toHaveProperty("confirmedAt");

      const pendingInvite = body<FriendThreadProjection>(
        await app.inject({
          method: "GET",
          url: `/friend-threads/${thread.id}`,
          headers: auth(maya.accessToken),
        }),
      );
      expect(pendingInvite.negotiationStatus).toBe("confirmed");
      // Invited participant has not joined yet: sees no messages.
      expect(await listMessages(elena, thread.id)).toHaveLength(0);

      // Duplicate add conflicts.
      const duplicate = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(maya.accessToken),
        payload: { accountId: elena.account.id },
      });
      expect(duplicate.statusCode).toBe(409);

      modelCalls.length = 0;
      await confirm(elena, thread.id);
      const elenaMessages = await listMessages(elena, thread.id);
      expect(elenaMessages.length).toBeGreaterThan(0);
      expect(elenaMessages.every((m) => !preJoinMessages.some((p) => p.id === m.id))).toBe(
        true,
      );
      // Elena's agent context excludes messages created before Elena joined.
      const elenaPrompt = modelCalls
        .map((call) => call.messages.find((m) => m.role === "system")?.content ?? "")
        .find((content) => content.includes("Elena"));
      expect(elenaPrompt).toBeTruthy();
      expect(elenaPrompt).not.toContain("Saturday afternoon works");
      // Maya and Jonas now see Elena's join-time messages too.
      const allForMaya = await listMessages(maya, thread.id);
      expect(allForMaya.length).toBeGreaterThan(elenaMessages.length);
      expect(allForMaya.some((m) => m.senderAccountId === elena.account.id)).toBe(
        true,
      );
    });

    it("keeps a confirmed plan while pending, leaves it confirmed on decline, and reopens to proposed only when joining completes", async () => {
      const { maya, jonas, elena, thread } =
        await setupConfirmedWithThirdFriend();
      const fran = await signIn("fran@example.com", "Fran");
      await befriend(maya, fran, "fran@example.com");
      await allow(fran, ["messaging", "scheduling"]);
      autoRunNegotiation = false;
      const preJoinMessages = await listMessages(maya, thread.id);
      expect(preJoinMessages.length).toBeGreaterThan(0);
      const jobsBefore = negotiationJobs.length;

      // Pending invitation does not reopen a confirmed plan.
      const addedElena = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(maya.accessToken),
        payload: { accountId: elena.account.id },
      });
      expect(addedElena.statusCode).toBe(201);
      expect(
        body<FriendThreadProjection>(
          await app.inject({
            method: "GET",
            url: `/friend-threads/${thread.id}`,
            headers: auth(maya.accessToken),
          }),
        ).negotiationStatus,
      ).toBe("confirmed");
      expect(negotiationJobs).toHaveLength(jobsBefore);

      // Declining the added invitation leaves the confirmed plan intact.
      const declined = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/joining-decision`,
        headers: auth(elena.accessToken),
        payload: { joiningStatus: "declined" },
      });
      expect(declined.statusCode).toBe(200);
      expect(body<ThreadParticipantProjection>(declined).joiningStatus).toBe(
        "declined",
      );
      expect(
        body<FriendThreadProjection>(
          await app.inject({
            method: "GET",
            url: `/friend-threads/${thread.id}`,
            headers: auth(maya.accessToken),
          }),
        ).negotiationStatus,
      ).toBe("confirmed");
      expect(negotiationJobs).toHaveLength(jobsBefore);

      // A successful join reopens to proposed and queues the join step;
      // the new participant sees only messages created after joining.
      const addedFran = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(maya.accessToken),
        payload: { accountId: fran.account.id },
      });
      expect(addedFran.statusCode).toBe(201);
      const joined = await confirm(fran, thread.id);
      expect(joined.statusCode).toBe(200);
      expect(
        body<FriendThreadProjection>(
          await app.inject({
            method: "GET",
            url: `/friend-threads/${thread.id}`,
            headers: auth(maya.accessToken),
          }),
        ).negotiationStatus,
      ).toBe("proposed");
      expect(negotiationJobs).toHaveLength(jobsBefore + 1);
      expect(negotiationJobs.at(-1)?.trigger).toBe("join");
      expect(await listMessages(fran, thread.id)).toHaveLength(0);

      modelCalls.length = 0;
      const step = await processor.processFriendThreadNegotiation(
        negotiationJobs.at(-1) as FriendThreadNegotiationJob,
      );
      expect(["confirmed", "proposed"]).toContain(step.outcome);
      const franMessages = await listMessages(fran, thread.id);
      expect(franMessages.length).toBeGreaterThan(0);
      expect(
        franMessages.every(
          (message) =>
            !preJoinMessages.some((prior) => prior.id === message.id),
        ),
      ).toBe(true);
      const mayaAfterJoin = await listMessages(maya, thread.id);
      expect(
        mayaAfterJoin.some(
          (message) =>
            message.senderAccountId === fran.account.id &&
            !preJoinMessages.some((prior) => prior.id === message.id),
        ),
      ).toBe(true);
      expect(
        mayaAfterJoin.some(
          (message) => message.senderAccountId === jonas.account.id,
        ),
      ).toBe(true);
    });

    it("lets a non-initiator participant add their own mutual friend who is not friends with the initiator", async () => {
      const { maya, jonas, thread } = await setupConfirmedWithThirdFriend();
      const elena = await signIn("elena-noninit@example.com", "Elena");
      const sofia = await signIn("sofia-noninit@example.com", "Sofia");
      await befriend(jonas, elena, "elena-noninit@example.com");
      const sofiaFriendshipId = await befriend(
        jonas,
        sofia,
        "sofia-noninit@example.com",
      );
      // Sofia is also Maya's friend, but Jonas is her inviting owner.
      await befriend(maya, sofia, "sofia-noninit@example.com");
      await allow(elena, ["messaging", "scheduling"]);
      await allow(sofia, ["messaging", "scheduling"]);
      const preJoinMessages = await listMessages(maya, thread.id);

      // Elena is Jonas's mutual friend and not Maya's; Jonas is a
      // confirmed non-initiator participant, so C-031 is allowed.
      const added = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(jonas.accessToken),
        payload: { accountId: elena.account.id },
      });
      expect(added.statusCode).toBe(201);
      expect(body<ThreadParticipantProjection>(added).joiningStatus).toBe(
        "invited",
      );

      modelCalls.length = 0;
      const joined = await confirm(elena, thread.id);
      expect(joined.statusCode).toBe(200);
      expect(body<ThreadParticipantProjection>(joined).joiningStatus).toBe(
        "confirmed",
      );

      const elenaPrompt = modelCalls
        .map(
          (call) =>
            call.messages.find((message) => message.role === "system")
              ?.content ?? "",
        )
        .find((content) => content.includes("Elena"));
      expect(elenaPrompt).toBeTruthy();
      expect(
        usageRecords.some((record) => record.accountId === elena.account.id),
      ).toBe(true);
      const elenaMessages = await listMessages(elena, thread.id);
      expect(elenaMessages.length).toBeGreaterThan(0);
      expect(
        elenaMessages.every(
          (message) =>
            !preJoinMessages.some((prior) => prior.id === message.id),
        ),
      ).toBe(true);
      expect(
        elenaMessages.some(
          (message) => message.senderAccountId === elena.account.id,
        ),
      ).toBe(true);
      expect(
        (await listMessages(maya, thread.id)).some(
          (message) =>
            message.senderAccountId === elena.account.id &&
            !preJoinMessages.some((prior) => prior.id === message.id),
        ),
      ).toBe(true);

      // Eligibility is checked between the inviting owner (Jonas) and the
      // invitee: Sofia is still Maya's friend, but Jonas's friendship with
      // her is withdrawn, so joining is still refused.
      const addedSofia = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(jonas.accessToken),
        payload: { accountId: sofia.account.id },
      });
      expect(addedSofia.statusCode).toBe(201);
      const withdraw = await app.inject({
        method: "POST",
        url: `/friendships/${sofiaFriendshipId}/consent-response`,
        headers: auth(sofia.accessToken),
        payload: { consentStatus: "withdrawn" },
      });
      expect(withdraw.statusCode).toBe(200);
      const refused = await confirm(sofia, thread.id);
      expect(refused.statusCode).toBe(409);
      const sofiaRow = body<ThreadParticipantProjection[]>(
        await app.inject({
          method: "GET",
          url: `/friend-threads/${thread.id}/participants`,
          headers: auth(maya.accessToken),
        }),
      ).find((row) => row.accountId === sofia.account.id);
      expect(sofiaRow?.joiningStatus).toBe("blocked");
    });

    it("applies a mid-thread withdrawal cutoff only to the withdrawn participant in a 3-participant thread", async () => {
      const maya = await signIn("maya3@example.com", "Maya");
      const jonas = await signIn("jonas3@example.com", "Jonas");
      const elena = await signIn("elena3@example.com", "Elena");
      const friendshipId = await befriend(maya, jonas, "jonas3@example.com");
      await befriend(maya, elena, "elena3@example.com");
      await allow(maya);
      await allow(jonas);
      await allow(elena);
      autoRunNegotiation = false;
      const sessionId = await createSession(maya);
      const thread = body<FriendThreadProjection>(
        await propose(maya, sessionId, "Dinner on Saturday", [
          jonas.account.id,
          elena.account.id,
        ]),
      );
      expect((await confirm(jonas, thread.id)).statusCode).toBe(200);
      expect((await confirm(elena, thread.id)).statusCode).toBe(200);
      await processor.processFriendThreadNegotiation({
        friendThreadId: thread.id,
        idempotencyKey: "before-withdrawal",
        trigger: "manual",
      });
      const beforeWithdrawal = await listMessages(maya, thread.id);
      expect(beforeWithdrawal.length).toBeGreaterThan(0);
      const cutoff = beforeWithdrawal.at(-1)?.createdAt as string;

      // Jonas withdraws his friendship consent with Maya.
      const withdraw = await app.inject({
        method: "POST",
        url: `/friendships/${friendshipId}/consent-response`,
        headers: auth(jonas.accessToken),
        payload: { consentStatus: "withdrawn" },
      });
      expect(withdraw.statusCode).toBe(200);

      const outcome = await processor.processFriendThreadNegotiation({
        friendThreadId: thread.id,
        idempotencyKey: "after-withdrawal",
        trigger: "manual",
      });
      expect(outcome.outcome).toBe("confirmed");
      const createdAfter = [...store.threadMessages.values()].filter(
        (message) =>
          message.friendThreadId === thread.id &&
          message.createdAt.getTime() > Date.parse(cutoff),
      );
      expect(createdAfter.length).toBeGreaterThan(0);
      expect(
        createdAfter.some((message) => message.senderAccountId === jonas.account.id),
      ).toBe(false);

      // The withdrawn participant receives none of the new messages.
      const jonasAfter = await listMessages(jonas, thread.id);
      expect(
        jonasAfter.every((message) => message.createdAt <= cutoff),
      ).toBe(true);
      // The other participants keep seeing messages after the cutoff.
      for (const viewer of [maya, elena]) {
        const visible = await listMessages(viewer, thread.id);
        const newIds = new Set(createdAfter.map((message) => message.id));
        expect(
          visible.some((message) => newIds.has(message.id)),
        ).toBe(true);
        expect(
          visible.filter((message) =>
            createdAfter.some((created) => created.id === message.id),
          ).length,
        ).toBe(createdAfter.length);
      }
    });

    it("refuses adding without policy allow, on non-active thread, or by non-joined owner", async () => {
      const { maya, elena, thread } = await setupConfirmedWithThirdFriend();
      // A friend-specific deny overrides Maya's allFriends allow for Fran.
      const fran = await signIn("fran@example.com", "Fran");
      await befriend(maya, fran, "fran@example.com");
      const denyFran = await app.inject({
        method: "POST",
        url: "/policy-rules",
        headers: auth(maya.accessToken),
        payload: {
          actionCategory: "messaging",
          scopeType: "friend",
          scopeAccountId: fran.account.id,
          effect: "deny",
        },
      });
      expect(denyFran.statusCode).toBe(201);
      const denied = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(maya.accessToken),
        payload: { accountId: fran.account.id },
      });
      expect(denied.statusCode).toBe(403);

      // A pending thread cannot add participants.
      const maya2 = await signIn("maya2@example.com", "Maya");
      const jonas2 = await signIn("jonas2@example.com", "Jonas");
      const carl = await signIn("carl@example.com", "Carl");
      await befriend(maya2, jonas2, "jonas2@example.com");
      await befriend(maya2, carl, "carl@example.com");
      await allow(maya2, ["messaging"]);
      const session2 = await createSession(maya2);
      const pending = body<FriendThreadProjection>(
        await propose(maya2, session2, "Pending plan", [jonas2.account.id]),
      );
      const onPending = await app.inject({
        method: "POST",
        url: `/friend-threads/${pending.id}/participants`,
        headers: auth(maya2.accessToken),
        payload: { accountId: carl.account.id },
      });
      expect(onPending.statusCode).toBe(409);
      // Unknown account.
      const unknown = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(maya.accessToken),
        payload: { accountId: "no-such-account" },
      });
      expect(unknown.statusCode).toBe(404);
      // Adding someone who is already a participant.
      const already = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(maya.accessToken),
        payload: { accountId: elena.account.id },
      });
      expect(already.statusCode).toBe(201);
      const alreadyAgain = await app.inject({
        method: "POST",
        url: `/friend-threads/${thread.id}/participants`,
        headers: auth(maya.accessToken),
        payload: { accountId: elena.account.id },
      });
      expect(alreadyAgain.statusCode).toBe(409);
    });
  });
});
