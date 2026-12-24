import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { buildApp } from "../../server.js";
import { createLogger } from "../../shared/logger.js";
import {
  dispatchTelemetryEvent,
  type TelemetryLogger,
} from "../../shared/telemetry.js";
import {
  createModelGateway,
  type LiveModelCaller,
  type ModelUsageRecord,
} from "../../model-gateway/model-gateway.js";
import {
  createTestFirebase,
  tamperToken,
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
 * Phase 3 gate (issue #93): acceptance-level drills over the frozen
 * C-023..C-031 surface for FEAT-004 and FEAT-005 — own-agent-only
 * confirmation, decline (no join/no message), duplicate confirmation
 * joins once, withdrawal blocks joining, add participant is
 * prospective-only and reopens the plan to proposed, confirmed plan
 * with named agent headers, takeover pauses / return resumes, policy
 * and conflict escalation with a visible reason, same-participant
 * thread isolation, mid-thread consent withdrawal stopping messages,
 * and gateway refusal/timeout/unusable output never confirming a plan.
 * Also re-validates EVT-006..EVT-010/EVT-014/EVT-015 through the
 * dispatcher (ids only, no message content), proves the auth boundary
 * on every thread route, and sanity-checks NFR-003 latency. The model
 * transport is stubbed only at the AI SDK boundary; no live provider
 * or database is touched by this offline suite.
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

const BLOCKED_CONFLICT_JSON = JSON.stringify({
  negotiationStatus: "blocked",
  messages: ["Owner instructions conflict."],
  actionCategory: "scheduling",
  actionType: "calendar",
  blockingConstraint: "Resolve the conflicting owner instructions.",
  conflict: true,
});

describe("phase 3 gate (FEAT-004/005, NFR-003/016/019/021/025/029/031/033, EVT-006..010/014/015)", () => {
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
    const createId = () => `gate3-${++sequence}`;
    // Monotonic clock: joining and message visibility depend on strict
    // ordering, so wall-clock milliseconds must not collapse operations.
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

  async function signIn(email: string, name?: string): Promise<SignInResult> {
    const response = await app.inject({
      method: "POST",
      url: "/auth/sign-in",
      payload: {
        email,
        providerAccessToken: firebase.tokenFor(email, {
          ...(name ? { name } : {}),
        }),
      },
    });
    expect(response.statusCode).toBe(200);
    return body<SignInResult>(response);
  }

  function auth(token: string): Record<string, string> {
    return { authorization: `Bearer ${token}` };
  }

  async function befriend(
    a: SignInResult,
    b: SignInResult,
    bEmail: string,
  ): Promise<string> {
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

  async function proposeThread(
    actor: SignInResult,
    ownerSessionId: string,
    purpose: string,
    participantAccountIds: string[],
  ): Promise<FriendThreadProjection> {
    const response = await propose(
      actor,
      ownerSessionId,
      purpose,
      participantAccountIds,
    );
    expect(response.statusCode).toBe(201);
    return body<FriendThreadProjection>(response);
  }

  async function confirm(actor: SignInResult, friendThreadId: string) {
    return app.inject({
      method: "POST",
      url: `/friend-threads/${friendThreadId}/joining-decision`,
      headers: auth(actor.accessToken),
      payload: { joiningStatus: "confirmed" },
    });
  }

  async function decline(actor: SignInResult, friendThreadId: string) {
    return app.inject({
      method: "POST",
      url: `/friend-threads/${friendThreadId}/joining-decision`,
      headers: auth(actor.accessToken),
      payload: { joiningStatus: "declined" },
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

  async function listParticipants(actor: SignInResult, friendThreadId: string) {
    const response = await app.inject({
      method: "GET",
      url: `/friend-threads/${friendThreadId}/participants`,
      headers: auth(actor.accessToken),
    });
    expect(response.statusCode).toBe(200);
    return body<ThreadParticipantProjection[]>(response);
  }

  async function getThread(actor: SignInResult, friendThreadId: string) {
    const response = await app.inject({
      method: "GET",
      url: `/friend-threads/${friendThreadId}`,
      headers: auth(actor.accessToken),
    });
    expect(response.statusCode).toBe(200);
    return body<FriendThreadProjection>(response);
  }

  async function setupPair() {
    const maya = await signIn("maya@example.com", "Maya");
    const jonas = await signIn("jonas@example.com", "Jonas");
    const friendshipId = await befriend(maya, jonas, "jonas@example.com");
    await allow(maya);
    await allow(jonas);
    const sessionId = await createSession(maya);
    return { maya, jonas, friendshipId, sessionId };
  }

  async function setupActiveThread() {
    const pair = await setupPair();
    const thread = await proposeThread(
      pair.maya,
      pair.sessionId,
      "Dinner on Saturday",
      [pair.jonas.account.id],
    );
    return { ...pair, thread };
  }

  function telemetryEvents(): Record<string, unknown>[] {
    return telemetry
      .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
      .filter((event): event is Record<string, unknown> => event !== undefined);
  }

  beforeEach(async () => {
    await makeApp();
  });

  afterEach(async () => {
    await app.close();
  });

  it("FEAT-004 joining: own-agent-only confirmation, duplicate joins once, decline never joins or messages", async () => {
    const maya = await signIn("maya@example.com", "Maya");
    const jonas = await signIn("jonas@example.com", "Jonas");
    const samira = await signIn("samira@example.com", "Samira");
    const elena = await signIn("elena@example.com", "Elena");
    await befriend(maya, jonas, "jonas@example.com");
    await befriend(maya, samira, "samira@example.com");
    await allow(maya);
    await allow(jonas);
    await allow(samira);
    const sessionId = await createSession(maya);
    const thread = await proposeThread(maya, sessionId, "Dinner on Saturday", [
      jonas.account.id,
      samira.account.id,
    ]);

    // Initiating owner is confirmed at proposal; the two invitees are
    // invited and no message was sent yet.
    let participants = await listParticipants(maya, thread.id);
    const mayaRow = participants.find(
      (row) => row.accountId === maya.account.id,
    );
    const jonasRow = participants.find(
      (row) => row.accountId === jonas.account.id,
    );
    const samiraRow = participants.find(
      (row) => row.accountId === samira.account.id,
    );
    expect(mayaRow?.joiningStatus).toBe("confirmed");
    expect(jonasRow?.joiningStatus).toBe("invited");
    expect(samiraRow?.joiningStatus).toBe("invited");
    expect(await listMessages(maya, thread.id)).toHaveLength(0);

    // Only Jonas's own agent may join when Jonas confirms; Samira's
    // personal agent remains invited and sends nothing.
    const joined = await confirm(jonas, thread.id);
    expect(joined.statusCode).toBe(200);
    const joinedParticipant = body<ThreadParticipantProjection>(joined);
    expect(joinedParticipant.accountId).toBe(jonas.account.id);
    expect(joinedParticipant.joiningStatus).toBe("confirmed");
    expect(joinedParticipant.personalAgentId).not.toBe(
      samiraRow?.personalAgentId,
    );
    expect(negotiationJobs).toHaveLength(1);
    expect(negotiationJobs[0]?.trigger).toBe("join");
    participants = await listParticipants(maya, thread.id);
    expect(
      participants.find((row) => row.accountId === samira.account.id)
        ?.joiningStatus,
    ).toBe("invited");
    const afterFirstJoin = await listMessages(maya, thread.id);
    expect(afterFirstJoin.length).toBeGreaterThan(0);
    expect(
      afterFirstJoin.every(
        (message) =>
          message.senderAccountId === maya.account.id ||
          message.senderAccountId === jonas.account.id,
      ),
    ).toBe(true);
    expect(
      afterFirstJoin.some(
        (message) => message.senderAccountId === samira.account.id,
      ),
    ).toBe(false);

    // Duplicate confirmation joins once: one participant row, one
    // EVT-007 for Jonas's agent, no extra negotiation step.
    const duplicate = await confirm(jonas, thread.id);
    expect(duplicate.statusCode).toBe(200);
    expect(
      [...store.threadParticipants].filter(
        (row) =>
          row.friendThreadId === thread.id &&
          row.accountId === jonas.account.id,
      ),
    ).toHaveLength(1);
    expect(negotiationJobs).toHaveLength(1);
    const joinsForJonasAgent = telemetryEvents().filter(
      (event) =>
        event["event_name"] === "agent_joining_confirmed" &&
        (event["properties"] as Record<string, unknown>)["friendThreadId"] ===
          thread.id &&
        (event["properties"] as Record<string, unknown>)["personalAgentId"] ===
          joinedParticipant.personalAgentId,
    );
    expect(joinsForJonasAgent).toHaveLength(1);

    // An outsider cannot confirm someone else's agent (the route never
    // accepts another owner's participant id; unknown membership is 404).
    const outsider = await confirm(elena, thread.id);
    expect(outsider.statusCode).toBe(404);

    // Decline path: the declining owner's agent does not join and sends
    // no message; the thread stays pending with no negotiation step.
    await app.close();
    await makeApp();
    const pair = await setupPair();
    const declinedThread = await proposeThread(
      pair.maya,
      pair.sessionId,
      "Dinner on Sunday",
      [pair.jonas.account.id],
    );
    const declined = await decline(pair.jonas, declinedThread.id);
    expect(declined.statusCode).toBe(200);
    expect(body<ThreadParticipantProjection>(declined).joiningStatus).toBe(
      "declined",
    );
    expect(negotiationJobs).toHaveLength(0);
    expect(modelCalls).toHaveLength(0);
    expect(await listMessages(pair.maya, declinedThread.id)).toHaveLength(0);
    expect(await listMessages(pair.jonas, declinedThread.id)).toHaveLength(0);
    const declinedAgain = await decline(pair.jonas, declinedThread.id);
    expect(declinedAgain.statusCode).toBe(200);
    expect(negotiationJobs).toHaveLength(0);
    expect((await getThread(pair.maya, declinedThread.id)).status).toBe(
      "pending",
    );
  });

  it("FEAT-004 withdrawal after proposal blocks joining and prevents a first message", async () => {
    const { maya, jonas, friendshipId, thread } = await setupActiveThread();
    const withdrawn = await app.inject({
      method: "POST",
      url: `/friendships/${friendshipId}/consent-response`,
      headers: auth(jonas.accessToken),
      payload: { consentStatus: "withdrawn" },
    });
    expect(withdrawn.statusCode).toBe(200);

    const refused = await confirm(jonas, thread.id);
    expect(refused.statusCode).toBe(409);
    const participants = await listParticipants(maya, thread.id);
    const jonasRow = participants.find(
      (row) => row.accountId === jonas.account.id,
    );
    expect(jonasRow?.joiningStatus).toBe("blocked");
    expect(jonasRow?.confirmedAt).toBeUndefined();
    expect(negotiationJobs).toHaveLength(0);
    expect(modelCalls).toHaveLength(0);
    expect(await listMessages(maya, thread.id)).toHaveLength(0);
    const events = telemetryEvents();
    expect(
      events.filter(
        (event) =>
          event["event_name"] === "agent_joining_confirmed" &&
          (event["properties"] as Record<string, unknown>)["personalAgentId"] ===
            jonasRow?.personalAgentId,
      ),
    ).toHaveLength(0);
  });

  it("FEAT-004/005 add participant: prospective-only, nothing before confirm, plan reopens to proposed", async () => {
    const maya = await signIn("maya@example.com", "Maya");
    const jonas = await signIn("jonas@example.com", "Jonas");
    const elena = await signIn("elena@example.com", "Elena");
    await befriend(maya, jonas, "jonas@example.com");
    await befriend(maya, elena, "elena@example.com");
    await allow(maya);
    await allow(jonas);
    await allow(elena);
    const sessionId = await createSession(maya);
    const thread = await proposeThread(maya, sessionId, "Dinner on Saturday", [
      jonas.account.id,
    ]);
    expect((await confirm(jonas, thread.id)).statusCode).toBe(200);
    expect((await getThread(maya, thread.id)).negotiationStatus).toBe(
      "confirmed",
    );
    const preJoinMessages = await listMessages(maya, thread.id);
    expect(preJoinMessages.length).toBeGreaterThan(0);

    // Before the owner confirms an add-participant proposal, nothing is
    // sent: Elena has no thread membership, no invitation, and no message.
    const elenaBefore = await app.inject({
      method: "GET",
      url: `/friend-threads/${thread.id}`,
      headers: auth(elena.accessToken),
    });
    expect(elenaBefore.statusCode).toBe(404);

    // Confirmed C-031 adds the invitee as invited only; no negotiation
    // runs and no message is sent until Elena confirms joining.
    const jobsBeforeAdd = negotiationJobs.length;
    const callsBeforeAdd = modelCalls.length;
    const added = await app.inject({
      method: "POST",
      url: `/friend-threads/${thread.id}/participants`,
      headers: auth(maya.accessToken),
      payload: { accountId: elena.account.id },
    });
    expect(added.statusCode).toBe(201);
    expect(body<ThreadParticipantProjection>(added)).toMatchObject({
      accountId: elena.account.id,
      joiningStatus: "invited",
      controlMode: "agentActive",
    });
    expect(negotiationJobs).toHaveLength(jobsBeforeAdd);
    expect(modelCalls).toHaveLength(callsBeforeAdd);
    expect(await listMessages(elena, thread.id)).toHaveLength(0);

    // Duplicate add conflicts and creates nothing.
    const duplicate = await app.inject({
      method: "POST",
      url: `/friend-threads/${thread.id}/participants`,
      headers: auth(maya.accessToken),
      payload: { accountId: elena.account.id },
    });
    expect(duplicate.statusCode).toBe(409);

    // Joining completes -> negotiation reopens to proposed and queues a
    // join step; the new participant sees only messages after joining.
    autoRunNegotiation = false;
    const elenaJoined = await confirm(elena, thread.id);
    expect(elenaJoined.statusCode).toBe(200);
    expect(
      body<ThreadParticipantProjection>(elenaJoined).joiningStatus,
    ).toBe("confirmed");
    expect(negotiationJobs).toHaveLength(jobsBeforeAdd + 1);
    expect(negotiationJobs.at(-1)?.trigger).toBe("join");
    expect((await getThread(maya, thread.id)).negotiationStatus).toBe(
      "proposed",
    );
    expect(await listMessages(elena, thread.id)).toHaveLength(0);

    modelCalls.length = 0;
    const step = await processor.processFriendThreadNegotiation(
      negotiationJobs.at(-1) as FriendThreadNegotiationJob,
    );
    expect(["confirmed", "proposed"]).toContain(step.outcome);
    const elenaMessages = await listMessages(elena, thread.id);
    expect(elenaMessages.length).toBeGreaterThan(0);
    expect(
      elenaMessages.every(
        (message) =>
          !preJoinMessages.some((prior) => prior.id === message.id),
      ),
    ).toBe(true);
    expect(
      elenaMessages.every((message) => message.body.includes("personal agent (AI)")),
    ).toBe(true);
    // Elena's agent prompt excludes the pre-joining conversation.
    const elenaPrompt = modelCalls
      .map(
        (call) =>
          call.messages.find((message) => message.role === "system")?.content ??
          "",
      )
      .find((content) => content.includes("Elena"));
    expect(elenaPrompt).toBeTruthy();
    expect(elenaPrompt).not.toContain("Saturday afternoon works for me.");
    // Existing participants see Elena's agent's messages after joining.
    const allForMaya = await listMessages(maya, thread.id);
    expect(allForMaya.some((message) => message.senderAccountId === elena.account.id)).toBe(
      true,
    );
  });

  it("FEAT-005 confirmed plan: policy-gated negotiation, server-stamped agent headers, usage and audit", async () => {
    const { maya, jonas, thread } = await setupActiveThread();
    const joined = await confirm(jonas, thread.id);
    expect(joined.statusCode).toBe(200);
    expect(negotiationJobs).toHaveLength(1);
    expect(modelCalls).toHaveLength(2);
    expect(usageRecords).toHaveLength(2);

    const fetched = await getThread(maya, thread.id);
    expect(fetched).toMatchObject({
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
      expect(message.body).toMatch(
        /^(Maya|Jonas)'s personal agent \(AI\): /,
      );
    }
    expect(
      mayaMessages.some((message) =>
        message.body.startsWith("Maya's personal agent (AI):"),
      ),
    ).toBe(true);
    expect(
      mayaMessages.some((message) =>
        message.body.startsWith("Jonas's personal agent (AI):"),
      ),
    ).toBe(true);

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
    expect(
      audits.some((entry) => entry.summary.includes("Saturday afternoon works")),
    ).toBe(false);
  });

  it("FEAT-005 takeover pauses only the owner's agent; owner messages are distinct; return control resumes", async () => {
    const { maya, jonas, thread } = await setupActiveThread();
    autoRunNegotiation = false;
    expect((await confirm(jonas, thread.id)).statusCode).toBe(200);
    expect(negotiationJobs).toHaveLength(1);
    const job = negotiationJobs[0] as FriendThreadNegotiationJob;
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

    // Jonas's agent is still active, so Jonas cannot send as owner.
    const notTakenOver = await app.inject({
      method: "POST",
      url: `/friend-threads/${thread.id}/messages`,
      headers: auth(jonas.accessToken),
      payload: { body: "Hello" },
    });
    expect(notTakenOver.statusCode).toBe(409);

    modelCalls.length = 0;
    const paused = await processor.processFriendThreadNegotiation(job);
    expect(paused.outcome).not.toBe("confirmed");
    const pausedMessages = await listMessages(maya, thread.id);
    expect(
      pausedMessages.some(
        (message) =>
          message.senderAccountId === jonas.account.id &&
          message.senderKind === "personalAgent",
      ),
    ).toBe(true);
    expect(
      pausedMessages.some(
        (message) =>
          message.senderAccountId === maya.account.id &&
          message.senderKind === "personalAgent",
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
    const afterResume = await listMessages(maya, thread.id);
    expect(
      afterResume.some(
        (message) =>
          message.senderAccountId === maya.account.id &&
          message.senderKind === "personalAgent",
      ),
    ).toBe(true);
  });

  it("FEAT-005 cannot settle: policy escalation -> needsApproval with approval request and visible reason", async () => {
    const maya = await signIn("maya@example.com", "Maya");
    const jonas = await signIn("jonas@example.com", "Jonas");
    await befriend(maya, jonas, "jonas@example.com");
    await allow(maya, ["messaging"]);
    await allow(jonas, ["messaging"]);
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
    const thread = await proposeThread(maya, sessionId, "Dinner on Saturday", [
      jonas.account.id,
    ]);
    expect((await confirm(jonas, thread.id)).statusCode).toBe(200);

    const fetched = await getThread(maya, thread.id);
    expect(fetched.negotiationStatus).toBe("needsApproval");
    const approvals = await app.inject({
      method: "GET",
      url: "/approval-requests?status=pending",
      headers: auth(jonas.accessToken),
    });
    expect(approvals.statusCode).toBe(200);
    const requests = body<ApprovalRequestProjection[]>(approvals);
    expect(requests).toHaveLength(1);
    expect(requests[0]).toMatchObject({
      friendThreadId: thread.id,
      actionCategory: "scheduling",
      status: "pending",
    });
    const messages = await listMessages(maya, thread.id);
    expect(messages.length).toBeGreaterThan(0);
    expect(
      messages.some((message) => message.body.includes("policy")),
    ).toBe(true);
    expect(
      messages.every((message) => message.body.includes("personal agent (AI)")),
    ).toBe(true);
    const events = telemetryEvents();
    expect(
      events.filter((event) => event["event_name"] === "friend_thread_escalated"),
    ).toHaveLength(1);
    expect(
      events.filter((event) => event["event_name"] === "friend_thread_confirmed"),
    ).toHaveLength(0);
  });

  it("FEAT-005 conflicting owner instructions -> blocked with the reason visible, never confirmed", async () => {
    const { maya, jonas, thread } = await setupActiveThread();
    liveCallerImpl = async ({ messages }) => {
      modelCalls.push({ messages });
      return {
        text: BLOCKED_CONFLICT_JSON,
        finishReason: "stop",
        usage: { inputTokens: 8, outputTokens: 4 },
      };
    };
    expect((await confirm(jonas, thread.id)).statusCode).toBe(200);
    const fetched = await getThread(maya, thread.id);
    expect(fetched.negotiationStatus).toBe("blocked");
    const messages = await listMessages(maya, thread.id);
    expect(
      messages.some((message) =>
        message.body.includes("conflicting owner instructions"),
      ),
    ).toBe(true);
    expect(
      messages.every((message) => message.body.includes("personal agent (AI)")),
    ).toBe(true);
    const events = telemetryEvents();
    expect(
      events.filter((event) => event["event_name"] === "friend_thread_escalated"),
    ).toHaveLength(1);
    expect(
      events.filter((event) => event["event_name"] === "friend_thread_confirmed"),
    ).toHaveLength(0);
  });

  it("FEAT-005 refusal, timeout, and unusable output never mark a plan confirmed", async () => {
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
      expect((await confirm(jonas, thread.id)).statusCode).toBe(200);
      const fetched = await getThread(maya, thread.id);
      expect(fetched.negotiationStatus).not.toBe("confirmed");
      expect(["needsApproval", "blocked"]).toContain(
        fetched.negotiationStatus,
      );
      const messages = await listMessages(maya, thread.id);
      expect(messages.length).toBeGreaterThan(0);
      for (const message of messages) {
        expect(message.senderKind).toBe("personalAgent");
        expect(message.body).toContain("personal agent (AI)");
      }
      const events = telemetryEvents();
      expect(
        events.some(
          (event) => event["event_name"] === "friend_thread_confirmed",
        ),
      ).toBe(false);
    }
  });

  it("FEAT-005 same-participant threads stay isolated in messages, context, and outcome", async () => {
    const { maya, jonas, sessionId } = await setupActiveThread();
    const first = await proposeThread(maya, sessionId, "Saturday dinner", [
      jonas.account.id,
    ]);
    const second = await proposeThread(maya, sessionId, "Book club planning", [
      jonas.account.id,
    ]);
    liveCallerImpl = async ({ messages }) => {
      modelCalls.push({ messages });
      const prompt = messages.map((message) => message.content).join("\n");
      if (prompt.includes("Book club planning")) {
        return {
          text: BLOCKED_CONFLICT_JSON,
          finishReason: "stop",
          usage: { inputTokens: 8, outputTokens: 4 },
        };
      }
      return {
        text: CONFIRMED_JSON,
        finishReason: "stop",
        usage: { inputTokens: 20, outputTokens: 10 },
      };
    };
    expect((await confirm(jonas, first.id)).statusCode).toBe(200);
    expect((await confirm(jonas, second.id)).statusCode).toBe(200);

    expect((await getThread(maya, first.id)).negotiationStatus).toBe(
      "confirmed",
    );
    expect((await getThread(maya, second.id)).negotiationStatus).toBe(
      "blocked",
    );
    const firstMessages = await listMessages(maya, first.id);
    const secondMessages = await listMessages(maya, second.id);
    expect(firstMessages.length).toBeGreaterThan(0);
    expect(secondMessages.length).toBeGreaterThan(0);
    expect(
      firstMessages.every(
        (message) => message.friendThreadId === first.id,
      ),
    ).toBe(true);
    expect(
      secondMessages.every(
        (message) => message.friendThreadId === second.id,
      ),
    ).toBe(true);
    expect(
      firstMessages.some((message) =>
        secondMessages.some((other) => other.id === message.id),
      ),
    ).toBe(false);
    expect(secondMessages.some((message) => message.body.includes("Saturday dinner"))).toBe(
      false,
    );
    for (const call of modelCalls) {
      const prompt = call.messages.map((message) => message.content).join("\n");
      const hasDinner = prompt.includes("Saturday dinner");
      const hasBook = prompt.includes("Book club planning");
      expect(hasDinner && hasBook).toBe(false);
      expect(hasDinner || hasBook).toBe(true);
    }
  });

  it("FEAT-005 mid-thread withdrawal stops that agent's messages and hides later messages from that owner", async () => {
    const maya = await signIn("maya@example.com", "Maya");
    const jonas = await signIn("jonas@example.com", "Jonas");
    const elena = await signIn("elena@example.com", "Elena");
    const friendshipId = await befriend(maya, jonas, "jonas@example.com");
    await befriend(maya, elena, "elena@example.com");
    await allow(maya);
    await allow(jonas);
    await allow(elena);
    const sessionId = await createSession(maya);
    const thread = await proposeThread(maya, sessionId, "Dinner on Saturday", [
      jonas.account.id,
      elena.account.id,
    ]);
    expect((await confirm(jonas, thread.id)).statusCode).toBe(200);
    expect((await confirm(elena, thread.id)).statusCode).toBe(200);
    const beforeWithdrawal = await listMessages(jonas, thread.id);
    expect(beforeWithdrawal.length).toBeGreaterThan(0);
    const usageBefore = usageRecords.length;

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
    expect(["confirmed", "needsApproval", "blocked", "proposed"]).toContain(
      outcome.outcome,
    );
    const afterWithdrawalForJonas = await listMessages(jonas, thread.id);
    const priorIds = new Set(beforeWithdrawal.map((message) => message.id));
    expect(
      afterWithdrawalForJonas.every((message) => priorIds.has(message.id)),
    ).toBe(true);
    expect(
      afterWithdrawalForJonas.some(
        (message) => message.senderAccountId === jonas.account.id &&
          message.createdAt > beforeWithdrawal.at(-1)!.createdAt,
      ),
    ).toBe(false);
    const newUsage = usageRecords.slice(usageBefore);
    expect(
      newUsage.some((record) => record.accountId === jonas.account.id),
    ).toBe(false);
    // Maya and Elena remain active: the post-withdrawal step creates new
    // messages for the remaining quorum, but none from Jonas's agent.
    const cutoff = Date.parse(beforeWithdrawal.at(-1)!.createdAt);
    const createdAfter = [...store.threadMessages.values()].filter(
      (message) =>
        message.friendThreadId === thread.id &&
        message.createdAt.getTime() > cutoff,
    );
    expect(createdAfter.length).toBeGreaterThan(0);
    expect(
      createdAfter.some((message) => message.senderAccountId === jonas.account.id),
    ).toBe(false);
  });

  it("telemetry: EVT-006..010/014/015 are schema-valid in-flow and carry ids only (no message content or identity)", async () => {
    const maya = await signIn("maya@example.com", "Maya Secretname");
    const jonas = await signIn("jonas@example.com", "Jonas");
    const elena = await signIn("elena@example.com", "Elena");
    await befriend(maya, jonas, "jonas@example.com");
    await befriend(maya, elena, "elena@example.com");
    await allow(maya);
    await allow(jonas);
    await allow(elena, ["messaging"]);

    const sessionId = await createSession(maya);
    const confirmedThread = await proposeThread(
      maya,
      sessionId,
      "Secret dinner purpose",
      [jonas.account.id],
    );
    expect((await confirm(jonas, confirmedThread.id)).statusCode).toBe(200);

    // Escalated thread emits EVT-010.
    const approvalRule = await app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(elena.accessToken),
      payload: {
        actionCategory: "scheduling",
        scopeType: "allFriends",
        effect: "approvalRequired",
      },
    });
    expect(approvalRule.statusCode).toBe(201);
    const escalatedThread = await proposeThread(
      maya,
      sessionId,
      "Secret approval purpose",
      [elena.account.id],
    );
    expect((await confirm(elena, escalatedThread.id)).statusCode).toBe(200);

    // EVT-014 is emitted when a personal-agent message without the
    // server-stamped header is shielded on read.
    const mayaAgent = [...store.personalAgents.values()].find(
      (agent) => agent.accountId === maya.account.id,
    );
    await store.insertThreadMessage({
      id: "gate3-malformed-disclosure",
      friendThreadId: confirmedThread.id,
      senderKind: "personalAgent",
      senderAccountId: maya.account.id,
      senderPersonalAgentId: mayaAgent?.id ?? "missing-agent",
      body: "unlabelled body text secret",
      createdAt: new Date(Date.now() + 60_000),
    });
    await listMessages(maya, confirmedThread.id);

    const events = telemetryEvents();
    const names = new Set(events.map((event) => event["event_name"]));
    for (const expected of [
      "friend_thread_proposed",
      "agent_joining_confirmed",
      "agent_message_sent",
      "friend_thread_confirmed",
      "friend_thread_escalated",
      "disclosure_failure_confirmed",
      "model_step_completed",
    ]) {
      expect(names.has(expected), `missing ${expected}`).toBe(true);
    }
    const expectedProperties: Record<string, string[]> = {
      friend_thread_proposed: ["friendThreadId", "ownerSessionId"],
      agent_joining_confirmed: ["friendThreadId", "personalAgentId"],
      agent_message_sent: [
        "friendThreadId",
        "threadMessageId",
        "personalAgentId",
      ],
      friend_thread_confirmed: ["friendThreadId"],
      friend_thread_escalated: ["friendThreadId"],
      disclosure_failure_confirmed: ["friendThreadId", "threadMessageId"],
      model_step_completed: [
        "featureId",
        "modelUsageRecordId",
        "correlation_id",
        "latency_ms",
      ],
    };
    for (const event of events) {
      const sink: TelemetryLogger & { records: unknown[] } = {
        records: [],
        info(object: Record<string, unknown>) {
          this.records.push(object);
        },
      };
      // Re-dispatch through the validating dispatcher: schema, common
      // properties, or content-exclusion violations throw here.
      dispatchTelemetryEvent(sink, event);
      const eventName = event["event_name"] as string;
      if (!(eventName in expectedProperties)) continue;
      const properties = event["properties"] as Record<string, unknown>;
      expect(Object.keys(properties).sort()).toEqual(
        [...(expectedProperties[eventName] ?? [])].sort(),
      );
    }
    const serialized = JSON.stringify(events);
    for (const forbidden of [
      "Secret dinner purpose",
      "Secret approval purpose",
      "Saturday afternoon works",
      "unlabelled body text secret",
      "Maya Secretname",
      "@example.com",
      "test-key",
    ]) {
      expect(serialized).not.toContain(forbidden);
    }
  });

  it("auth boundary: every C-023..C-031 route rejects missing or tampered bearer tokens without side effects", async () => {
    const routes: {
      method: "GET" | "POST" | "PATCH";
      url: string;
      payload?: Record<string, unknown>;
    }[] = [
      {
        method: "POST",
        url: "/friend-threads",
        payload: {
          ownerSessionId: "session-x",
          purpose: "Dinner",
          participantAccountIds: ["friend-x"],
        },
      },
      { method: "GET", url: "/friend-threads" },
      { method: "GET", url: "/friend-threads/thread-x" },
      { method: "GET", url: "/friend-threads/thread-x/participants" },
      { method: "GET", url: "/friend-threads/thread-x/messages" },
      {
        method: "POST",
        url: "/friend-threads/thread-x/joining-decision",
        payload: { joiningStatus: "confirmed" },
      },
      {
        method: "POST",
        url: "/friend-threads/thread-x/messages",
        payload: { body: "Hello" },
      },
      {
        method: "PATCH",
        url: "/friend-threads/thread-x/participants/me/control-mode",
        payload: { controlMode: "ownerTakeover" },
      },
      {
        method: "POST",
        url: "/friend-threads/thread-x/participants",
        payload: { accountId: "friend-x" },
      },
    ];
    const tampered = tamperToken(
      firebase.tokenFor("maya@example.com", { name: "Maya" }),
    );
    for (const route of routes) {
      for (const headers of [
        {},
        { authorization: `Bearer ${tampered}` },
      ]) {
        const response = await app.inject({
          method: route.method,
          url: route.url,
          ...(headers.authorization ? { headers } : {}),
          ...(route.payload ? { payload: route.payload } : {}),
        });
        expect(
          response.statusCode,
          `${route.method} ${route.url} without a valid token`,
        ).toBe(401);
      }
    }
    expect([...store.accounts.values()]).toHaveLength(0);
    expect([...store.friendThreads.values()]).toHaveLength(0);
    expect(store.threadParticipants).toHaveLength(0);
  });

  it("NFR-003 latency sanity: C-023..C-031 operations and a negotiation step stay inside budget", async () => {
    const timings: string[] = [];
    async function timed<T>(
      label: string,
      run: () => Promise<T>,
      statusOf: (value: T) => number,
      budgetMs: number,
    ): Promise<T> {
      const start = performance.now();
      const value = await run();
      const elapsed = performance.now() - start;
      timings.push(`${label}=${elapsed.toFixed(1)}ms`);
      expect(statusOf(value), label).toBeLessThan(300);
      expect(elapsed, timings.join(", ")).toBeLessThan(budgetMs);
      return value;
    }

    const maya = await signIn("maya@example.com", "Maya");
    const jonas = await signIn("jonas@example.com", "Jonas");
    await befriend(maya, jonas, "jonas@example.com");
    await allow(maya);
    await allow(jonas);
    const sessionId = await createSession(maya);

    const thread = await timed(
      "create-thread",
      () => propose(maya, sessionId, "Dinner on Saturday", [jonas.account.id]),
      (response) => response.statusCode,
      800,
    ).then((response) => body<FriendThreadProjection>(response));

    await timed(
      "list-participants",
      () =>
        app.inject({
          method: "GET",
          url: `/friend-threads/${thread.id}/participants`,
          headers: auth(maya.accessToken),
        }),
      (response) => response.statusCode,
      800,
    );
    await timed(
      "confirm-joining-negotiation",
      () => confirm(jonas, thread.id),
      (response) => response.statusCode,
      5_000,
    );
    await timed(
      "list-messages",
      () =>
        app.inject({
          method: "GET",
          url: `/friend-threads/${thread.id}/messages`,
          headers: auth(maya.accessToken),
        }),
      (response) => response.statusCode,
      800,
    );
    await timed(
      "takeover",
      () =>
        app.inject({
          method: "PATCH",
          url: `/friend-threads/${thread.id}/participants/me/control-mode`,
          headers: auth(maya.accessToken),
          payload: { controlMode: "ownerTakeover" },
        }),
      (response) => response.statusCode,
      800,
    );
    await timed(
      "owner-message",
      () =>
        app.inject({
          method: "POST",
          url: `/friend-threads/${thread.id}/messages`,
          headers: auth(maya.accessToken),
          payload: { body: "Let's do Sunday instead." },
        }),
      (response) => response.statusCode,
      800,
    );
    await timed(
      "return-control-negotiation",
      () =>
        app.inject({
          method: "PATCH",
          url: `/friend-threads/${thread.id}/participants/me/control-mode`,
          headers: auth(maya.accessToken),
          payload: { controlMode: "agentActive" },
        }),
      (response) => response.statusCode,
      5_000,
    );
  });
});
