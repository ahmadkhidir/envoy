import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { buildApp } from "../../server.js";
import { createLogger } from "../../shared/logger.js";
import {
  createModelGateway,
  createPinnedLiveModelGateway,
  ModelGatewayError,
  type LiveModelCaller,
  type ModelUsageRecord,
} from "../../model-gateway/model-gateway.js";
import { createTestFirebase, type TestFirebaseHarness } from "../../../test/helpers/firebase.js";
import { createSessionTurnProcessor, type SessionTurnJob } from "../orchestrator/session-turn.js";
import { createRetrieval } from "../retrieval/retrieval.js";
import { createCoreService } from "./core-service.js";
import { InMemoryCoreStore } from "./in-memory-repository.js";
import type {
  ApprovalRequestProjection,
  ConfirmedMemoryProjection,
  OwnerSessionProjection,
  PolicyRuleProjection,
  ResponseDesignProjection,
  SessionMessageProjection,
} from "./projections.js";

/**
 * Phase 2 owner-control surface (C-017..C-022, C-032..C-043;
 * FEAT-003/006/007/010) over the in-memory store with locally signed
 * Firebase tokens. The queued session turn runs the real orchestrator
 * processor in-process (the pg-boss boundary, exactly as the worker
 * consumes it) with the model transport stubbed only at the AI SDK
 * boundary (`liveCaller`). No live provider or database is touched.
 */

interface SignInResult {
  accessToken: string;
  account: { id: string; email: string; displayName: string };
}

function body<T>(response: { json(): unknown }): T {
  return response.json() as T;
}

const ANSWER_TEXT = "Here is the answer from your personal agent.";

