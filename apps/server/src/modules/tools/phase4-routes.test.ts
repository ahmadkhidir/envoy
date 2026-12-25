import { afterEach, describe, expect, it } from "vitest";
import { buildApp } from "../../server.js";
import { createLogger } from "../../shared/logger.js";
import { dispatchTelemetryEvent, type TelemetryLogger } from "../../shared/telemetry.js";
import {
  createModelGateway,
  type ModelUsageRecord,
} from "../../model-gateway/model-gateway.js";
import { createTestFirebase, type TestFirebaseHarness } from "../../../test/helpers/firebase.js";
import { createCoreService } from "../core/core-service.js";
import { InMemoryCoreStore } from "../core/in-memory-repository.js";
import { createSessionTurnProcessor } from "../orchestrator/session-turn.js";
import { createRetrieval } from "../retrieval/retrieval.js";
import { InMemorySecretsStore, type StoredProviderTokens } from "./secrets-store.js";
import type { TransportFetch } from "./providers/types.js";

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

const PROVIDER_ENV = {
  GOOGLE_CLIENT_ID: "google-id",
  GOOGLE_CLIENT_SECRET: "google-secret",
  GOOGLE_REDIRECT_URI: "http://localhost/callback/google",
  MICROSOFT_CLIENT_ID: "ms-id",
  MICROSOFT_CLIENT_SECRET: "ms-secret",
  MICROSOFT_REDIRECT_URI: "http://localhost/callback/microsoft",
  MICROSOFT_TENANT_ID: "common",
  STRIPE_SECRET_KEY: "sk_test_envoy",
  STRIPE_PAYMENT_METHOD_ID: "pm_test_card",
};

interface HarnessOptions {
  fetchHandler: (call: FetchCall) => Response | Promise<Response>;
  env?: Record<string, string | undefined>;
  modelText?: string;
}

async function makeHarness(options: HarnessOptions) {
  const store = new InMemoryCoreStore();
  const secretsStore = new InMemorySecretsStore();
  const telemetry: Record<string, unknown>[] = [];
  const usageRecords: ModelUsageRecord[] = [];
  const modelCalls: { featureId: string; messages: { role: string; content: string }[] }[] = [];
  const fetchStub = createFetchStub(options.fetchHandler);
  const firebase: TestFirebaseHarness = createTestFirebase();
  let sequence = 0;
  const createId = () => `p4-${++sequence}`;
  let tick = Date.parse("2026-12-25T10:00:00.000Z");
  const now = () => new Date((tick += 1000));
  const telemetryLogger: TelemetryLogger = {
    info: (object: Record<string, unknown>) => {
      telemetry.push(object);
    },
  };
  const env = options.env ?? PROVIDER_ENV;
  const gateway = createModelGateway({
    config: { mode: "live", apiKey: "test", timeoutMs: 5000 },
    recorder: {
      recordUsage: async (record) => {
        usageRecords.push(record);
      },
    },
    liveCaller: async ({ messages }) => {
      modelCalls.push({
        featureId: "unknown",
        messages: messages.map((m) => ({ role: m.role, content: m.content })),
      });
      return {
        text: options.modelText ?? "Session answer from your personal agent.",
        finishReason: "stop",
        usage: { inputTokens: 12, outputTokens: 8 },
      };
    },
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
    env,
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
    telemetryLogger,
    logger: createLogger("silent"),
    now,
    createId,
    env,
    providerFetch: fetchStub.fetch,
    secretsStore,
    actionExecutor: core.tools,
  });
  processorRef.current = processor;
  const app = buildApp({
    logger: createLogger("silent"),
    core,
  });

  async function signIn(email: string, name?: string): Promise<SignInResult> {
    const response = await app.inject({
      method: "POST",
      url: "/auth/sign-in",
      payload: {
        email,
        providerAccessToken: firebase.tokenFor(
          email,
          name ? { name } : {},
        ),
      },
    });
    expect(response.statusCode).toBe(200);
    return body<SignInResult>(response);
  }

  return {
    store,
    secretsStore,
    telemetry,
    usageRecords,
    modelCalls,
    fetchCalls: fetchStub.calls,
    gateway,
    processor,
    createId,
    now,
    core,
    app,
    signIn,
  };
}

function auth(token: string) {
  return { authorization: `Bearer ${token}` };
}

