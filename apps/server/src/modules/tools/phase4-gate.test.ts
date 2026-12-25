import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../../server.js";
import { createLogger } from "../../shared/logger.js";
import {
  dispatchTelemetryEvent,
  TELEMETRY_EVENT_DEFINITIONS,
  type TelemetryLogger,
} from "../../shared/telemetry.js";
import {
  createModelGateway,
  type ModelUsageRecord,
} from "../../model-gateway/model-gateway.js";
import {
  createTestFirebase,
  type TestFirebaseHarness,
} from "../../../test/helpers/firebase.js";
import { createCoreService } from "../core/core-service.js";
import { InMemoryCoreStore } from "../core/in-memory-repository.js";
import { createSessionTurnProcessor } from "../orchestrator/session-turn.js";
import { createRetrieval } from "../retrieval/retrieval.js";
import {
  InMemorySecretsStore,
  type StoredProviderTokens,
} from "./secrets-store.js";
import type { TransportFetch } from "./providers/types.js";

/**
 * Phase 4 gate (issue #114): acceptance drills over FEAT-008/FEAT-009,
 * NFR-004/NFR-015/NFR-016/NFR-034, EVT-011/012/013/015 and C-044..C-051.
 * Every acceptance path is exercised through the real Core Service,
 * Policy and Approval Engine, Tools layer, provider adapters (transport
 * stubbed only at the HTTP boundary) and action log. No live provider,
 * database, or model is touched by this offline suite.
 */

interface SignInResult {
  accessToken: string;
  account: { id: string; email: string; displayName: string };
}

interface FetchCall {
  url: string;
  method: string;
  headers: Headers;
  body: string;
}

