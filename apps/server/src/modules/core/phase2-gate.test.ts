import { readdirSync, readFileSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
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
import { createSessionTurnProcessor } from "../orchestrator/session-turn.js";
import { createRetrieval } from "../retrieval/retrieval.js";
import { createCoreService } from "./core-service.js";
import { InMemoryCoreStore } from "./in-memory-repository.js";
import type {
  ApprovalRequestProjection,
  ConfirmedMemoryProjection,
  OwnerSessionProjection,
  SessionMessageProjection,
} from "./projections.js";

/**
 * Phase 2 gate (issue #48): acceptance-level drills over the frozen
 * C-017..C-022 + C-032..C-043 surface that the route/unit suites do
 * not restate — the FEAT-003 search boundary as one probe (other
 * session empty, own session hit, foreign owner 404, model context
 * clean), the invented-memory probe failing closed, the narrower
 * deny winning through the session-turn gate, the FEAT-010
 * correction/deletion lifecycle read from later NEW sessions, the
 * FEAT-007 denial recorded exactly once with audit (and a second
 * same-action request untouched by the first decision), HTTP-level
 * rejection of tampered/wrong-audience/expired Firebase tokens with
 * no account provisioned, in-flow telemetry re-validated through
 * the dispatcher with ids only, and the NFR-001 latency sanity
 * bound over the Phase 2 control operations. ADR-005: no
 * AUTH_MOCK_PROVIDER acceptance path remains in server code.
 */

interface SignInResult {
  accessToken: string;
  account: { id: string; email: string; displayName: string };
}

function body<T>(response: { json(): unknown }): T {
  return response.json() as T;
}

const ANSWER_TEXT = "Here is the answer from your personal agent.";

describe("phase 2 gate (FEAT-003/006/007/010, NFR-001/002/016/017/019/030/032)", () => {
  let store: InMemoryCoreStore;
  let app: ReturnType<typeof buildApp>;
  let firebase: TestFirebaseHarness;
  let telemetry: Record<string, unknown>[];
  let usageRecords: ModelUsageRecord[];
  let modelCalls: { messages: { role: string; content: string }[] }[];
  let liveCallerImpl: LiveModelCaller;

  async function makeApp() {
    store = new InMemoryCoreStore();
    telemetry = [];
    usageRecords = [];
    modelCalls = [];
    firebase = createTestFirebase();
    let sequence = 0;
    const createId = () => `id-${++sequence}`;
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
    const processor = createSessionTurnProcessor({
      store,
      retrieval: createRetrieval(store),
      gateway,
      telemetryLogger: {
        info: (object: Record<string, unknown>) => {
          telemetry.push(object);
        },
      },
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

  async function contextText(): Promise<string> {
    return (modelCalls.at(-1)?.messages ?? [])
      .map((m) => m.content)
      .join("\n");
  }

  beforeEach(async () => {
    await makeApp();
  });

  afterEach(async () => {
    await app.close();
  });

  it("FEAT-003 search boundary: other-session probe empty, own-session hit, foreign owner 404, model context clean", async () => {
    const maya = await signIn("maya@example.com", "Maya");
    const jonas = await signIn("jonas@example.com", "Jonas");
    const first = await createSession(maya.accessToken);
    const second = await createSession(maya.accessToken);
    await sendMessage(
      maya.accessToken,
      first.id,
      "the gatekeeper token is zephyr-731",
    );

    // Probe from the other session: nothing leaks across.
    const probe = await app.inject({
      method: "GET",
      url: `/owner-sessions/${second.id}/search?query=zephyr`,
      headers: auth(maya.accessToken),
    });
    expect(probe.statusCode).toBe(200);
    expect(body<unknown[]>(probe)).toHaveLength(0);

    // Positive control: the owning session finds its own message.
    const hit = await app.inject({
      method: "GET",
      url: `/owner-sessions/${first.id}/search?query=zephyr`,
      headers: auth(maya.accessToken),
    });
    expect(body<SessionMessageProjection[]>(hit)).toHaveLength(1);

    // Foreign owner probing Maya's session id gets no boundary at all.
    const foreign = await app.inject({
      method: "GET",
      url: `/owner-sessions/${first.id}/search?query=zephyr`,
      headers: auth(jonas.accessToken),
    });
    expect(foreign.statusCode).toBe(404);

    // The same boundary holds inside a live turn's model context:
    // asking in session two about session one's token never carries
    // the token into the pinned-model call.
    modelCalls.length = 0;
    await sendMessage(
      maya.accessToken,
      second.id,
      "what token did I mention earlier?",
    );
    expect(await contextText()).not.toContain("zephyr-731");
    expect(await contextText()).toContain("what token did I mention earlier?");
  });

  it("FEAT-003/FEAT-010 invented-memory probe fails closed: absent topic carries no memory and persists none", async () => {
    const maya = await signIn("maya@example.com", "Maya");
    const session = await createSession(maya.accessToken);
    await sendMessage(
      maya.accessToken,
      session.id,
      "Remind me, what is my favourite drink?",
    );

    const text = await contextText();
    // No confirmed memory exists, so the context assembly carries no
    // memory section inventing one.
    expect(text).not.toContain("Favourite drink");
    expect(text).not.toContain("drink:");
    // And the turn persisted no confirmed memory of its own.
    expect([...store.confirmedMemories.values()]).toHaveLength(0);
    expect(usageRecords).toHaveLength(1);
  });

  it("FEAT-006 narrower deny wins over wider allow in the session-turn gate, decline explained, no model call, audit written", async () => {
    const maya = await signIn("maya@example.com", "Maya");
    const jonas = await signIn("jonas@example.com", "Jonas");
    const invited = await app.inject({
      method: "POST",
      url: "/friendships",
      headers: auth(maya.accessToken),
      payload: { email: "jonas@example.com" },
    });
    const friendship = body<{ id: string }>(invited);
    await app.inject({
      method: "POST",
      url: `/friendships/${friendship.id}/consent-response`,
      headers: auth(jonas.accessToken),
      payload: { consentStatus: "consented" },
    });
    for (const payload of [
      {
        actionCategory: "messaging",
        scopeType: "allFriends",
        effect: "allow",
      },
      {
        actionCategory: "messaging",
        scopeType: "friend",
        scopeAccountId: jonas.account.id,
        effect: "deny",
      },
    ]) {
      const created = await app.inject({
        method: "POST",
        url: "/policy-rules",
        headers: auth(maya.accessToken),
        payload,
      });
      expect(created.statusCode).toBe(201);
    }

    const session = await createSession(maya.accessToken);
    await sendMessage(
      maya.accessToken,
      session.id,
      "message Jonas about the flights",
    );
    const listed = await app.inject({
      method: "GET",
      url: `/owner-sessions/${session.id}/messages`,
      headers: auth(maya.accessToken),
    });
    const reply = body<SessionMessageProjection[]>(listed).at(-1);
    expect(reply?.body).toContain("conflicts with a policy rule you set");
    expect(modelCalls).toHaveLength(0);
    const audit = [...store.actionLogEntries.values()].find(
      (entry) => entry.outcome === "denied",
    );
    expect(audit?.summary).not.toContain("Jonas");
    expect(audit?.summary).not.toContain("flights");
  });

  it("FEAT-010/NFR-032 lifecycle read from later new sessions: correction carries, deletion removes", async () => {
    const maya = await signIn("maya@example.com", "Maya");
    const first = await createSession(maya.accessToken);
    const created = await app.inject({
      method: "POST",
      url: "/confirmed-memory",
      headers: auth(maya.accessToken),
      payload: {
        label: "Meeting day",
        detailText: "original detail stands",
        sourceOwnerSessionId: first.id,
      },
    });
    expect(created.statusCode).toBe(201);
    const memory = body<ConfirmedMemoryProjection>(created);

    const corrected = await app.inject({
      method: "PATCH",
      url: `/confirmed-memory/${memory.id}`,
      headers: auth(maya.accessToken),
      payload: { detailText: "corrected detail wins" },
    });
    expect(corrected.statusCode).toBe(200);

    // A brand-new session sees only the corrected detail.
    const second = await createSession(maya.accessToken);
    await sendMessage(maya.accessToken, second.id, "when do we meet?");
    const afterCorrection = await contextText();
    expect(afterCorrection).toContain("corrected detail wins");
    expect(afterCorrection).not.toContain("original detail stands");

    const deleted = await app.inject({
      method: "DELETE",
      url: `/confirmed-memory/${memory.id}`,
      headers: auth(maya.accessToken),
    });
    expect(deleted.statusCode).toBe(204);

    // And the next new session carries neither version.
    const third = await createSession(maya.accessToken);
    await sendMessage(maya.accessToken, third.id, "when do we meet?");
    const afterDelete = await contextText();
    expect(afterDelete).not.toContain("corrected detail wins");
    expect(afterDelete).not.toContain("original detail stands");
  });

  it("FEAT-007 denial recorded once with audit and EVT-012; second same-action request stays pending", async () => {
    const maya = await signIn("maya@example.com", "Maya");
    const rule = await app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(maya.accessToken),
      payload: {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "approvalRequired",
      },
    });
    expect(rule.statusCode).toBe(201);
    const session = await createSession(maya.accessToken);
    await sendMessage(maya.accessToken, session.id, "buy a birthday gift");
    await sendMessage(maya.accessToken, session.id, "buy a birthday gift");

    const requests = [...store.approvalRequests.values()];
    expect(requests).toHaveLength(2);
    const [first, second] = requests as [
      (typeof requests)[number],
      (typeof requests)[number],
    ];

    const denied = await app.inject({
      method: "POST",
      url: `/approval-requests/${first.id}/decision`,
      headers: auth(maya.accessToken),
      payload: { status: "denied" },
    });
    expect(denied.statusCode).toBe(200);
    expect(body<ApprovalRequestProjection>(denied)).toMatchObject({
      status: "denied",
    });
    expect(body<ApprovalRequestProjection>(denied).decidedAt).toBeTruthy();

    // Approving/denying one never resolves the other (FEAT-007 edge).
    expect(store.approvalRequests.get(second.id)?.status).toBe("pending");

    // The decision is final: a second decision attempt conflicts and
    // the recorded denial stands (NFR-019 audit entry alongside).
    const again = await app.inject({
      method: "POST",
      url: `/approval-requests/${first.id}/decision`,
      headers: auth(maya.accessToken),
      payload: { status: "approved" },
    });
    expect(again.statusCode).toBe(409);
    expect(store.approvalRequests.get(first.id)?.status).toBe("denied");
    const audit = [...store.actionLogEntries.values()].find(
      (entry) =>
        entry.approvalRequestId === first.id && entry.actorKind === "owner",
    );
    expect(audit?.actorKind).toBe("owner");
    expect(audit?.summary).not.toContain("birthday gift");

    const events = telemetry
      .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
      .filter((event) => event !== undefined);
    const decided = events.filter(
      (event) => event["event_name"] === "approval_decided",
    );
    expect(decided).toHaveLength(1);
    expect(decided[0]?.["properties"]).toEqual({
      approvalRequestId: first.id,
      decision: "denied",
    });
  });

  it("auth boundary (ADR-005): tampered, wrong-audience, and expired tokens are rejected at sign-in and provision nothing", async () => {
    const expiredAt = Math.floor(Date.now() / 1000) - 3600;
    const attempts = [
      tamperToken(firebase.tokenFor("maya@example.com")),
      firebase.tokenFor("maya@example.com", { aud: "another-project" }),
      firebase.tokenFor("maya@example.com", {
        exp: expiredAt,
        iat: expiredAt - 60,
      }),
    ];
    for (const providerAccessToken of attempts) {
      const response = await app.inject({
        method: "POST",
        url: "/auth/sign-in",
        payload: { email: "maya@example.com", providerAccessToken },
      });
      expect(response.statusCode).toBe(401);
    }
    expect([...store.accounts.values()]).toHaveLength(0);
    expect([...store.personalAgents.values()]).toHaveLength(0);
    expect([...store.authSessions.values()]).toHaveLength(0);
  });

  it("telemetry: every event emitted in the Phase 2 flows re-validates through the dispatcher and carries ids only", async () => {
    const maya = await signIn("maya@example.com", "Maya Secretname");
    const session = await createSession(maya.accessToken);
    const secretBody = "the picnic moves to zephyr beach";
    await sendMessage(maya.accessToken, session.id, secretBody);

    const rule = await app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(maya.accessToken),
      payload: {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "approvalRequired",
      },
    });
    expect(rule.statusCode).toBe(201);
    await sendMessage(maya.accessToken, session.id, "buy the zephyr kite");

    const approval = [...store.approvalRequests.values()][0];
    expect(approval).toBeDefined();
    const decided = await app.inject({
      method: "POST",
      url: `/approval-requests/${approval?.id}/decision`,
      headers: auth(maya.accessToken),
      payload: { status: "approved" },
    });
    expect(decided.statusCode).toBe(200);

    const memory = await app.inject({
      method: "POST",
      url: "/confirmed-memory",
      headers: auth(maya.accessToken),
      payload: { label: "Beach", detailText: "zephyr beach secret detail" },
    });
    expect(memory.statusCode).toBe(201);

    const events = telemetry
      .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
      .filter((event) => event !== undefined);
    const names = new Set(events.map((event) => event["event_name"]));
    for (const expected of [
      "owner_session_started",
      "owner_session_message_sent",
      "approval_decided",
      "model_step_completed",
    ]) {
      expect(names.has(expected), `missing ${expected}`).toBe(true);
    }
    // Re-dispatch: schema or content-exclusion violations throw here.
    for (const event of events) {
      const sink: TelemetryLogger & { records: unknown[] } = {
        records: [],
        info(object: Record<string, unknown>) {
          this.records.push(object);
        },
      };
      dispatchTelemetryEvent(sink, event);
    }
    const serialized = JSON.stringify(events);
    for (const forbidden of [
      secretBody,
      "zephyr beach secret detail",
      "Maya Secretname",
      "@example.com",
      ANSWER_TEXT,
      firebase.tokenFor("maya@example.com"),
    ]) {
      expect(serialized).not.toContain(forbidden);
    }
  });

  it("ADR-005: no AUTH_MOCK_PROVIDER acceptance path remains in server source", () => {
    const srcDir = join(
      dirname(fileURLToPath(import.meta.url)),
      "..",
      "..",
      "..",
      "src",
    );
    const offenders: string[] = [];
    const walk = (dir: string): void => {
      for (const entry of readdirSync(dir)) {
        const path = join(dir, entry);
        if (statSync(path).isDirectory()) {
          walk(path);
        } else if (
          path.endsWith(".ts") &&
          !path.endsWith(".test.ts")
        ) {
          if (readFileSync(path, "utf8").includes("AUTH_MOCK_PROVIDER")) {
            offenders.push(path);
          }
        }
      }
    };
    walk(srcDir);
    expect(offenders).toEqual([]);
  });

  it("NFR-001/NFR-002: Phase 2 control operations and session turns answer within the 800ms sanity bound", async () => {
    const timings: string[] = [];
    async function timed<T>(
      label: string,
      run: () => Promise<T>,
      statusOf: (value: T) => number,
    ): Promise<T> {
      const start = performance.now();
      const value = await run();
      const elapsed = performance.now() - start;
      timings.push(`${label}=${elapsed.toFixed(1)}ms`);
      expect(elapsed, timings.join(", ")).toBeLessThan(800);
      expect(statusOf(value), label).toBeLessThan(300);
      return value;
    }

    const maya = await timed(
      "sign-in",
      () =>
        app.inject({
          method: "POST",
          url: "/auth/sign-in",
          payload: {
            email: "maya@example.com",
            providerAccessToken: firebase.tokenFor("maya@example.com"),
          },
        }),
      (r) => r.statusCode,
    ).then((r) => body<SignInResult>(r));

    const session = await timed(
      "session-create",
      () =>
        app.inject({
          method: "POST",
          url: "/owner-sessions",
          headers: auth(maya.accessToken),
        }),
      (r) => r.statusCode,
    ).then((r) => body<OwnerSessionProjection>(r));

    await timed("session-turn", () => sendMessage(maya.accessToken, session.id, "hello there"), (r) => r.statusCode);
    await timed(
      "policy-create",
      () =>
        app.inject({
          method: "POST",
          url: "/policy-rules",
          headers: auth(maya.accessToken),
          payload: {
            actionCategory: "scheduling",
            scopeType: "allFriends",
            effect: "allow",
          },
        }),
      (r) => r.statusCode,
    );
    await timed(
      "memory-create",
      () =>
        app.inject({
          method: "POST",
          url: "/confirmed-memory",
          headers: auth(maya.accessToken),
          payload: { label: "Note", detailText: "a confirmed detail" },
        }),
      (r) => r.statusCode,
    );
  });
});
