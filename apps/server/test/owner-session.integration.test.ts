import { describe, expect, it } from "vitest";
import { buildApp } from "../src/server.js";
import { createLogger } from "../src/shared/logger.js";
import {
  createModelGateway,
  createPinnedLiveModelGateway,
  type ModelUsageRecord,
} from "../src/model-gateway/model-gateway.js";
import { createCoreService } from "../src/modules/core/core-service.js";
import { InMemoryCoreStore } from "../src/modules/core/in-memory-repository.js";
import { createSessionTurnProcessor } from "../src/modules/orchestrator/session-turn.js";
import { createRetrieval } from "../src/modules/retrieval/retrieval.js";
import { createTestFirebase } from "./helpers/firebase.js";

/**
 * Owner-session turn integration (FEAT-003, C-021): an owner message
 * submitted over HTTP runs the real queued-step processor (policy
 * gate, session-scoped retrieval, pinned-model gateway) and the agent
 * reply is persisted and readable via C-020. Offline, the model
 * transport is stubbed only at the AI SDK boundary; the live-model
 * case below runs only when OWNER_SESSION_LIVE_MODEL_TEST=true (with
 * OPENCODE_GO_API_KEY set) and is skipped — with this reason stated in
 * its name — on every other run, so no default test makes a live call.
 */

const LIVE_MODEL_ENABLED = process.env["OWNER_SESSION_LIVE_MODEL_TEST"] === "true";

interface SignInResult {
  accessToken: string;
  account: { id: string };
}

async function bootWithGateway(
  gateway: ReturnType<typeof createModelGateway>,
) {
  const store = new InMemoryCoreStore();
  const firebase = createTestFirebase();
  let sequence = 0;
  const createId = () => `id-${++sequence}`;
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
  const app = buildApp({ logger: createLogger("silent"), core });
  return { app, store, firebase };
}

async function signInAndSession(
  app: ReturnType<typeof buildApp>,
  firebase: ReturnType<typeof createTestFirebase>,
) {
  const email = "maya@example.com";
  const signed = await app.inject({
    method: "POST",
    url: "/auth/sign-in",
    payload: { email, providerAccessToken: firebase.tokenFor(email) },
  });
  expect(signed.statusCode).toBe(200);
  const tokens = signed.json() as SignInResult;
  const headers = { authorization: `Bearer ${tokens.accessToken}` };
  const created = await app.inject({
    method: "POST",
    url: "/owner-sessions",
    headers,
  });
  expect(created.statusCode).toBe(201);
  const session = created.json() as { id: string };
  return { headers, sessionId: session.id };
}

describe("owner-session turn (offline, SDK-boundary stub)", () => {
  it("persists the agent reply for a C-021 turn end to end", async () => {
    const usage: ModelUsageRecord[] = [];
    const gateway = createModelGateway({
      config: { mode: "live", apiKey: "test-key", timeoutMs: 5000 },
      recorder: {
        recordUsage: async (record) => {
          usage.push(record);
        },
      },
      liveCaller: async () => ({
        text: "Your tea is jasmine tea.",
        finishReason: "stop",
        usage: { inputTokens: 12, outputTokens: 6 },
      }),
    });
    const { app, firebase } = await bootWithGateway(gateway);
    try {
      const { headers, sessionId } = await signInAndSession(app, firebase);
      const sent = await app.inject({
        method: "POST",
        url: `/owner-sessions/${sessionId}/messages`,
        headers,
        payload: { body: "What is my favourite drink?" },
      });
      expect(sent.statusCode).toBe(202);

      const listed = await app.inject({
        method: "GET",
        url: `/owner-sessions/${sessionId}/messages`,
        headers,
      });
      expect(listed.statusCode).toBe(200);
      const messages = listed.json() as { senderKind: string; body: string }[];
      expect(messages.map((m) => m.senderKind)).toEqual(["owner", "personalAgent"]);
      expect(messages[1]?.body).toBe("Your tea is jasmine tea.");
      expect(usage).toHaveLength(1);
      expect(usage[0]).toMatchObject({
        featureId: "FEAT-003",
        modelVersion: "muse-ember-1.1",
      });
    } finally {
      await app.close();
    }
  });
});

describe.skipIf(!LIVE_MODEL_ENABLED)(
  "owner-session turn (live pinned model — skipped unless OWNER_SESSION_LIVE_MODEL_TEST=true with OPENCODE_GO_API_KEY set)",
  () => {
    it("executes a real muse-ember-1.1 gateway call and persists the reply", async () => {
      const usage: ModelUsageRecord[] = [];
      // Fail fast (named OPENCODE_GO_API_KEY config error) when the
      // explicit live flag is set without a key — never a fake answer.
      const gateway = createPinnedLiveModelGateway({
        apiKey: process.env["OPENCODE_GO_API_KEY"],
        recorder: {
          recordUsage: async (record) => {
            usage.push(record);
          },
        },
      });
      const { app, firebase } = await bootWithGateway(gateway);
      try {
        const { headers, sessionId } = await signInAndSession(app, firebase);
        const sent = await app.inject({
          method: "POST",
          url: `/owner-sessions/${sessionId}/messages`,
          headers,
          payload: { body: "Say hello in one short sentence." },
        });
        expect(sent.statusCode).toBe(202);
        const listed = await app.inject({
          method: "GET",
          url: `/owner-sessions/${sessionId}/messages`,
          headers,
        });
        const messages = listed.json() as { senderKind: string; body: string }[];
        const reply = messages.find((m) => m.senderKind === "personalAgent");
        expect(reply).toBeDefined();
        expect(reply?.body.trim()).not.toBe("");
        expect(reply?.body).not.toContain("deterministic mock response");
        expect(usage).toHaveLength(1);
        expect(usage[0]?.modelVersion).toBe("muse-ember-1.1");
      } finally {
        await app.close();
      }
    });
  },
);