describe("phase 2 owner control (FEAT-003/006/007/010)", () => {
  let store: InMemoryCoreStore;
  let app: ReturnType<typeof buildApp>;
  let firebase: TestFirebaseHarness;
  let telemetry: Record<string, unknown>[];
  let jobs: SessionTurnJob[];
  let usageRecords: ModelUsageRecord[];
  let modelCalls: { messages: { role: string; content: string }[] }[];
  let processor: ReturnType<typeof createSessionTurnProcessor>;
  let liveCallerImpl: LiveModelCaller;

  async function makeApp() {
    store = new InMemoryCoreStore();
    telemetry = [];
    jobs = [];
    usageRecords = [];
    modelCalls = [];
    firebase = createTestFirebase();
    let sequence = 0;
    const createId = () => `id-${++sequence}`;
    const telemetryLogger = {
      info: (object: Record<string, unknown>) => {
        telemetry.push(object);
      },
    };
    liveCallerImpl = async ({ messages }) => {
      modelCalls.push({ messages });
      return {
        text: ANSWER_TEXT,
        finishReason: "stop",
        usage: { inputTokens: 10, outputTokens: 5 },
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
    });
    processor = createSessionTurnProcessor({
      store,
      retrieval: createRetrieval(store),
      gateway,
      telemetryLogger,
      createId,
      now: () => new Date(),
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
      submitSessionTurn: async (job) => {
        jobs.push(job);
        await processor.processOwnerSessionTurn(job);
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

  async function createSession(token: string): Promise<OwnerSessionProjection> {
    const response = await app.inject({
      method: "POST",
      url: "/owner-sessions",
      headers: auth(token),
    });
    expect(response.statusCode).toBe(201);
    return body<OwnerSessionProjection>(response);
  }

  async function sendMessage(
    token: string,
    ownerSessionId: string,
    text: string,
  ) {
    return app.inject({
      method: "POST",
      url: `/owner-sessions/${ownerSessionId}/messages`,
      headers: auth(token),
      payload: { body: text },
    });
  }

  async function listMessages(
    token: string,
    ownerSessionId: string,
  ): Promise<SessionMessageProjection[]> {
    const response = await app.inject({
      method: "GET",
      url: `/owner-sessions/${ownerSessionId}/messages`,
      headers: auth(token),
    });
    expect(response.statusCode).toBe(200);
    return body<SessionMessageProjection[]>(response);
  }

  async function befriend(maya: SignInResult, jonas: SignInResult) {
    const invited = await app.inject({
      method: "POST",
      url: "/friendships",
      headers: auth(maya.accessToken),
      payload: { email: "jonas@example.com" },
    });
    expect(invited.statusCode).toBe(201);
    const friendship = body<{ id: string }>(invited);
    const accepted = await app.inject({
      method: "POST",
      url: `/friendships/${friendship.id}/consent-response`,
      headers: auth(jonas.accessToken),
      payload: { consentStatus: "consented" },
    });
    expect(accepted.statusCode).toBe(200);
  }

  async function createRule(
    token: string,
    payload: Record<string, unknown>,
  ) {
    return app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(token),
      payload,
    });
  }

  beforeEach(async () => {
    await makeApp();
  });

  afterEach(async () => {
    await app.close();
  });

  describe("owner sessions (C-017..C-022, FEAT-003)", () => {
    it("creates, lists, and reads sessions scoped to the owner", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      const session = await createSession(maya.accessToken);
      expect(session).toMatchObject({
        accountId: maya.account.id,
        status: "active",
      });

      const fetched = await app.inject({
        method: "GET",
        url: `/owner-sessions/${session.id}`,
        headers: auth(maya.accessToken),
      });
      expect(fetched.statusCode).toBe(200);

      const other = await app.inject({
        method: "GET",
        url: `/owner-sessions/${session.id}`,
        headers: auth(jonas.accessToken),
      });
      expect(other.statusCode).toBe(404);

      const jonasList = await app.inject({
        method: "GET",
        url: "/owner-sessions",
        headers: auth(jonas.accessToken),
      });
      expect(body<unknown[]>(jonasList)).toHaveLength(0);
    });

    it("send returns 202 for the owner message and the agent reply lands via C-020", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const session = await createSession(maya.accessToken);
      const sent = await sendMessage(
        maya.accessToken,
        session.id,
        "What should I cook tonight?",
      );
      expect(sent.statusCode).toBe(202);
      const ownerMessage = body<SessionMessageProjection>(sent);
      expect(ownerMessage).toMatchObject({
        senderKind: "owner",
        body: "What should I cook tonight?",
      });
      expect(ownerMessage).not.toHaveProperty("senderPersonalAgentId");

      const messages = await listMessages(maya.accessToken, session.id);
      expect(messages.map((m) => m.senderKind)).toEqual(["owner", "personalAgent"]);
      expect(messages[1]?.body).toBe(ANSWER_TEXT);
      expect(messages[1]?.senderPersonalAgentId).toBeTruthy();
      expect(jobs).toHaveLength(1);
      expect(usageRecords).toHaveLength(1);
      expect(usageRecords[0]).toMatchObject({
        featureId: "FEAT-003",
        provider: "opencode-go",
        modelVersion: "muse-ember-1.1",
        ownerSessionId: session.id,
      });
    });

    it("search returns current-session matches only, never another session's", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const first = await createSession(maya.accessToken);
      const second = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, first.id, "banana smoothie recipe please");
      await sendMessage(maya.accessToken, second.id, "unrelated question about trains");

      const probe = await app.inject({
        method: "GET",
        url: `/owner-sessions/${second.id}/search?query=banana`,
        headers: auth(maya.accessToken),
      });
      expect(probe.statusCode).toBe(200);
      expect(body<unknown[]>(probe)).toHaveLength(0);

      const hit = await app.inject({
        method: "GET",
        url: `/owner-sessions/${first.id}/search?query=BANANA`,
        headers: auth(maya.accessToken),
      });
      expect(hit.statusCode).toBe(200);
      const hits = body<SessionMessageProjection[]>(hit);
      expect(hits).toHaveLength(1);
      expect(hits[0]?.ownerSessionId).toBe(first.id);
    });

    it("refuses a turn in a closed session with 409", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const session = await createSession(maya.accessToken);
      const stored = store.ownerSessions.get(session.id);
      if (stored) stored.status = "closed";
      const sent = await sendMessage(maya.accessToken, session.id, "hello again");
      expect(sent.statusCode).toBe(409);
    });

    it("duplicate queue delivery is idempotent: one model call, one reply", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const session = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, session.id, "hello there");
      const job = jobs[0] as SessionTurnJob;
      const again = await processor.processOwnerSessionTurn(job);
      expect(again.outcome).toBe("duplicate");
      expect(modelCalls).toHaveLength(1);
      const messages = await listMessages(maya.accessToken, session.id);
      expect(messages.filter((m) => m.senderKind === "personalAgent")).toHaveLength(1);
    });
  });

  describe("retrieval boundary and fallbacks (FEAT-003)", () => {
    it("model context carries confirmed memory and response design, never other-session messages", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const memory = await app.inject({
        method: "POST",
        url: "/confirmed-memory",
        headers: auth(maya.accessToken),
        payload: { label: "Favourite drink", detailText: "jasmine tea" },
      });
      expect(memory.statusCode).toBe(201);
      const design = await app.inject({
        method: "PUT",
        url: "/response-design",
        headers: auth(maya.accessToken),
        payload: { instructionText: "Be brief and warm." },
      });
      expect(design.statusCode).toBe(200);

      const other = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, other.id, "my other-session secret is quokka");
      modelCalls.length = 0;

      const current = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, current.id, "What is my favourite drink?");
      const contextText = (modelCalls.at(-1)?.messages ?? [])
        .map((m) => m.content)
        .join("\n");
      expect(contextText).toContain("jasmine tea");
      expect(contextText).toContain("Be brief and warm.");
      expect(contextText).toContain("What is my favourite drink?");
      expect(contextText).not.toContain("quokka");
    });

    it("model failure persists the plain-language fallback and invents nothing", async () => {
      liveCallerImpl = async () => ({
        text: "",
        finishReason: "stop",
        usage: { inputTokens: 3, outputTokens: 0 },
      });
      const maya = await signIn("maya@example.com", "Maya");
      const session = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, session.id, "please summarise my notes");
      const messages = await listMessages(maya.accessToken, session.id);
      const reply = messages.at(-1);
      expect(reply?.senderKind).toBe("personalAgent");
      expect(reply?.body).toContain("couldn't answer that just now");
      expect(reply?.body).toContain("rephrasing");
      // No thread proposed, no memory invented, no approval fabricated.
      expect([...store.confirmedMemories.values()]).toHaveLength(0);
      expect([...store.approvalRequests.values()]).toHaveLength(0);
      expect([...store.friendThreads.values()]).toHaveLength(0);
    });

    it("missing model key fails fast with a named config error, never a fake gateway", () => {
      expect(() =>
        createPinnedLiveModelGateway({
          apiKey: undefined,
          recorder: { recordUsage: async () => undefined },
        }),
      ).toThrowError(ModelGatewayError);
      try {
        createPinnedLiveModelGateway({
          apiKey: "  ",
          recorder: { recordUsage: async () => undefined },
        });
        expect.unreachable();
      } catch (error) {
        expect(error).toBeInstanceOf(ModelGatewayError);
        expect((error as ModelGatewayError).kind).toBe("config");
        expect((error as Error).message).toContain("OPENCODE_GO_API_KEY");
      }
    });
  });

  describe("policy rules and response design (C-032..C-036, FEAT-006)", () => {
    it("validates scope shape and scope targets on create", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      await befriend(maya, jonas);

      const friendWithoutTarget = await createRule(maya.accessToken, {
        actionCategory: "messaging",
        scopeType: "friend",
        effect: "allow",
      });
      expect(friendWithoutTarget.statusCode).toBe(400);

      const wideWithTarget = await createRule(maya.accessToken, {
        actionCategory: "messaging",
        scopeType: "allFriends",
        scopeAccountId: jonas.account.id,
        effect: "allow",
      });
      expect(wideWithTarget.statusCode).toBe(400);

      const unknownGroup = await createRule(maya.accessToken, {
        actionCategory: "scheduling",
        scopeType: "friendGroup",
        scopeFriendGroupId: "no-such-group",
        effect: "allow",
      });
      expect(unknownGroup.statusCode).toBe(404);

      const created = await createRule(maya.accessToken, {
        actionCategory: "messaging",
        scopeType: "friend",
        scopeAccountId: jonas.account.id,
        effect: "deny",
      });
      expect(created.statusCode).toBe(201);
      expect(body<PolicyRuleProjection>(created)).toMatchObject({
        scopeType: "friend",
        scopeAccountId: jonas.account.id,
        effect: "deny",
      });
      expect(body<PolicyRuleProjection>(created)).not.toHaveProperty("scopeFriendGroupId");
    });

    it("updates a rule and keeps reads owner-scoped", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      const created = await createRule(maya.accessToken, {
        actionCategory: "scheduling",
        scopeType: "allFriends",
        effect: "deny",
      });
      expect(created.statusCode).toBe(201);
      const ruleId = body<PolicyRuleProjection>(created).id;

      const patched = await app.inject({
        method: "PATCH",
        url: `/policy-rules/${ruleId}`,
        headers: auth(maya.accessToken),
        payload: { effect: "allow" },
      });
      expect(patched.statusCode).toBe(200);
      expect(body<PolicyRuleProjection>(patched).effect).toBe("allow");

      const foreign = await app.inject({
        method: "PATCH",
        url: `/policy-rules/${ruleId}`,
        headers: auth(jonas.accessToken),
        payload: { effect: "deny" },
      });
      expect(foreign.statusCode).toBe(404);
    });

    it("response design: 404 before set, then exactly one record across puts", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const before = await app.inject({
        method: "GET",
        url: "/response-design",
        headers: auth(maya.accessToken),
      });
      expect(before.statusCode).toBe(404);

      const first = await app.inject({
        method: "PUT",
        url: "/response-design",
        headers: auth(maya.accessToken),
        payload: { instructionText: "Short answers, please." },
      });
      expect(first.statusCode).toBe(200);
      const second = await app.inject({
        method: "PUT",
        url: "/response-design",
        headers: auth(maya.accessToken),
        payload: { instructionText: "Warm and short answers, please." },
      });
      expect(second.statusCode).toBe(200);
      expect(body<ResponseDesignProjection>(second).id).toBe(
        body<ResponseDesignProjection>(first).id,
      );
      expect(body<ResponseDesignProjection>(second).instructionText).toBe(
        "Warm and short answers, please.",
      );
      expect([...store.responseDesigns.values()]).toHaveLength(1);
    });

    it("policy gate declines a denied category with an explanation and no model call", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const rule = await createRule(maya.accessToken, {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "deny",
      });
      expect(rule.statusCode).toBe(201);
      const session = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, session.id, "buy a train ticket please");
      const messages = await listMessages(maya.accessToken, session.id);
      expect(messages.at(-1)?.body).toContain("conflicts with a policy rule you set");
      expect(modelCalls).toHaveLength(0);
    });

    it("deny-by-default: no permitting rule means the agent does not act", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const session = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, session.id, "message Ana about dinner");
      const messages = await listMessages(maya.accessToken, session.id);
      expect(messages.at(-1)?.body).toContain("don't have a policy rule");
      expect(modelCalls).toHaveLength(0);
    });

    it("narrower friend allow wins over wider deny in the session-turn gate", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      await befriend(maya, jonas);
      await createRule(maya.accessToken, {
        actionCategory: "messaging",
        scopeType: "allFriends",
        effect: "deny",
      });
      await createRule(maya.accessToken, {
        actionCategory: "messaging",
        scopeType: "friend",
        scopeAccountId: jonas.account.id,
        effect: "allow",
      });
      const session = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, session.id, "message Jonas about the flights");
      const messages = await listMessages(maya.accessToken, session.id);
      expect(messages.at(-1)?.body).toBe(ANSWER_TEXT);
      expect(modelCalls).toHaveLength(1);
    });
  });

  describe("approvals (C-041..C-043, FEAT-007)", () => {
    it("approval-required policy creates a real request; decision records once with audit and EVT-012", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      await createRule(maya.accessToken, {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "approvalRequired",
      });
      const session = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, session.id, "buy a birthday gift for Sam");
      const messages = await listMessages(maya.accessToken, session.id);
      expect(messages.at(-1)?.body).toContain("approval request");
      expect(modelCalls).toHaveLength(0);

      const listed = await app.inject({
        method: "GET",
        url: "/approval-requests?status=pending",
        headers: auth(maya.accessToken),
      });
      expect(listed.statusCode).toBe(200);
      const requests = body<ApprovalRequestProjection[]>(listed);
      expect(requests).toHaveLength(1);
      expect(requests[0]).toMatchObject({
        status: "pending",
        actionCategory: "purchases",
        actionType: "purchase",
        ownerSessionId: session.id,
        requesterDisplayName: "Maya",
      });
      expect(requests[0]).not.toHaveProperty("approvalReason");
      const approvalId = (requests[0] as ApprovalRequestProjection).id;

      const decided = await app.inject({
        method: "POST",
        url: `/approval-requests/${approvalId}/decision`,
        headers: auth(maya.accessToken),
        payload: { status: "approved" },
      });
      expect(decided.statusCode).toBe(200);
      const decidedBody = body<ApprovalRequestProjection>(decided);
      expect(decidedBody.status).toBe("approved");
      expect(decidedBody.decidedAt).toBeTruthy();
      expect(decidedBody.requesterDisplayName).toBe("Maya");
      expect(decidedBody).not.toHaveProperty("approvalReason");

      const audit = [...store.actionLogEntries.values()].find(
        (entry) =>
          entry.approvalRequestId === approvalId && entry.actorKind === "owner",
      );
      expect(audit?.actorKind).toBe("owner");
      expect(audit?.summary).not.toContain("birthday gift");

      const again = await app.inject({
        method: "POST",
        url: `/approval-requests/${approvalId}/decision`,
        headers: auth(maya.accessToken),
        payload: { status: "denied" },
      });
      expect(again.statusCode).toBe(409);
      const stored = store.approvalRequests.get(approvalId);
      expect(stored?.status).toBe("approved");

      const events = telemetry
        .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
        .filter((event) => event !== undefined);
      const decidedEvent = events.find(
        (event) => event["event_name"] === "approval_decided",
      );
      expect(decidedEvent?.["properties"]).toEqual({
        approvalRequestId: approvalId,
        decision: "approved",
      });
    });

    it("a purchase above the spend limit requires approval even under an allow rule", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const limited = await app.inject({
        method: "PATCH",
        url: "/me",
        headers: auth(maya.accessToken),
        payload: { spendLimitMinor: 1000, spendCurrency: "USD" },
      });
      expect(limited.statusCode).toBe(200);
      await createRule(maya.accessToken, {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "allow",
      });
      const session = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, session.id, "buy a bike for $500");
      expect(modelCalls).toHaveLength(0);
      const requests = [...store.approvalRequests.values()];
      expect(requests).toHaveLength(1);
      expect(requests[0]).toMatchObject({
        amountMinor: 50_000,
        amountCurrency: "USD",
        approvalReason: "overSpendLimit",
        status: "pending",
      });
      const listed = await app.inject({
        method: "GET",
        url: "/approval-requests?status=pending",
        headers: auth(maya.accessToken),
      });
      expect(listed.statusCode).toBe(200);
      const projected = body<ApprovalRequestProjection[]>(listed);
      expect(projected).toHaveLength(1);
      expect(projected[0]).toMatchObject({
        approvalReason: "overSpendLimit",
        requesterDisplayName: "Maya",
      });
    });

    it("contract gate sets approvalReason contract on the created request", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      await createRule(maya.accessToken, {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "allow",
      });
      const session = await createSession(maya.accessToken);
      await sendMessage(
        maya.accessToken,
        session.id,
        "sign the contract with the venue",
      );
      const listed = await app.inject({
        method: "GET",
        url: "/approval-requests?status=pending",
        headers: auth(maya.accessToken),
      });
      expect(listed.statusCode).toBe(200);
      const requests = body<ApprovalRequestProjection[]>(listed);
      expect(requests).toHaveLength(1);
      const request = requests[0] as ApprovalRequestProjection;
      expect(request).toMatchObject({
        actionType: "contract",
        approvalReason: "contract",
        requesterDisplayName: "Maya",
      });
      const fetched = await app.inject({
        method: "GET",
        url: `/approval-requests/${request.id}`,
        headers: auth(maya.accessToken),
      });
      expect(fetched.statusCode).toBe(200);
      expect(body<ApprovalRequestProjection>(fetched)).toMatchObject({
        approvalReason: "contract",
        requesterDisplayName: "Maya",
      });
      const decided = await app.inject({
        method: "POST",
        url: `/approval-requests/${request.id}/decision`,
        headers: auth(maya.accessToken),
        payload: { status: "denied" },
      });
      expect(decided.statusCode).toBe(200);
      expect(body<ApprovalRequestProjection>(decided)).toMatchObject({
        approvalReason: "contract",
        requesterDisplayName: "Maya",
        status: "denied",
      });
    });

    it("high-risk action gate sets approvalReason highRisk", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      await createRule(maya.accessToken, {
        actionCategory: "scheduling",
        scopeType: "allFriends",
        effect: "allow",
      });
      const agent = [...store.personalAgents.values()].find(
        (row) => row.accountId === maya.account.id,
      );
      store.connectedAccounts.set("conn-high-risk", {
        id: "conn-high-risk",
        accountId: maya.account.id,
        provider: "google",
        providerAccountLabel: "maya@example.com",
        externalAccountId: "google-sub",
        secretReference: "secret-high-risk",
        status: "connected",
        connectedAt: new Date(),
        revokedAt: null,
        updatedAt: new Date(),
      });
      expect(agent).toBeTruthy();
      liveCallerImpl = async ({ messages }) => {
        modelCalls.push({ messages });
        return {
          text: JSON.stringify({
            actionType: "calendarCreate",
            targetSummary: "Book a dentist appointment for Saturday",
            parameters: {
              summary: "Dentist appointment",
              start: "2026-12-26T10:00:00.000Z",
              end: "2026-12-26T11:00:00.000Z",
            },
            requiresApproval: true,
          }),
          finishReason: "stop",
          usage: { inputTokens: 10, outputTokens: 10 },
        };
      };
      const session = await createSession(maya.accessToken);
      await sendMessage(
        maya.accessToken,
        session.id,
        "book a dentist appointment for Saturday",
      );
      const listed = await app.inject({
        method: "GET",
        url: "/approval-requests?status=pending",
        headers: auth(maya.accessToken),
      });
      expect(listed.statusCode).toBe(200);
      const requests = body<ApprovalRequestProjection[]>(listed);
      expect(requests).toHaveLength(1);
      expect(requests[0]).toMatchObject({
        approvalReason: "highRisk",
        requesterDisplayName: "Maya",
        actionType: "calendar",
      });
    });

    it("requester display names stay owner-scoped and missing accounts fail closed", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      for (const owner of [maya, jonas]) {
        await createRule(owner.accessToken, {
          actionCategory: "purchases",
          scopeType: "allFriends",
          effect: "approvalRequired",
        });
        const session = await createSession(owner.accessToken);
        await sendMessage(owner.accessToken, session.id, "buy concert tickets");
      }
      const mayaList = body<ApprovalRequestProjection[]>(
        await app.inject({
          method: "GET",
          url: "/approval-requests",
          headers: auth(maya.accessToken),
        }),
      );
      const jonasList = body<ApprovalRequestProjection[]>(
        await app.inject({
          method: "GET",
          url: "/approval-requests",
          headers: auth(jonas.accessToken),
        }),
      );
      expect(mayaList).toHaveLength(1);
      expect(jonasList).toHaveLength(1);
      expect(mayaList[0]?.requesterDisplayName).toBe("Maya");
      expect(jonasList[0]?.requesterDisplayName).toBe("Jonas");

      const mayaAgent = [...store.personalAgents.values()].find(
        (row) => row.accountId === maya.account.id,
      );
      expect(
        await store.findPersonalAgentOwnerDisplayName(
          mayaAgent?.id as string,
          jonas.account.id,
        ),
      ).toBeNull();

      // A broken requester reference fails closed with a structured 500
      // instead of crashing or serving a missing required display name.
      const stored = [...store.approvalRequests.values()].find(
        (row) => row.accountId === maya.account.id,
      );
      if (stored) stored.personalAgentId = "missing-personal-agent";
      const broken = await app.inject({
        method: "GET",
        url: "/approval-requests",
        headers: auth(maya.accessToken),
      });
      expect(broken.statusCode).toBe(500);
      expect(body<{ code: string }>(broken).code).toBe("internal_error");
      const health = await app.inject({ method: "GET", url: "/healthz" });
      expect(health.statusCode).toBe(200);
    });

    it("approval reads are owner-scoped and pending is not a decision", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      await createRule(maya.accessToken, {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "approvalRequired",
      });
      const session = await createSession(maya.accessToken);
      await sendMessage(maya.accessToken, session.id, "buy concert tickets");
      const approvalId = [...store.approvalRequests.values()][0]?.id as string;

      const foreign = await app.inject({
        method: "GET",
        url: `/approval-requests/${approvalId}`,
        headers: auth(jonas.accessToken),
      });
      expect(foreign.statusCode).toBe(404);

      const bogusFilter = await app.inject({
        method: "GET",
        url: "/approval-requests?status=bogus",
        headers: auth(maya.accessToken),
      });
      expect(bogusFilter.statusCode).toBe(200);
      expect(body<unknown[]>(bogusFilter)).toHaveLength(0);

      const pendingDecision = await app.inject({
        method: "POST",
        url: `/approval-requests/${approvalId}/decision`,
        headers: auth(maya.accessToken),
        payload: { status: "pending" },
      });
      expect(pendingDecision.statusCode).toBe(400);
      expect(store.approvalRequests.get(approvalId)?.status).toBe("pending");
    });
  });

  describe("confirmed memory (C-037..C-040, FEAT-010)", () => {
    it("create, correct, empty-correction refusal, and delete take effect for later sessions", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const session = await createSession(maya.accessToken);
      const created = await app.inject({
        method: "POST",
        url: "/confirmed-memory",
        headers: auth(maya.accessToken),
        payload: {
          label: "Allergy",
          detailText: "peanut allergy",
          sourceOwnerSessionId: session.id,
        },
      });
      expect(created.statusCode).toBe(201);
      const memory = body<ConfirmedMemoryProjection>(created);
      expect(memory).toMatchObject({ status: "active", detailText: "peanut allergy" });

      const empty = await app.inject({
        method: "PATCH",
        url: `/confirmed-memory/${memory.id}`,
        headers: auth(maya.accessToken),
        payload: { detailText: "   " },
      });
      expect(empty.statusCode).toBe(400);
      expect(store.confirmedMemories.get(memory.id)?.detailText).toBe("peanut allergy");

      const corrected = await app.inject({
        method: "PATCH",
        url: `/confirmed-memory/${memory.id}`,
        headers: auth(maya.accessToken),
        payload: { detailText: "severe peanut allergy" },
      });
      expect(corrected.statusCode).toBe(200);

      // The correction is what the next session's model context carries.
      await sendMessage(maya.accessToken, session.id, "anything I should avoid eating?");
      const contextText = (modelCalls.at(-1)?.messages ?? [])
        .map((m) => m.content)
        .join("\n");
      expect(contextText).toContain("severe peanut allergy");
      expect(contextText).not.toContain("Allergy: peanut allergy\n");

      const deleted = await app.inject({
        method: "DELETE",
        url: `/confirmed-memory/${memory.id}`,
        headers: auth(maya.accessToken),
      });
      expect(deleted.statusCode).toBe(204);

      const listed = await app.inject({
        method: "GET",
        url: "/confirmed-memory",
        headers: auth(maya.accessToken),
      });
      expect(body<unknown[]>(listed)).toHaveLength(0);

      const later = await createSession(maya.accessToken);
      modelCalls.length = 0;
      await sendMessage(maya.accessToken, later.id, "what should I avoid eating?");
      const laterContext = (modelCalls.at(-1)?.messages ?? [])
        .map((m) => m.content)
        .join("\n");
      expect(laterContext).not.toContain("peanut allergy");

      const updateDeleted = await app.inject({
        method: "PATCH",
        url: `/confirmed-memory/${memory.id}`,
        headers: auth(maya.accessToken),
        payload: { detailText: "back again" },
      });
      expect(updateDeleted.statusCode).toBe(404);
    });

    it("rejects an unknown source session and keeps memory owner-scoped", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const jonas = await signIn("jonas@example.com", "Jonas");
      const badSource = await app.inject({
        method: "POST",
        url: "/confirmed-memory",
        headers: auth(maya.accessToken),
        payload: {
          label: "Note",
          detailText: "detail",
          sourceOwnerSessionId: "no-such-session",
        },
      });
      expect(badSource.statusCode).toBe(404);

      const created = await app.inject({
        method: "POST",
        url: "/confirmed-memory",
        headers: auth(maya.accessToken),
        payload: { label: "Note", detailText: "maya detail" },
      });
      const memoryId = body<ConfirmedMemoryProjection>(created).id;
      const foreignDelete = await app.inject({
        method: "DELETE",
        url: `/confirmed-memory/${memoryId}`,
        headers: auth(jonas.accessToken),
      });
      expect(foreignDelete.statusCode).toBe(404);
      expect(store.confirmedMemories.get(memoryId)?.status).toBe("active");
    });
  });

  describe("telemetry content exclusion (analytics.md, NFR-023/024)", () => {
    it("session and model events carry ids only, never message bodies or emails", async () => {
      const maya = await signIn("maya@example.com", "Maya");
      const session = await createSession(maya.accessToken);
      const secretBody = "my secret quokka banana journey";
      await sendMessage(maya.accessToken, session.id, secretBody);
      const events = telemetry
        .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
        .filter((event) => event !== undefined);
      const names = events.map((event) => event["event_name"]);
      expect(names).toContain("owner_session_started");
      expect(names).toContain("owner_session_message_sent");
      expect(names).toContain("model_step_completed");
      const serialized = JSON.stringify(events);
      expect(serialized).not.toContain(secretBody);
      expect(serialized).not.toContain("quokka");
      expect(serialized).not.toContain("@example.com");
      expect(serialized).not.toContain(ANSWER_TEXT);
    });
  });
});