function googleOAuthHandler(
  call: FetchCall,
  overrides: {
    tokenStatus?: number;
    calendarStatus?: number;
  } = {},
): Response | null {
  if (call.url === "https://oauth2.googleapis.com/token") {
    if (overrides.tokenStatus && overrides.tokenStatus !== 200) {
      return json(overrides.tokenStatus, { error: "invalid_grant" });
    }
    return json(200, {
      access_token: "google-access-token",
      refresh_token: "google-refresh-token",
      expires_in: 3600,
      token_type: "Bearer",
      scope: "openid email https://www.googleapis.com/auth/gmail.send https://www.googleapis.com/auth/calendar.events",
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
  if (call.url === "https://gmail.googleapis.com/gmail/v1/users/me/messages/send") {
    return json(200, { id: "gmail-msg-1" });
  }
  if (
    call.url ===
    "https://www.googleapis.com/calendar/v3/calendars/primary/events"
  ) {
    if (overrides.calendarStatus && overrides.calendarStatus !== 200) {
      return json(overrides.calendarStatus, { error: "failed" });
    }
    return json(200, { id: "google-event-1", htmlLink: "https://calendar.example/1" });
  }
  if (
    call.url.startsWith(
      "https://www.googleapis.com/calendar/v3/calendars/primary/events/",
    ) &&
    call.method === "DELETE"
  ) {
    return new Response(null, { status: 204 });
  }
  if (
    call.url.startsWith(
      "https://www.googleapis.com/calendar/v3/calendars/primary/events/",
    ) &&
    call.method === "PATCH"
  ) {
    return json(200, { id: "google-event-1" });
  }
  return null;
}

describe("phase 4 connected accounts, actions, action log, and undo (FEAT-008/009, C-044..C-051)", () => {
  const apps: ReturnType<typeof buildApp>[] = [];
  afterEach(async () => {
    while (apps.length > 0) {
      await apps.pop()?.close();
    }
  });

  it("C-044..C-046: OAuth handoff keeps tokens in the Secrets Store, projections omit references, disconnect revokes and deletes the secret", async () => {
    const harness = await makeHarness({
      fetchHandler: (call) => googleOAuthHandler(call) ?? json(404, {}),
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const jonas = await harness.signIn("jonas@example.com", "Jonas");

    const connected = await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "auth-code-1",
        codeVerifier: "google-pkce-verifier-1",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    expect(connected.statusCode).toBe(201);
    const projection = body<Record<string, unknown>>(connected);
    expect(projection).toMatchObject({
      accountId: maya.account.id,
      provider: "google",
      providerAccountLabel: "elena.google@example.com",
      status: "connected",
    });
    expect(projection).not.toHaveProperty("secretReference");
    expect(projection).not.toHaveProperty("externalAccountId");
    expect(JSON.stringify(projection)).not.toContain("google-access-token");
    expect(JSON.stringify(projection)).not.toContain("google-refresh-token");
    expect(JSON.stringify(projection)).not.toContain("google-pkce-verifier-1");
    expect(JSON.stringify(projection)).not.toContain(
      "com.example.mobile:/oauthredirect",
    );
    const tokenExchange = harness.fetchCalls.find(
      (call) => call.url === "https://oauth2.googleapis.com/token",
    );
    expect(tokenExchange?.body).toContain("grant_type=authorization_code");
    expect(tokenExchange?.body).toContain("code=auth-code-1");
    expect(tokenExchange?.body).toContain("code_verifier=google-pkce-verifier-1");
    expect(tokenExchange?.body).toContain(
      "redirect_uri=com.example.mobile%3A%2Foauthredirect",
    );

    const stored = [...harness.store.connectedAccounts.values()][0];
    expect(stored?.secretReference).toBeTruthy();
    const tokens = await harness.secretsStore.get<StoredProviderTokens>(
      stored?.secretReference as string,
    );
    expect(tokens).toMatchObject({
      accessToken: "google-access-token",
      refreshToken: "google-refresh-token",
      externalAccountId: "google-sub-123",
    });
    // Raw token values never enter the relational schema record.
    expect(JSON.stringify(stored)).not.toContain("google-access-token");

    const listed = await harness.app.inject({
      method: "GET",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
    });
    expect(listed.statusCode).toBe(200);
    const listedBody = body<Record<string, unknown>[]>(listed);
    expect(listedBody).toHaveLength(1);
    expect(listedBody[0]).not.toHaveProperty("secretReference");
    expect(listedBody[0]).not.toHaveProperty("externalAccountId");

    // Duplicate account connection conflicts (C-045 409).
    const duplicate = await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "auth-code-2",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    expect(duplicate.statusCode).toBe(409);

    // Another owner sees an empty list and gets 404 on disconnect.
    const foreign = await harness.app.inject({
      method: "DELETE",
      url: `/connected-accounts/${stored?.id}`,
      headers: auth(jonas.accessToken),
    });
    expect(foreign.statusCode).toBe(404);
    expect(
      await harness.secretsStore.has(stored?.secretReference as string),
    ).toBe(true);

    const disconnected = await harness.app.inject({
      method: "DELETE",
      url: `/connected-accounts/${stored?.id}`,
      headers: auth(maya.accessToken),
    });
    expect(disconnected.statusCode).toBe(200);
    expect(body<Record<string, unknown>>(disconnected)).toMatchObject({
      id: stored?.id,
      status: "revoked",
    });
    expect(body<Record<string, unknown>>(disconnected).revokedAt).toBeTruthy();
    expect(
      await harness.secretsStore.has(stored?.secretReference as string),
    ).toBe(false);
    expect(
      harness.fetchCalls.some((call) => call.url === "https://oauth2.googleapis.com/revoke"),
    ).toBe(true);
    // Disconnect is audited.
    const audits = [...harness.store.actionLogEntries.values()];
    expect(
      audits.some(
        (entry) =>
          entry.accountId === maya.account.id && entry.summary.includes("disconnected"),
      ),
    ).toBe(true);
  });

  it("missing provider config fails fast naming the config variables and never creates an account", async () => {
    const harness = await makeHarness({
      fetchHandler: () => json(500, {}),
      env: {},
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const response = await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "code",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    expect(response.statusCode).toBe(500);
    const error = body<{ message: string }>(response);
    expect(error.message).toContain("GOOGLE_CLIENT_ID");
    expect(error.message).toContain("GOOGLE_CLIENT_SECRET");
    expect(harness.store.connectedAccounts.size).toBe(0);
    expect(harness.fetchCalls).toHaveLength(0);

    const microsoft = await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "microsoft",
        authorizationCode: "code",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    expect(microsoft.statusCode).toBe(500);
    expect(body<{ message: string }>(microsoft).message).toContain(
      "MICROSOFT_CLIENT_ID",
    );
  });

  it("C-045 requires codeVerifier and redirectUri and maps provider rejection to a clean 400 with no account stored", async () => {
    const harness = await makeHarness({
      fetchHandler: (call) =>
        call.url === "https://oauth2.googleapis.com/token"
          ? json(400, { error: "invalid_grant" })
          : json(404, {}),
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");

    const missing = await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: { provider: "google", authorizationCode: "code" },
    });
    expect(missing.statusCode).toBe(400);
    expect(harness.fetchCalls).toHaveLength(0);

    const rejected = await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "transport-code",
        codeVerifier: "transport-verifier",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    expect(rejected.statusCode).toBe(400);
    const error = body<{ code: string; message: string }>(rejected);
    expect(error.code).toBe("bad_request");
    expect(error.message).not.toContain("transport-verifier");
    expect(error.message).not.toContain("transport-code");
    expect(error.message).not.toContain("google-secret");
    expect(harness.store.connectedAccounts.size).toBe(0);
    const tokenCall = harness.fetchCalls.find(
      (call) => call.url === "https://oauth2.googleapis.com/token",
    );
    expect(tokenCall?.body).toContain("code_verifier=transport-verifier");
    expect(tokenCall?.body).toContain(
      "redirect_uri=com.example.mobile%3A%2Foauthredirect",
    );
  });

  it("permitted calendar action executes through Google, reports to the owning session, logs audited entries, and undoes at the provider with an appended entry", async () => {
    const proposed = JSON.stringify({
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
      fetchHandler: (call) => googleOAuthHandler(call) ?? json(404, {}),
      modelText: proposed,
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const connected = await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "auth-code",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    expect(connected.statusCode).toBe(201);
    const rule = await harness.app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(maya.accessToken),
      payload: {
        actionCategory: "scheduling",
        scopeType: "allFriends",
        effect: "allow",
      },
    });
    expect(rule.statusCode).toBe(201);
    const session = await harness.app.inject({
      method: "POST",
      url: "/owner-sessions",
      headers: auth(maya.accessToken),
    });
    const ownerSessionId = body<{ id: string }>(session).id;
    const sent = await harness.app.inject({
      method: "POST",
      url: `/owner-sessions/${ownerSessionId}/messages`,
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
    expect(actions[0]).not.toHaveProperty("idempotencyKey");
    expect(String(actions[0]?.resultSummary)).toContain("Calendar event created");
    const connectedActionId = actions[0]?.id as string;

    const calendarCall = harness.fetchCalls.find(
      (call) =>
        call.url ===
          "https://www.googleapis.com/calendar/v3/calendars/primary/events" &&
        call.method === "POST",
    );
    expect(calendarCall).toBeDefined();
    expect(calendarCall?.headers.get("authorization")).toBe(
      "Bearer google-access-token",
    );
    expect(calendarCall?.headers.get("idempotency-key")).toBeTruthy();

    // Result reported back to the owning session.
    const messages = body<{ senderKind: string; body: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: `/owner-sessions/${ownerSessionId}/messages`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(
      messages.some(
        (message) =>
          message.senderKind === "personalAgent" &&
          message.body.includes("Calendar event created"),
      ),
    ).toBe(true);

    // Model step recorded through the gateway with EVT-015 (FEAT-008).
    expect(
      harness.usageRecords.some((record) => record.featureId === "FEAT-008"),
    ).toBe(true);
    const events = harness.telemetry
      .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
      .filter((event): event is Record<string, unknown> => event !== undefined);
    const modelEvent = events.find(
      (event) =>
        event["event_name"] === "model_step_completed" &&
        (event["properties"] as Record<string, unknown>)["featureId"] === "FEAT-008",
    );
    expect(modelEvent).toBeDefined();
    const actionEvents = events.filter(
      (event) => event["event_name"] === "connected_action_completed",
    );
    expect(actionEvents).toHaveLength(1);
    expect((actionEvents[0]?.["properties"] as Record<string, unknown>)["status"]).toBe(
      "executed",
    );

    // Action log entry is completed with undo available.
    const log = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    expect(log.length).toBeGreaterThanOrEqual(1);
    const actionEntry = log.find(
      (entry) => entry.connectedActionId === connectedActionId,
    );
    expect(actionEntry).toMatchObject({
      actorKind: "personalAgent",
      ownerSessionId,
      connectedActionId,
      outcome: "completed",
      undoStatus: "available",
    });
    const originalBefore = { ...actionEntry };

    // Undo reverses at Google and appends a new entry; original unchanged.
    const undone = await harness.app.inject({
      method: "POST",
      url: `/action-log/${actionEntry?.id}/undo`,
      headers: auth(maya.accessToken),
    });
    expect(undone.statusCode).toBe(200);
    const undoEntry = body<Record<string, unknown>>(undone);
    expect(undoEntry).toMatchObject({
      relatedEntryId: actionEntry?.id,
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
        url: `/action-log/${actionEntry?.id}`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(originalAfter).toEqual(originalBefore);
    const evt011 = events.find(
      (event) => event["event_name"] === "agent_action_overridden",
    );
    // The capture above is the live array; re-query through a fresh dispatch check below.
    void evt011;

    // Every captured telemetry event validates and contains ids only.
    for (const event of events) {
      const seen: Record<string, unknown>[] = [];
      dispatchTelemetryEvent(
        { info: (object) => seen.push(object) },
        event,
      );
    }
    const afterUndo = harness.telemetry
      .map((row) => row["telemetry"] as Record<string, unknown> | undefined)
      .filter((event): event is Record<string, unknown> => event !== undefined);
    expect(
      afterUndo.some(
        (event) =>
          event["event_name"] === "agent_action_overridden" &&
          (event["properties"] as Record<string, unknown>)["overrideKind"] ===
            "reversed",
      ),
    ).toBe(true);
    const serialized = JSON.stringify(afterUndo);
    for (const forbidden of [
      "google-access-token",
      "google-refresh-token",
      "Dentist appointment",
      "jonas@example.com",
      "calendar.example",
    ]) {
      expect(serialized).not.toContain(forbidden);
    }
  });

  it("non-undoable email send states undo unavailable; C-051 appends undoUnavailable without a provider call", async () => {
    const harness = await makeHarness({
      fetchHandler: (call) => googleOAuthHandler(call) ?? json(404, {}),
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "code",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    const agent = await harness.store.findPersonalAgentByAccountId(maya.account.id);
    await harness.app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(maya.accessToken),
      payload: {
        actionCategory: "messaging",
        scopeType: "allFriends",
        effect: "allow",
      },
    });
    const result = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      actionType: "emailSend",
      targetSummary: "Email Sam about Saturday",
      parameters: {
        to: "sam@example.com",
        subject: "Saturday",
        body: "Are we still on for Saturday?",
      },
      idempotencyKey: "email-1",
      actionCategory: "messaging",
    });
    expect(result.status).toBe("executed");
    const log = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    const entry = log.find(
      (row) => row.connectedActionId === result.connectedActionId,
    );
    expect(entry).toMatchObject({
      outcome: "completed",
      undoStatus: "unavailable",
    });
    const undo = await harness.app.inject({
      method: "POST",
      url: `/action-log/${entry?.id}/undo`,
      headers: auth(maya.accessToken),
    });
    expect(undo.statusCode).toBe(200);
    expect(body<Record<string, unknown>>(undo)).toMatchObject({
      relatedEntryId: entry?.id,
      outcome: "undoUnavailable",
      undoStatus: "unavailable",
    });
  });

  it("policy/approval/spend gates run before Stripe; denied approval executes nothing; approved purchase completes once and reports cost; duplicate idempotency does not recharge", async () => {
    const harness = await makeHarness({
      fetchHandler: (call) => {
        const google = googleOAuthHandler(call);
        if (google) return google;
        if (call.url === "https://api.stripe.com/v1/payment_intents") {
          return json(200, { id: "pi_test_1", status: "succeeded" });
        }
        return json(404, {});
      },
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "code",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    const agent = await harness.store.findPersonalAgentByAccountId(maya.account.id);
    const connectedAccount = [...harness.store.connectedAccounts.values()][0];
    // Policy allow purchases, but spend limit $5.00 makes a $10 purchase
    // approval-required before any Stripe call.
    await harness.app.inject({
      method: "PATCH",
      url: "/me",
      headers: auth(maya.accessToken),
      payload: { spendLimitMinor: 500, spendCurrency: "USD" },
    });
    await harness.app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(maya.accessToken),
      payload: {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "allow",
      },
    });
    const stripeCallCount = () =>
      harness.fetchCalls.filter((call) => call.url.endsWith("/v1/payment_intents"))
        .length;

    const pending = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId: connectedAccount?.id,
      actionType: "purchase",
      targetSummary: "Buy the blue notebook",
      parameters: {
        amountMinor: 1000,
        amountCurrency: "USD",
        description: "Blue notebook",
      },
      amountMinor: 1000,
      amountCurrency: "USD",
      idempotencyKey: "purchase-1",
      actionCategory: "purchases",
    });
    expect(pending.outcome).toBe("approvalRequired");
    expect(stripeCallCount()).toBe(0);
    const approvalRequestId = pending.approvalRequestId as string;
    expect(approvalRequestId).toBeTruthy();
    const approvals = body<{ id: string; status: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: "/approval-requests?status=pending",
        headers: auth(maya.accessToken),
      }),
    );
    expect(approvals.some((row) => row.id === approvalRequestId)).toBe(true);

    const approved = await harness.app.inject({
      method: "POST",
      url: `/approval-requests/${approvalRequestId}/decision`,
      headers: auth(maya.accessToken),
      payload: { status: "approved" },
    });
    expect(approved.statusCode).toBe(200);
    expect(stripeCallCount()).toBe(1);
    const stripeCall = harness.fetchCalls.find((call) =>
      call.url.endsWith("/v1/payment_intents"),
    );
    expect(stripeCall?.headers.get("authorization")).toBe(
      "Bearer sk_test_envoy",
    );
    expect(stripeCall?.headers.get("idempotency-key")).toBe("purchase-1");
    expect(stripeCall?.body).toContain("amount=1000");
    expect(stripeCall?.body).toContain("currency=usd");

    const actions = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/connected-actions",
        headers: auth(maya.accessToken),
      }),
    );
    expect(actions).toHaveLength(1);
    expect(actions[0]).toMatchObject({
      actionType: "purchase",
      amountMinor: 1000,
      amountCurrency: "USD",
      status: "executed",
    });
    expect(String(actions[0]?.resultSummary)).toContain("USD 10.00");
    // The exact connected action is readable for the owner and 404 for another.
    const detail = await harness.app.inject({
      method: "GET",
      url: `/connected-actions/${actions[0]?.id}`,
      headers: auth(maya.accessToken),
    });
    expect(detail.statusCode).toBe(200);
    const jonas = await harness.signIn("jonas@example.com", "Jonas");
    const foreignDetail = await harness.app.inject({
      method: "GET",
      url: `/connected-actions/${actions[0]?.id}`,
      headers: auth(jonas.accessToken),
    });
    expect(foreignDetail.statusCode).toBe(404);

    // Duplicate idempotency key never charges twice.
    const duplicate = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId: connectedAccount?.id,
      actionType: "purchase",
      targetSummary: "Buy the blue notebook",
      parameters: {
        amountMinor: 1000,
        amountCurrency: "USD",
        description: "Blue notebook",
      },
      amountMinor: 1000,
      amountCurrency: "USD",
      idempotencyKey: "purchase-1",
      actionCategory: "purchases",
      approvalRequestId,
    });
    expect(duplicate.duplicate).toBe(true);
    expect(duplicate.status).toBe("executed");
    expect(stripeCallCount()).toBe(1);

    // A denied approval executes nothing and logs the denial.
    const pending2 = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId: connectedAccount?.id,
      actionType: "purchase",
      targetSummary: "Buy the red notebook",
      parameters: {
        amountMinor: 2000,
        amountCurrency: "USD",
        description: "Red notebook",
      },
      amountMinor: 2000,
      amountCurrency: "USD",
      idempotencyKey: "purchase-2",
      actionCategory: "purchases",
    });
    expect(pending2.outcome).toBe("approvalRequired");
    const denied = await harness.app.inject({
      method: "POST",
      url: `/approval-requests/${pending2.approvalRequestId}/decision`,
      headers: auth(maya.accessToken),
      payload: { status: "denied" },
    });
    expect(denied.statusCode).toBe(200);
    expect(stripeCallCount()).toBe(1);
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
          entry.connectedActionId === pending2.connectedActionId &&
          entry.outcome === "denied",
      ),
    ).toBe(true);
    expect(
      log.some(
        (entry) =>
          entry.connectedActionId === pending2.connectedActionId &&
          entry.outcome === "completed",
      ),
    ).toBe(false);
  });

  it("unknown purchase outcome after provider failure is never retried automatically and asks the owner how to proceed", async () => {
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
    await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "code",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    const agent = await harness.store.findPersonalAgentByAccountId(maya.account.id);
    const connectedAccount = [...harness.store.connectedAccounts.values()][0];
    await harness.app.inject({
      method: "PATCH",
      url: "/me",
      headers: auth(maya.accessToken),
      payload: { spendLimitMinor: 5000, spendCurrency: "USD" },
    });
    await harness.app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(maya.accessToken),
      payload: {
        actionCategory: "purchases",
        scopeType: "allFriends",
        effect: "allow",
      },
    });
    const sessionId = body<{ id: string }>(
      await harness.app.inject({
        method: "POST",
        url: "/owner-sessions",
        headers: auth(maya.accessToken),
      }),
    ).id;
    const first = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId: connectedAccount?.id,
      ownerSessionId: sessionId,
      actionType: "purchase",
      targetSummary: "Buy concert tickets",
      parameters: {
        amountMinor: 2000,
        amountCurrency: "USD",
        description: "Concert tickets",
      },
      amountMinor: 2000,
      amountCurrency: "USD",
      idempotencyKey: "purchase-unknown",
      actionCategory: "purchases",
    });
    expect(first.status).toBe("unknown");
    expect(first.outcome).toBe("unknown");
    expect(first.resultSummary).toContain("how you want to proceed");
    const stored = await harness.store.findConnectedActionByIdempotencyKey(
      "purchase-unknown",
    );
    expect(stored?.status).toBe("unknown");
    expect(stored?.completedAt).toBeNull();

    const messages = body<{ body: string }[]>(
      await harness.app.inject({
        method: "GET",
        url: `/owner-sessions/${sessionId}/messages`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(messages.some((m) => m.body.includes("won't retry"))).toBe(true);

    const stripeCallsBefore = harness.fetchCalls.filter((call) =>
      call.url.endsWith("/v1/payment_intents"),
    ).length;
    const retry = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      connectedAccountId: connectedAccount?.id,
      ownerSessionId: sessionId,
      actionType: "purchase",
      targetSummary: "Buy concert tickets",
      parameters: {
        amountMinor: 2000,
        amountCurrency: "USD",
        description: "Concert tickets",
      },
      amountMinor: 2000,
      amountCurrency: "USD",
      idempotencyKey: "purchase-unknown",
      actionCategory: "purchases",
    });
    expect(retry.status).toBe("unknown");
    expect(retry.duplicate).toBe(true);
    expect(
      harness.fetchCalls.filter((call) =>
        call.url.endsWith("/v1/payment_intents"),
      ).length,
    ).toBe(stripeCallsBefore);
  });

  it("revoked access mid-task stops remaining steps and names the account to reconnect; unsupported action fails only its step; each outcome reported", async () => {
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
    await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "code",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    const agent = await harness.store.findPersonalAgentByAccountId(maya.account.id);
    const connectedAccount = [...harness.store.connectedAccounts.values()][0];
    await harness.app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(maya.accessToken),
      payload: {
        actionCategory: "scheduling",
        scopeType: "allFriends",
        effect: "allow",
      },
    });

    // Unsupported first step fails alone; the next unrelated step completes;
    // the third step hits revoked provider access and stops a fourth.
    const batch = await harness.core.tools.executeSteps({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      steps: [
        {
          idempotencyKey: "batch-unsupported",
          actionType: "other",
          targetSummary: "Do something unsupported",
          parameters: {},
          actionCategory: "scheduling",
        },
        {
          idempotencyKey: "batch-1",
          actionType: "calendarCreate",
          targetSummary: "Dentist",
          parameters: {
            summary: "Dentist",
            start: "2026-12-26T10:00:00.000Z",
            end: "2026-12-26T11:00:00.000Z",
          },
          actionCategory: "scheduling",
          connectedAccountId: connectedAccount?.id,
        },
        {
          idempotencyKey: "batch-2",
          actionType: "calendarCreate",
          targetSummary: "Checkup",
          parameters: {
            summary: "Checkup",
            start: "2026-12-27T10:00:00.000Z",
            end: "2026-12-27T11:00:00.000Z",
          },
          actionCategory: "scheduling",
          connectedAccountId: connectedAccount?.id,
        },
        {
          idempotencyKey: "batch-3",
          actionType: "calendarCreate",
          targetSummary: "Later step",
          parameters: {
            summary: "Later",
            start: "2026-12-28T10:00:00.000Z",
            end: "2026-12-28T11:00:00.000Z",
          },
          actionCategory: "scheduling",
          connectedAccountId: connectedAccount?.id,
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
      connectedAccount?.id,
    );
    expect(batch.results[3]?.outcome).toBe("skipped");
    expect(batch.stopped).toBe(true);
    expect(calendarPosts).toBe(2);
    // Provider 401 revoked access and deleted the secret immediately.
    const updatedAccount = harness.store.connectedAccounts.get(
      connectedAccount?.id as string,
    );
    expect(updatedAccount?.status).toBe("revoked");
    expect(
      await harness.secretsStore.has(connectedAccount?.secretReference as string),
    ).toBe(false);
  });

  it("failed undo at the provider appends a failed entry while the original entry stays unchanged", async () => {
    const harness = await makeHarness({
      fetchHandler: (call) => {
        const google = googleOAuthHandler(call);
        if (google) {
          if (call.method === "DELETE" && call.url.endsWith("/events/google-event-1")) {
            return json(500, { error: "backend_error" });
          }
          return google;
        }
        return json(404, {});
      },
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    await harness.app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth(maya.accessToken),
      payload: {
        provider: "google",
        authorizationCode: "code",
        codeVerifier: "pkce-verifier-123",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    await harness.app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth(maya.accessToken),
      payload: {
        actionCategory: "scheduling",
        scopeType: "allFriends",
        effect: "allow",
      },
    });
    const agent = await harness.store.findPersonalAgentByAccountId(maya.account.id);
    const result = await harness.core.tools.executeAction({
      accountId: maya.account.id,
      personalAgentId: agent?.id,
      actionType: "calendarCreate",
      targetSummary: "Dentist",
      parameters: {
        summary: "Dentist",
        start: "2026-12-26T10:00:00.000Z",
        end: "2026-12-26T11:00:00.000Z",
      },
      actionCategory: "scheduling",
      idempotencyKey: "undo-fails-1",
    });
    expect(result.status).toBe("executed");
    const original = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    ).find((row) => row.connectedActionId === result.connectedActionId);
    const undo = await harness.app.inject({
      method: "POST",
      url: `/action-log/${original?.id}/undo`,
      headers: auth(maya.accessToken),
    });
    expect(undo.statusCode).toBe(200);
    expect(body<Record<string, unknown>>(undo)).toMatchObject({
      relatedEntryId: original?.id,
      outcome: "failed",
      undoStatus: "failed",
    });
    const detail = body<Record<string, unknown>>(
      await harness.app.inject({
        method: "GET",
        url: `/action-log/${original?.id}`,
        headers: auth(maya.accessToken),
      }),
    );
    expect(detail).toEqual(original);
  });

  it("action log C-049 newest-first, C-050 detail, owner-scoped 404, and every agent exchange logged", async () => {
    const harness = await makeHarness({
      fetchHandler: () => json(404, {}),
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const jonas = await harness.signIn("jonas@example.com", "Jonas");
    const sessionId = body<{ id: string }>(
      await harness.app.inject({
        method: "POST",
        url: "/owner-sessions",
        headers: auth(maya.accessToken),
      }),
    ).id;
    await harness.app.inject({
      method: "POST",
      url: `/owner-sessions/${sessionId}/messages`,
      headers: auth(maya.accessToken),
      payload: { body: "What did we decide about the picnic?" },
    });
    const entryList = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    expect(entryList.length).toBeGreaterThanOrEqual(1);
    const exchange = entryList[0];
    expect(exchange).toMatchObject({
      accountId: maya.account.id,
      actorKind: "personalAgent",
      ownerSessionId: sessionId,
      outcome: "completed",
      undoStatus: "unavailable",
    });
    expect(exchange).not.toHaveProperty("personalAgentId", null);

    const detail = await harness.app.inject({
      method: "GET",
      url: `/action-log/${exchange?.id}`,
      headers: auth(maya.accessToken),
    });
    expect(detail.statusCode).toBe(200);
    const foreign = await harness.app.inject({
      method: "GET",
      url: `/action-log/${exchange?.id}`,
      headers: auth(jonas.accessToken),
    });
    expect(foreign.statusCode).toBe(404);
    const foreignUndo = await harness.app.inject({
      method: "POST",
      url: `/action-log/${exchange?.id}/undo`,
      headers: auth(jonas.accessToken),
    });
    expect(foreignUndo.statusCode).toBe(404);
    const foreignList = body<unknown[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(jonas.accessToken),
      }),
    );
    expect(foreignList).toHaveLength(0);

    // Newest first after a second entry.
    await harness.app.inject({
      method: "POST",
      url: `/owner-sessions/${sessionId}/messages`,
      headers: auth(maya.accessToken),
      payload: { body: "Thanks, anything else?" },
    });
    const after = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    expect(after.length).toBeGreaterThanOrEqual(2);
    expect(Date.parse(after[0]?.createdAt as string)).toBeGreaterThanOrEqual(
      Date.parse(after[1]?.createdAt as string),
    );
  });

  it("C-049/C-050 project owner-scoped actorDisplayName and omit it for system entries; C-051 stays bare", async () => {
    const harness = await makeHarness({
      fetchHandler: () => json(404, {}),
    });
    apps.push(harness.app);
    const maya = await harness.signIn("maya@example.com", "Maya");
    const jonas = await harness.signIn("jonas@example.com", "Jonas");
    const sessionId = body<{ id: string }>(
      await harness.app.inject({
        method: "POST",
        url: "/owner-sessions",
        headers: auth(maya.accessToken),
      }),
    ).id;
    await harness.app.inject({
      method: "POST",
      url: `/owner-sessions/${sessionId}/messages`,
      headers: auth(maya.accessToken),
      payload: { body: "What did we decide about the picnic?" },
    });
    const listed = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    const agentEntry = listed.find(
      (entry) => entry["actorKind"] === "personalAgent",
    );
    expect(agentEntry).toMatchObject({
      actorDisplayName: "Maya",
      accountId: maya.account.id,
    });
    expect(typeof agentEntry?.["personalAgentId"]).toBe("string");
    const detail = await harness.app.inject({
      method: "GET",
      url: `/action-log/${agentEntry?.id}`,
      headers: auth(maya.accessToken),
    });
    expect(detail.statusCode).toBe(200);
    expect(body<Record<string, unknown>>(detail)).toMatchObject({
      actorDisplayName: "Maya",
    });
    const foreignList = body<unknown[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(jonas.accessToken),
      }),
    );
    expect(foreignList).toHaveLength(0);

    // System/support entries without personalAgentId carry no actor name.
    harness.store.actionLogEntries.set("system-entry-1", {
      id: "system-entry-1",
      accountId: maya.account.id,
      personalAgentId: null,
      actorKind: "system",
      ownerSessionId: null,
      friendThreadId: null,
      approvalRequestId: null,
      connectedActionId: null,
      summary: "Session refresh token reuse detected; session revoked.",
      outcome: "denied",
      undoStatus: "notApplicable",
      relatedEntryId: null,
      createdAt: harness.now(),
    });
    const withSystem = body<Record<string, unknown>[]>(
      await harness.app.inject({
        method: "GET",
        url: "/action-log",
        headers: auth(maya.accessToken),
      }),
    );
    const systemEntry = withSystem.find(
      (entry) => entry["id"] === "system-entry-1",
    );
    expect(systemEntry).toBeTruthy();
    expect(systemEntry).not.toHaveProperty("actorDisplayName");
    const systemDetail = await harness.app.inject({
      method: "GET",
      url: "/action-log/system-entry-1",
      headers: auth(maya.accessToken),
    });
    expect(systemDetail.statusCode).toBe(200);
    expect(body<Record<string, unknown>>(systemDetail)).not.toHaveProperty(
      "actorDisplayName",
    );

    // C-051 undo keeps the bare ActionLogEntry response shape.
    const undo = await harness.app.inject({
      method: "POST",
      url: `/action-log/${agentEntry?.id}/undo`,
      headers: auth(maya.accessToken),
    });
    expect(undo.statusCode).toBe(200);
    expect(body<Record<string, unknown>>(undo)).not.toHaveProperty(
      "actorDisplayName",
    );
  });
});