function createFetchStub(
  handler: (call: FetchCall) => Response | Promise<Response>,
): { fetch: TransportFetch; calls: FetchCall[] } {
  const calls: FetchCall[] = [];
  return {
    calls,
    fetch: async (input, init) => {
      const url =
        typeof input === "string"
          ? input
          : input instanceof URL
            ? input.href
            : input.url;
      const call: FetchCall = {
        url,
        method: (init?.method ?? "GET").toUpperCase(),
        headers: new Headers(init?.headers),
        body: typeof init?.body === "string" ? init.body : "",
      };
      calls.push(call);
      return handler(call);
    },
  };
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function body<T>(response: { json(): unknown }): T {
  return response.json() as T;
}

function auth(token: string) {
  return { authorization: `Bearer ${token}` };
}

const PROVIDER_ENV = {
  GOOGLE_CLIENT_ID: "google-id",
  GOOGLE_CLIENT_SECRET: "google-secret",
  MICROSOFT_CLIENT_ID: "ms-id",
  MICROSOFT_CLIENT_SECRET: "ms-secret",
  MICROSOFT_TENANT_ID: "common",
  STRIPE_SECRET_KEY: "sk_test_envoy",
  STRIPE_PAYMENT_METHOD_ID: "pm_test_card",
};

function googleOAuthHandler(call: FetchCall): Response | null {
  if (call.url === "https://oauth2.googleapis.com/token") {
    return json(200, {
      access_token: "google-access-token",
      refresh_token: "google-refresh-token",
      expires_in: 3600,
      token_type: "Bearer",
      scope:
        "openid email https://www.googleapis.com/auth/gmail.send https://www.googleapis.com/auth/calendar.events",
    });
  }
  if (call.url === "https://openidconnect.googleapis.com/v1/userinfo") {
    return json(200, {
      sub: "google-sub-123",
      email: "elena.google@example.com",
      name: "Elena Google",
    });
  }
  if (call.url === "https://oauth2.googleapis.com/revoke") {
    return json(200, {});
  }
  if (
    call.url ===
    "https://gmail.googleapis.com/gmail/v1/users/me/messages/send"
  ) {
    return json(200, { id: "gmail-msg-1" });
  }
  if (
    call.url ===
    "https://www.googleapis.com/calendar/v3/calendars/primary/events"
  ) {
    return json(200, {
      id: "google-event-1",
      htmlLink: "https://calendar.example/1",
    });
  }
  if (
    call.url.startsWith(
      "https://www.googleapis.com/calendar/v3/calendars/primary/events/",
    ) &&
    call.method === "DELETE"
  ) {
    return new Response(null, { status: 204 });
  }
  return null;
}

function stripeSuccessHandler(call: FetchCall): Response | null {
  if (call.url === "https://api.stripe.com/v1/payment_intents") {
    return json(200, { id: "pi_test_1", status: "succeeded" });
  }
  return null;
}

interface HarnessOptions {
  fetchHandler: (call: FetchCall) => Response | Promise<Response>;
  modelText?: () => string;
}

async function makeHarness(options: HarnessOptions) {
  const store = new InMemoryCoreStore();
  const secretsStore = new InMemorySecretsStore();
  const telemetry: Record<string, unknown>[] = [];
  const usageRecords: ModelUsageRecord[] = [];
  const fetchStub = createFetchStub(options.fetchHandler);
  const firebase: TestFirebaseHarness = createTestFirebase();
  let sequence = 0;
  const createId = () => `p4gate-${++sequence}`;
  let tick = Date.parse("2026-12-25T10:00:00.000Z");
  const now = () => new Date((tick += 1000));
  const captureLogger: TelemetryLogger = {
    info: (object: Record<string, unknown>) => {
      telemetry.push(object);
    },
  };
  const gateway = createModelGateway({
    config: { mode: "live", apiKey: "test", timeoutMs: 5000 },
    recorder: {
      recordUsage: async (record) => {
        usageRecords.push(record);
      },
    },
    liveCaller: async () => ({
      text:
        options.modelText?.() ??
        "Session answer from your personal agent.",
      finishReason: "stop",
      usage: { inputTokens: 12, outputTokens: 8 },
    }),
    now,
    createId,
  });
  const processorRef: {
    current?: ReturnType<typeof createSessionTurnProcessor>;
  } = {};
  const core = createCoreService({
    store,
    providerVerifier: firebase.verifier,
    logger: {
      info: (object: Record<string, unknown>) => {
        telemetry.push(object);
      },
      error: () => undefined,
      warn: () => undefined,
    } as unknown as ReturnType<typeof createLogger>,
    now,
    createId,
    env: PROVIDER_ENV,
    providerFetch: fetchStub.fetch,
    secretsStore,
    submitSessionTurn: async (job) => {
      await processorRef.current?.processOwnerSessionTurn(job);
    },
  });
  const processor = createSessionTurnProcessor({
    store,
    retrieval: createRetrieval(store),
    gateway,
    telemetryLogger: captureLogger,
    logger: createLogger("silent"),
    now,
    createId,
    env: PROVIDER_ENV,
    providerFetch: fetchStub.fetch,
    secretsStore,
    actionExecutor: core.tools,
  });
  processorRef.current = processor;
  const app = buildApp({
    logger: createLogger("silent"),
    core,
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
    return body<SignInResult>(response);
  }

  async function connectGoogle(token: string): Promise<{
    connectedAccountId: string;
    secretReference: string;
  }> {
    const response = await app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(token),
      payload: {
        provider: "google",
        authorizationCode: "auth-code",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    expect(response.statusCode).toBe(201);
    const projection = body<Record<string, unknown>>(response);
    const projectionJson = JSON.stringify(projection);
    for (const forbidden of [
      "google-access-token",
      "google-refresh-token",
      "google-sub-123",
      "secretReference",
      "externalAccountId",
    ]) {
      expect(projectionJson).not.toContain(forbidden);
    }
    const id = projection["id"] as string;
    const storedAccount = store.connectedAccounts.get(id);
    expect(storedAccount?.secretReference).toBeTruthy();
    return {
      connectedAccountId: id,
      secretReference: storedAccount?.secretReference as string,
    };
  }

  async function allow(
    token: string,
    actionCategory: string,
  ): Promise<void> {
    const response = await app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(token),
      payload: {
        actionCategory,
        scopeType: "allFriends",
        effect: "allow",
      },
    });
    expect(response.statusCode).toBe(201);
  }

  async function createSession(token: string): Promise<string> {
    const response = await app.inject({
      method: "POST",
      url: "/owner-sessions",
      headers: auth(token),
    });
    expect(response.statusCode).toBe(201);
    return body<{ id: string }>(response).id;
  }

  function telemetryEvents(): Record<string, unknown>[] {
    return telemetry
      .map(
        (row) => row["telemetry"] as Record<string, unknown> | undefined,
      )
      .filter((event): event is Record<string, unknown> => event !== undefined);
  }

  return {
    store,
    secretsStore,
    telemetry,
    telemetryEvents,
    usageRecords,
    fetchCalls: fetchStub.calls,
    core,
    app,
    signIn,
    connectGoogle,
    allow,
    createSession,
  };
}

describe("phase 4 gate — FEAT-008/009 acceptance, NFR-004/015/016/034 and EVT-011/012/013/015", () => {
  const apps: ReturnType<typeof buildApp>[] = [];
  afterEach(async () => {
    while (apps.length > 0) {
      await apps.pop()?.close();
    }
  });

  it("FEAT-008 drill: within-limit purchase executes once with cost, is reported to the owner, and over-limit purchase waits for a recorded approval", async () => {
    const harness = await makeHarness({
      fetchHandler: (call) =>
        googleOAuthHandler(call) ??
        stripeSuccessHandler(call) ??
        json(404, {}),
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const { connectedAccountId } = await harness.connectGoogle(
      maya.accessToken,
    );
    const sessionId = await harness.createSession(maya.accessToken);
    const agent =
      (await harness.store.findPersonalAgentByAccountId(maya.account.id)) ??
      undefined;
    expect(agent?.id).toBeTruthy();

    const limit = await harness.app.inject({
      method: "PATCH",
      url: "/me",
      headers: auth(maya.accessToken),
      payload: { spendLimitMinor: 5000, spendCurrency: "USD" },
    });
    expect(limit.statusCode).toBe(200);

    const stripeCalls = () =>
      harness.fetchCalls.filter((call) =>
        call.url.endsWith("/v1/payment_intents"),
      );

    // Policy and spend gates run before any provider call: no rule denies.
    const denied = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId,
      ownerSessionId: sessionId,
      actionType: "purchase",
      targetSummary: "Buy the blue notebook",
      parameters: {
        amountMinor: 2500,
        amountCurrency: "USD",
        description: "Blue notebook",
        merchant: "Bookshop",
        item: "Blue notebook",
      },
      amountMinor: 2500,
      amountCurrency: "USD",
      idempotencyKey: "gate-denied-purchase",
      actionCategory: "purchases",
    });
    expect(denied.outcome).toBe("denied");
    expect(denied.providerCalled).toBe(false);
    expect(stripeCalls()).toHaveLength(0);
    const deniedLog = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      deniedLog.some(
        (entry) =>
          entry["connectedActionId"] === denied.connectedActionId &&
          entry["outcome"] === "denied",
      ),
    ).toBe(true);
    expect(
      deniedLog.some(
        (entry) =>
          entry["connectedActionId"] === denied.connectedActionId &&
          entry["outcome"] === "completed",
      ),
    ).toBe(false);

    await harness.allow(maya.accessToken, "purchases");

    // Within-limit permitted purchase completes once and reports its cost.
    const executed = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId,
      ownerSessionId: sessionId,
      actionType: "purchase",
      targetSummary: "Buy the blue notebook",
      parameters: {
        amountMinor: 2500,
        amountCurrency: "USD",
        description: "Blue notebook",
        merchant: "Bookshop",
        item: "Blue notebook",
      },
      amountMinor: 2500,
      amountCurrency: "USD",
      idempotencyKey: "gate-within-limit-purchase",
      actionCategory: "purchases",
    });
    expect(executed.status).toBe("executed");
    expect(executed.outcome).toBe("executed");
    expect(executed.providerCalled).toBe(true);
    expect(executed.resultSummary).toContain("USD 25.00");
    expect(stripeCalls()).toHaveLength(1);
    expect(stripeCalls()[0]?.body).toContain("amount=2500");
    expect(stripeCalls()[0]?.headers.get("idempotency-key")).toBe(
      "gate-within-limit-purchase",
    );

    const messages = body<{ senderKind: string; body: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: `/owner-sessions/${sessionId}/messages`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      messages.some(
        (message) =>
          message.senderKind === "personalAgent" &&
          message.body.includes("Purchase completed for USD 25.00."),
      ),
    ).toBe(true);

    const actions = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/connected-actions",
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      actions.some(
        (action) =>
          action["id"] === executed.connectedActionId &&
          action["status"] === "executed" &&
          action["amountMinor"] === 2500 &&
          action["amountCurrency"] === "USD",
      ),
    ).toBe(true);

    // Duplicate delivery of the same step never charges twice.
    const duplicate = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId,
      ownerSessionId: sessionId,
      actionType: "purchase",
      targetSummary: "Buy the blue notebook",
      parameters: {
        amountMinor: 2500,
        amountCurrency: "USD",
        description: "Blue notebook",
        merchant: "Bookshop",
        item: "Blue notebook",
      },
      amountMinor: 2500,
      amountCurrency: "USD",
      idempotencyKey: "gate-within-limit-purchase",
      actionCategory: "purchases",
    });
    expect(duplicate.duplicate).toBe(true);
    expect(duplicate.status).toBe("executed");
    expect(stripeCalls()).toHaveLength(1);

    // Over-limit purchase is gated: no provider call without a recorded
    // approval, then completes once after the owner approves.
    const overLimit = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId,
      ownerSessionId: sessionId,
      actionType: "purchase",
      targetSummary: "Buy the red notebook",
      parameters: {
        amountMinor: 6000,
        amountCurrency: "USD",
        description: "Red notebook",
        merchant: "Bookshop",
        item: "Red notebook",
      },
      amountMinor: 6000,
      amountCurrency: "USD",
      idempotencyKey: "gate-over-limit-purchase",
      actionCategory: "purchases",
    });
    expect(overLimit.outcome).toBe("approvalRequired");
    expect(overLimit.providerCalled).toBe(false);
    expect(overLimit.approvalRequestId).toBeTruthy();
    expect(stripeCalls()).toHaveLength(1);

    const pending = body<{ id: string; status: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: "/approval-requests?status=pending",
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      pending.some(
        (request) =>
          request.id === overLimit.approvalRequestId &&
          request.status === "pending",
      ),
    ).toBe(true);

    const approved = await harness.app.inject({
      method: "POST",
      url: `/approval-requests/${overLimit.approvalRequestId}/decision`,
      headers: auth(maya.accessToken),
      payload: { status: "approved" },
    });
    expect(approved.statusCode).toBe(200);
    expect(stripeCalls()).toHaveLength(2);
    expect(stripeCalls()[1]?.body).toContain("amount=6000");

    const messagesAfter = body<{ body: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: `/owner-sessions/${sessionId}/messages`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      messagesAfter.some((message) =>
        message.body.includes("Purchase completed for USD 60.00."),
      ),
    ).toBe(true);

    const log = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    const completedForApproved = log.filter(
      (entry) =>
        entry["connectedActionId"] === overLimit.connectedActionId &&
        entry["outcome"] === "completed",
    );
    expect(completedForApproved).toHaveLength(1);
    expect(completedForApproved[0]).toMatchObject({
      actorKind: "personalAgent",
      personalAgentId: agent?.id,
      ownerSessionId: sessionId,
      approvalRequestId: overLimit.approvalRequestId,
      undoStatus: "available",
    });
  });

  it("FEAT-008/009 drill: permitted calendar action completes, reports to the owner session, and logs acting agent/source/action/result; undo appends an entry and leaves the original unchanged", async () => {
    const proposal = JSON.stringify({
      actionType: "calendarCreate",
      targetSummary: "Dentist appointment Friday",
      parameters: {
        summary: "Dentist appointment",
        start: "2026-12-26T15:00:00.000Z",
        end: "2026-12-26T16:00:00.000Z",
        attendees: ["jonas@example.com"],
      },
    });
    const harness = await makeHarness({
      fetchHandler: (call) =>
        googleOAuthHandler(call) ?? json(404, {}),
      modelText: () => proposal,
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    await harness.connectGoogle(maya.accessToken);
    await harness.allow(maya.accessToken, "scheduling");
    const sessionId = await harness.createSession(maya.accessToken);
    const agent = await harness.store.findPersonalAgentByAccountId(
      maya.account.id,
    );

    const sent = await harness.app.inject({
      method: "POST",
      url: `/owner-sessions/${sessionId}/messages`,
      headers: auth(maya.accessToken),
      payload: { body: "schedule a dentist appointment for Friday" },
    });
    expect(sent.statusCode).toBe(202);

    const actions = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/connected-actions",
        headers: auth(maya.accessToken),
      }),
    );
    expect(actions).toHaveLength(1);
    expect(actions[0]).toMatchObject({
      actionType: "calendarCreate",
      status: "executed",
    });
    const calendarCall = harness.fetchCalls.find(
      (call) =>
        call.url ===
          "https://www.googleapis.com/calendar/v3/calendars/primary/events" &&
        call.method === "POST",
    );
    expect(calendarCall?.headers.get("authorization")).toBe(
      "Bearer google-access-token",
    );
    expect(calendarCall?.headers.get("idempotency-key")).toBeTruthy();

    const messages = body<{ senderKind: string; body: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: `/owner-sessions/${sessionId}/messages`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      messages.some(
        (message) =>
          message.senderKind === "personalAgent" &&
          message.body.includes(
            "Calendar event created: Dentist appointment.",
          ),
      ),
    ).toBe(true);

    const log = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    const actionEntry = log.find(
      (entry) =>
        entry["connectedActionId"] === actions[0]?.["id"] &&
        entry["outcome"] === "completed",
    );
    expect(actionEntry).toMatchObject({
      actorKind: "personalAgent",
      personalAgentId: agent?.id,
      ownerSessionId: sessionId,
      connectedActionId: actions[0]?.["id"],
      outcome: "completed",
      undoStatus: "available",
    });
    expect(String(actionEntry?.["summary"])).toContain(
      "Calendar event created: Dentist appointment.",
    );
    expect(String(actionEntry?.["summary"]).length).toBeGreaterThan(0);

    const originalBefore = { ...actionEntry };
    const undo = await harness.app.inject({
      method: "POST",
      url: `/action-log/${actionEntry?.["id"]}/undo`,
      headers: auth(maya.accessToken),
    });
    expect(undo.statusCode).toBe(200);
    expect(body<Record<string, unknown>>(undo)).toMatchObject({
      relatedEntryId: actionEntry?.["id"],
      actorKind: "owner",
      outcome: "undone",
      undoStatus: "undone",
    });
    expect(
      harness.fetchCalls.some(
        (call) =>
          call.method === "DELETE" &&
          call.url.endsWith("/events/google-event-1"),
      ),
    ).toBe(true);
    const originalAfter = body<Record<string, unknown>>(
      await harness.app.inject({
        method: "GET",
        url: `/action-log/${actionEntry?.["id"]}`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(originalAfter).toEqual(originalBefore);
  });

  it("FEAT-008 drill: unsupported step fails alone, revoked access stops remaining steps and names the account to reconnect, and each outcome is logged separately", async () => {
    let calendarPosts = 0;
    const harness = await makeHarness({
      fetchHandler: (call) => {
        const google = googleOAuthHandler(call);
        if (google) {
          if (
            call.url ===
              "https://www.googleapis.com/calendar/v3/calendars/primary/events" &&
            call.method === "POST"
          ) {
            calendarPosts += 1;
            if (calendarPosts === 2) {
              return json(401, { error: "invalid_token" });
            }
          }
          return google;
        }
        return json(404, {});
      },
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const { connectedAccountId, secretReference } =
      await harness.connectGoogle(maya.accessToken);
    await harness.allow(maya.accessToken, "scheduling");
    const sessionId = await harness.createSession(maya.accessToken);
    const agent = await harness.store.findPersonalAgentByAccountId(
      maya.account.id,
    );

    const batch = await harness.core.tools.executeSteps({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      ownerSessionId: sessionId,
      steps: [
        {
          idempotencyKey: "gate-unsupported",
          actionType: "other",
          targetSummary: "Unsupported action step",
          parameters: {},
          actionCategory: "scheduling",
          connectedAccountId,
        },
        {
          idempotencyKey: "gate-calendar-1",
          actionType: "calendarCreate",
          targetSummary: "Dentist",
          parameters: {
            summary: "Dentist",
            start: "2026-12-26T10:00:00.000Z",
            end: "2026-12-26T11:00:00.000Z",
          },
          actionCategory: "scheduling",
          connectedAccountId,
        },
        {
          idempotencyKey: "gate-calendar-2",
          actionType: "calendarCreate",
          targetSummary: "Checkup",
          parameters: {
            summary: "Checkup",
            start: "2026-12-27T10:00:00.000Z",
            end: "2026-12-27T11:00:00.000Z",
          },
          actionCategory: "scheduling",
          connectedAccountId,
        },
        {
          idempotencyKey: "gate-calendar-3",
          actionType: "calendarCreate",
          targetSummary: "Later step",
          parameters: {
            summary: "Later",
            start: "2026-12-28T10:00:00.000Z",
            end: "2026-12-28T11:00:00.000Z",
          },
          actionCategory: "scheduling",
          connectedAccountId,
        },
      ],
    });
    expect(batch.results).toHaveLength(4);
    expect(batch.results[0]?.outcome).toBe("failed");
    expect(batch.results[1]?.outcome).toBe("executed");
    expect(batch.results[2]?.outcome).toBe("failed");
    expect(batch.results[2]?.resultSummary).toContain(
      "elena.google@example.com",
    );
    expect(batch.results[2]?.revokedAccount?.connectedAccountId).toBe(
      connectedAccountId,
    );
    expect(batch.results[3]?.outcome).toBe("skipped");
    expect(batch.stopped).toBe(true);
    expect(calendarPosts).toBe(2);

    // Provider 401 revoked access and deleted the secret immediately.
    expect(harness.store.connectedAccounts.get(connectedAccountId)?.status).toBe(
      "revoked",
    );
    expect(await harness.secretsStore.has(secretReference)).toBe(false);

    const messages = body<{ senderKind: string; body: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: `/owner-sessions/${sessionId}/messages`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      messages.some(
        (message) =>
          message.senderKind === "personalAgent" &&
          message.body.includes("elena.google@example.com"),
      ),
    ).toBe(true);
    expect(
      messages.some((message) =>
        message.body.includes("Reconnect it in Agent Controls"),
      ),
    ).toBe(true);

    const log = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    const completed = log.filter((entry) => entry["outcome"] === "completed");
    expect(completed).toHaveLength(1);
    expect(completed[0]?.["connectedActionId"]).toBe(
      batch.results[1]?.connectedActionId,
    );
    expect(
      log.some(
        (entry) =>
          entry["outcome"] === "failed" &&
          String(entry["summary"]).includes("not supported"),
      ),
    ).toBe(true);
    expect(
      log.some(
        (entry) =>
          entry["outcome"] === "failed" &&
          String(entry["summary"]).includes("Not attempted"),
      ),
    ).toBe(true);
    expect(
      log.some(
        (entry) =>
          entry["outcome"] === "failed" &&
          String(entry["summary"]).includes("elena.google@example.com"),
      ),
    ).toBe(true);
    const unsupportedActionIds = log
      .filter(
        (entry) =>
          entry["outcome"] === "failed" &&
          String(entry["summary"]).includes("not supported"),
      )
      .map((entry) => entry["connectedActionId"]);
    for (const id of unsupportedActionIds) {
      expect(
        log.some(
          (entry) =>
            entry["connectedActionId"] === id &&
            entry["outcome"] === "completed",
        ),
      ).toBe(false);
    }
  });

  it("FEAT-008 edge: unknown purchase outcome is terminal, never auto-retried, and asks the owner how to proceed", async () => {
    const harness = await makeHarness({
      fetchHandler: (call) => {
        const google = googleOAuthHandler(call);
        if (google) return google;
        if (call.url === "https://api.stripe.com/v1/payment_intents") {
          throw new Error("network reset after request was sent");
        }
        return json(404, {});
      },
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const { connectedAccountId } = await harness.connectGoogle(
      maya.accessToken,
    );
    await harness.allow(maya.accessToken, "purchases");
    await harness.app.inject({
      method: "PATCH",
      url: "/me",
      headers: auth(maya.accessToken),
      payload: { spendLimitMinor: 5000, spendCurrency: "USD" },
    });
    const sessionId = await harness.createSession(maya.accessToken);
    const agent = await harness.store.findPersonalAgentByAccountId(
      maya.account.id,
    );

    const first = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId,
      ownerSessionId: sessionId,
      actionType: "purchase",
      targetSummary: "Buy concert tickets",
      parameters: {
        amountMinor: 2000,
        amountCurrency: "USD",
        description: "Concert tickets",
        merchant: "Ticket seller",
        item: "Concert tickets",
      },
      amountMinor: 2000,
      amountCurrency: "USD",
      idempotencyKey: "gate-unknown-purchase",
      actionCategory: "purchases",
    });
    expect(first.status).toBe("unknown");
    expect(first.outcome).toBe("unknown");
    expect(first.resultSummary).toContain("how you want to proceed");
    expect(
      harness.store.connectedActions.get(first.connectedActionId as string)
        ?.status,
    ).toBe("unknown");

    const messages = body<{ body: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: `/owner-sessions/${sessionId}/messages`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      messages.some((message) => message.body.includes("won't retry")),
    ).toBe(true);

    const callsBefore = harness.fetchCalls.filter((call) =>
      call.url.endsWith("/v1/payment_intents"),
    ).length;
    const retry = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId,
      ownerSessionId: sessionId,
      actionType: "purchase",
      targetSummary: "Buy concert tickets",
      parameters: {
        amountMinor: 2000,
        amountCurrency: "USD",
        description: "Concert tickets",
        merchant: "Ticket seller",
        item: "Concert tickets",
      },
      amountMinor: 2000,
      amountCurrency: "USD",
      idempotencyKey: "gate-unknown-purchase",
      actionCategory: "purchases",
    });
    expect(retry.duplicate).toBe(true);
    expect(retry.status).toBe("unknown");
    expect(
      harness.fetchCalls.filter((call) =>
        call.url.endsWith("/v1/payment_intents"),
      ).length,
    ).toBe(callsBefore);
    const log = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      log.some(
        (entry) =>
          entry["connectedActionId"] === first.connectedActionId &&
          entry["outcome"] === "completed",
      ),
    ).toBe(false);
  });

  it("NFR-034/NFR-016 drill: connect projections never expose tokens or secretReference; disconnect deletes the secret immediately and stops queued steps; invalid action parameters are rejected before any provider call", async () => {
    const harness = await makeHarness({
      fetchHandler: (call) =>
        googleOAuthHandler(call) ?? json(404, {}),
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const { connectedAccountId, secretReference } =
      await harness.connectGoogle(maya.accessToken);
    await harness.allow(maya.accessToken, "scheduling");
    const sessionId = await harness.createSession(maya.accessToken);
    const agent = await harness.store.findPersonalAgentByAccountId(
      maya.account.id,
    );

    const connectedSecret =
      await harness.secretsStore.get<StoredProviderTokens>(secretReference);
    expect(connectedSecret?.accessToken).toBe("google-access-token");
    expect(connectedSecret?.refreshToken).toBe("google-refresh-token");

    // Mobile-facing projections never carry tokens, externalAccountId, or
    // secretReference (NFR-015).
    for (const response of [
      await harness.app.inject({
        method: "GET",
        url: "/connected-accounts",
        headers: auth(maya.accessToken),
      }),
      await harness.app.inject({
        method: "GET",
        url: "/connected-actions",
        headers: auth(maya.accessToken),
      }),
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    ]) {
      expect(response.statusCode).toBe(200);
      const text = JSON.stringify(response.json());
      for (const forbidden of [
        "google-access-token",
        "google-refresh-token",
        "google-sub-123",
        secretReference,
        "secretReference",
        "externalAccountId",
      ]) {
        expect(text).not.toContain(forbidden);
      }
    }

    // NFR-016: unknown or wrong-typed action parameters are rejected
    // before any provider call and logged without a success entry.
    const providerCallsBeforeValidation = harness.fetchCalls.filter(
      (call) =>
        call.url ===
        "https://www.googleapis.com/calendar/v3/calendars/primary/events",
    ).length;
    const rejected = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId,
      ownerSessionId: sessionId,
      actionType: "calendarCreate",
      targetSummary: "Dentist",
      parameters: {
        summary: "Dentist",
        start: "2026-12-26T10:00:00.000Z",
        end: "2026-12-26T11:00:00.000Z",
        injected: "unpermitted parameter",
      },
      idempotencyKey: "gate-invalid-parameter",
      actionCategory: "scheduling",
    });
    expect(rejected.outcome).toBe("failed");
    expect(rejected.providerCalled).toBe(false);
    expect(rejected.resultSummary).toContain("unsupported parameter");
    expect(
      harness.fetchCalls.filter(
        (call) =>
          call.url ===
          "https://www.googleapis.com/calendar/v3/calendars/primary/events",
      ).length,
    ).toBe(providerCallsBeforeValidation);
    const invalidEmail = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId,
      ownerSessionId: sessionId,
      actionType: "emailSend",
      targetSummary: "Email Sam",
      parameters: {
        to: "not-an-email",
        subject: "Hi",
        body: "Hello",
      },
      idempotencyKey: "gate-invalid-email",
      actionCategory: "messaging",
    });
    expect(invalidEmail.outcome).toBe("failed");
    expect(invalidEmail.providerCalled).toBe(false);
    expect(
      harness.fetchCalls.some((call) =>
        call.url.includes("gmail"),
      ),
    ).toBe(false);

    const logBeforeDisconnect = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      logBeforeDisconnect.some(
        (entry) =>
          entry["connectedActionId"] === rejected.connectedActionId &&
          entry["outcome"] === "failed",
      ),
    ).toBe(true);
    expect(
      logBeforeDisconnect.some(
        (entry) =>
          entry["connectedActionId"] === rejected.connectedActionId &&
          entry["outcome"] === "completed",
      ),
    ).toBe(false);

    // Disconnect deletes the secret immediately and revokes at provider.
    const disconnected = await harness.app.inject({
      method: "DELETE",
      url: `/connected-accounts/${connectedAccountId}`,
      headers: auth(maya.accessToken),
    });
    expect(disconnected.statusCode).toBe(200);
    expect(body<Record<string, unknown>>(disconnected)).toMatchObject({
      id: connectedAccountId,
      status: "revoked",
    });
    expect(body<Record<string, unknown>>(disconnected)["revokedAt"]).toBeTruthy();
    expect(await harness.secretsStore.has(secretReference)).toBe(false);
    expect(
      harness.fetchCalls.some(
        (call) => call.url === "https://oauth2.googleapis.com/revoke",
      ),
    ).toBe(true);

    // A queued step for the disconnected account cannot execute.
    const googleCallsBeforeQueued = harness.fetchCalls.filter(
      (call) =>
        call.url ===
        "https://www.googleapis.com/calendar/v3/calendars/primary/events",
    ).length;
    const queued = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId,
      ownerSessionId: sessionId,
      actionType: "calendarCreate",
      targetSummary: "Queued after disconnect",
      parameters: {
        summary: "Queued",
        start: "2026-12-29T10:00:00.000Z",
        end: "2026-12-29T11:00:00.000Z",
      },
      idempotencyKey: "gate-after-disconnect",
      actionCategory: "scheduling",
    });
    expect(queued.outcome).toBe("failed");
    expect(queued.providerCalled).toBe(false);
    expect(queued.resultSummary).toContain("elena.google@example.com");
    expect(
      harness.fetchCalls.filter(
        (call) =>
          call.url ===
          "https://www.googleapis.com/calendar/v3/calendars/primary/events",
      ).length,
    ).toBe(googleCallsBeforeQueued);

    const messages = body<{ body: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: `/owner-sessions/${sessionId}/messages`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      messages.some(
        (message) =>
          message.body.includes("elena.google@example.com") &&
          message.body.includes("Reconnect"),
      ),
    ).toBe(true);
  });

  it("EVT-011/012/013/015 are schema-valid, carry ids only, and contain no secrets or content", async () => {
    const proposal = JSON.stringify({
      actionType: "calendarCreate",
      targetSummary: "Dentist appointment Friday",
      parameters: {
        summary: "Dentist appointment",
        start: "2026-12-26T15:00:00.000Z",
        end: "2026-12-26T16:00:00.000Z",
      },
    });
    const harness = await makeHarness({
      fetchHandler: (call) =>
        googleOAuthHandler(call) ??
        stripeSuccessHandler(call) ??
        json(404, {}),
      modelText: () => proposal,
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const { secretReference } = await harness.connectGoogle(
      maya.accessToken,
    );
    await harness.allow(maya.accessToken, "scheduling");
    await harness.allow(maya.accessToken, "purchases");
    await harness.app.inject({
      method: "PATCH",
      url: "/me",
      headers: auth(maya.accessToken),
      payload: { spendLimitMinor: 5000, spendCurrency: "USD" },
    });
    const sessionId = await harness.createSession(maya.accessToken);
    const agent = await harness.store.findPersonalAgentByAccountId(
      maya.account.id,
    );

    // Model step + executed connected action (EVT-015, EVT-013).
    const sent = await harness.app.inject({
      method: "POST",
      url: `/owner-sessions/${sessionId}/messages`,
      headers: auth(maya.accessToken),
      payload: { body: "schedule a dentist appointment for Friday" },
    });
    expect(sent.statusCode).toBe(202);
    const actions = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/connected-actions",
        headers: auth(maya.accessToken),
      }),
    );
    const log = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    const actionEntry = log.find(
      (entry) =>
        entry["connectedActionId"] === actions[0]?.["id"] &&
        entry["outcome"] === "completed",
    );
    expect(actionEntry).toBeTruthy();

    // Undo appends its entry and emits EVT-011.
    const undo = await harness.app.inject({
      method: "POST",
      url: `/action-log/${actionEntry?.["id"]}/undo`,
      headers: auth(maya.accessToken),
    });
    expect(undo.statusCode).toBe(200);

    // Over-limit purchase approval emits EVT-012 and EVT-013.
    const overLimit = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId: actions[0]?.["connectedAccountId"] as string,
      ownerSessionId: sessionId,
      actionType: "purchase",
      targetSummary: "Buy a red notebook",
      parameters: {
        amountMinor: 6000,
        amountCurrency: "USD",
        description: "Red notebook",
        merchant: "Bookshop",
        item: "Red notebook",
      },
      amountMinor: 6000,
      amountCurrency: "USD",
      idempotencyKey: "gate-telemetry-purchase",
      actionCategory: "purchases",
    });
    expect(overLimit.outcome).toBe("approvalRequired");
    const approved = await harness.app.inject({
      method: "POST",
      url: `/approval-requests/${overLimit.approvalRequestId}/decision`,
      headers: auth(maya.accessToken),
      payload: { status: "approved" },
    });
    expect(approved.statusCode).toBe(200);

    const events = harness.telemetryEvents();
    const byName = (name: string) =>
      events.filter((event) => event["event_name"] === name);
    expect(byName("agent_action_overridden").length).toBeGreaterThanOrEqual(1);
    expect(byName("approval_decided").length).toBeGreaterThanOrEqual(1);
    expect(byName("connected_action_completed").length).toBeGreaterThanOrEqual(
      2,
    );
    expect(byName("model_step_completed").length).toBeGreaterThanOrEqual(1);

    const serialized = JSON.stringify(events);
    for (const forbidden of [
      "google-access-token",
      "google-refresh-token",
      "google-sub-123",
      secretReference,
      "maya@example.com",
      "elena.google@example.com",
      "Dentist appointment",
      "schedule a dentist appointment",
      "Red notebook",
      "Purchase completed for",
      "Calendar event created",
    ]) {
      expect(serialized).not.toContain(forbidden);
    }

    const allowedProperties: Record<string, string[]> = {
      "EVT-011": ["actionLogEntryId", "overrideKind"],
      "EVT-012": ["approvalRequestId", "decision"],
      "EVT-013": ["connectedActionId", "status"],
      "EVT-015": [
        "featureId",
        "modelUsageRecordId",
        "correlation_id",
        "latency_ms",
      ],
    };
    for (const event of events) {
      const eventId = event["eventId"] as string;
      // Re-dispatch through the real validator: schema-invalid payloads throw.
      const seen: Record<string, unknown>[] = [];
      const validated = dispatchTelemetryEvent(
        { info: (object) => seen.push(object) },
        event,
      );
      expect(validated.event_name).toBe(
        TELEMETRY_EVENT_DEFINITIONS[
          eventId as keyof typeof TELEMETRY_EVENT_DEFINITIONS
        ].name,
      );
      const properties = event["properties"] as Record<string, unknown>;
      const expected = allowedProperties[eventId];
      if (expected) {
        expect(Object.keys(properties).sort()).toEqual([...expected].sort());
      } else {
        expect(Object.keys(properties).length).toBeGreaterThan(0);
      }
    }

    const relevant = events.filter((event) =>
      ["EVT-011", "EVT-012", "EVT-013", "EVT-015"].includes(
        event["eventId"] as string,
      ),
    );
    expect(relevant).toHaveLength(
      events.filter((event) =>
        Object.hasOwn(allowedProperties, event["eventId"] as string),
      ).length,
    );
    const evt013Statuses = relevant
      .filter((event) => event["eventId"] === "EVT-013")
      .map(
        (event) =>
          (event["properties"] as Record<string, unknown>)["status"],
      );
    expect(evt013Statuses).toContain("executed");
    const evt015FeatureIds = relevant
      .filter((event) => event["eventId"] === "EVT-015")
      .map(
        (event) =>
          (event["properties"] as Record<string, unknown>)["featureId"],
      );
    expect(evt015FeatureIds).toContain("FEAT-008");
    for (const event of relevant) {
      expect(typeof event["event_id"]).toBe("string");
      expect(typeof event["occurred_at"]).toBe("string");
      expect(typeof event["user_id"]).toBe("string");
      expect(typeof event["session_id"]).toBe("string");
    }
  });

  it("NFR-004 latency sanity: permitted connected-action step handling stays inside the 2s/5s/10s budget", async () => {
    const harness = await makeHarness({
      fetchHandler: (call) =>
        googleOAuthHandler(call) ?? json(404, {}),
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const { connectedAccountId } = await harness.connectGoogle(
      maya.accessToken,
    );
    await harness.allow(maya.accessToken, "scheduling");
    const sessionId = await harness.createSession(maya.accessToken);
    const agent = await harness.store.findPersonalAgentByAccountId(
      maya.account.id,
    );

    const samples: number[] = [];
    const count = 24;
    for (let index = 0; index < count; index += 1) {
      const start = performance.now();
      const result = await harness.core.tools.executeAction({
        accountId: maya.account.id,
        personalAgentId: agent?.id,
        connectedAccountId,
        ownerSessionId: sessionId,
        actionType: "calendarCreate",
        targetSummary: `Latency sample ${index}`,
        parameters: {
          summary: `Latency sample ${index}`,
          start: "2026-12-26T10:00:00.000Z",
          end: "2026-12-26T11:00:00.000Z",
        },
        idempotencyKey: `gate-latency-${index}`,
        actionCategory: "scheduling",
      });
      const elapsed = performance.now() - start;
      expect(result.status).toBe("executed");
      samples.push(elapsed);
    }
    samples.sort((a, b) => a - b);
    const at = (quantile: number) =>
      samples[Math.min(samples.length - 1, Math.ceil(quantile * samples.length) - 1)] ??
      0;
    const p50 = at(0.5);
    const p95 = at(0.95);
    const p99 = at(0.99);
    expect(p50).toBeLessThanOrEqual(2000);
    expect(p95).toBeLessThanOrEqual(5000);
    expect(p99).toBeLessThanOrEqual(10000);
  });
});
