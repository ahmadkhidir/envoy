import { describe, expect, it } from "vitest";
import { buildApp } from "../src/server.js";
import { createLogger } from "../src/shared/logger.js";
import {
  createPinnedLiveModelGateway,
  type ModelUsageRecord,
} from "../src/model-gateway/model-gateway.js";
import { createCoreService } from "../src/modules/core/core-service.js";
import { InMemoryCoreStore } from "../src/modules/core/in-memory-repository.js";
import type {
  FriendThreadProjection,
  ThreadMessageProjection,
} from "../src/modules/core/projections.js";
import { createFriendThreadNegotiationProcessor } from "../src/modules/orchestrator/friend-thread-negotiation.js";
import { createTestFirebase } from "./helpers/firebase.js";

/**
 * Live-model friend-thread scenario (FEAT-005, NFR-021, ADR-002).
 * Skipped on every default offline run; runs only with
 * FRIEND_THREAD_LIVE_MODEL_TEST=true and a server-side
 * OPENCODE_GO_API_KEY, and fails fast naming the key when the flag is
 * set without it. Exercises the real pinned muse-ember-1.1 gateway
 * through one confirmed thread negotiation.
 */
const LIVE_ENABLED =
  process.env["FRIEND_THREAD_LIVE_MODEL_TEST"] === "true";

describe.skipIf(!LIVE_ENABLED)(
  "friend-thread negotiation (live pinned model — skipped unless FRIEND_THREAD_LIVE_MODEL_TEST=true with OPENCODE_GO_API_KEY set)",
  () => {
    it(
      "runs a confirmed thread through the live muse-ember-1.1 gateway and stamps every agent message",
      async () => {
        const usage: ModelUsageRecord[] = [];
        const gateway = createPinnedLiveModelGateway({
          apiKey: process.env["OPENCODE_GO_API_KEY"],
          recorder: {
            recordUsage: async (record) => {
              usage.push(record);
            },
          },
        });
        const store = new InMemoryCoreStore();
        const firebase = createTestFirebase();
        let sequence = 0;
        let clock = Date.parse("2026-12-20T10:00:00.000Z");
        const now = () => new Date((clock += 1));
        const createId = () => `live-${++sequence}`;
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
        const app = buildApp({ logger: createLogger("silent"), core });
        try {
          async function signIn(email: string, name: string) {
            const response = await app.inject({
              method: "POST",
              url: "/auth/sign-in",
              payload: {
                email,
                providerAccessToken: firebase.tokenFor(email, { name }),
              },
            });
            expect(response.statusCode).toBe(200);
            return response.json() as {
              accessToken: string;
              account: { id: string };
            };
          }
          const maya = await signIn("live-maya@example.com", "Maya");
          const jonas = await signIn("live-jonas@example.com", "Jonas");
          const auth = (token: string) => ({ authorization: `Bearer ${token}` });
          const invited = await app.inject({
            method: "POST",
            url: "/friendships",
            headers: auth(maya.accessToken),
            payload: { email: "live-jonas@example.com" },
          });
          expect(invited.statusCode).toBe(201);
          const friendshipId = (invited.json() as { id: string }).id;
          const accepted = await app.inject({
            method: "POST",
            url: `/friendships/${friendshipId}/consent-response`,
            headers: auth(jonas.accessToken),
            payload: { consentStatus: "consented" },
          });
          expect(accepted.statusCode).toBe(200);
          for (const actor of [maya, jonas]) {
            for (const actionCategory of ["messaging", "scheduling"]) {
              const rule = await app.inject({
                method: "POST",
                url: "/policy-rules",
                headers: auth(actor.accessToken),
                payload: {
                  actionCategory,
                  scopeType: "allFriends",
                  effect: "allow",
                },
              });
              expect(rule.statusCode).toBe(201);
            }
          }
          const session = await app.inject({
            method: "POST",
            url: "/owner-sessions",
            headers: auth(maya.accessToken),
          });
          const sessionId = (session.json() as { id: string }).id;
          const proposed = await app.inject({
            method: "POST",
            url: "/friend-threads",
            headers: auth(maya.accessToken),
            payload: {
              ownerSessionId: sessionId,
              purpose: "Coordinate a casual coffee meetup this weekend.",
              participantAccountIds: [jonas.account.id],
            },
          });
          expect(proposed.statusCode).toBe(201);
          const thread = proposed.json() as FriendThreadProjection;
          const confirmed = await app.inject({
            method: "POST",
            url: `/friend-threads/${thread.id}/joining-decision`,
            headers: auth(jonas.accessToken),
            payload: { joiningStatus: "confirmed" },
          });
          expect(confirmed.statusCode).toBe(200);

          const fetched = await app.inject({
            method: "GET",
            url: `/friend-threads/${thread.id}`,
            headers: auth(maya.accessToken),
          });
          const state = fetched.json() as FriendThreadProjection;
          expect([
            "proposed",
            "confirmed",
            "needsApproval",
            "blocked",
          ]).toContain(state.negotiationStatus);

          const listed = await app.inject({
            method: "GET",
            url: `/friend-threads/${thread.id}/messages`,
            headers: auth(maya.accessToken),
          });
          const messages = listed.json() as ThreadMessageProjection[];
          expect(messages.length).toBeGreaterThan(0);
          for (const message of messages) {
            expect(message.senderKind).toBe("personalAgent");
            expect(message.senderPersonalAgentId).toBeTruthy();
            expect(message.body).toContain("personal agent (AI)");
          }
          expect(usage.length).toBeGreaterThan(0);
          for (const record of usage) {
            expect(record).toMatchObject({
              featureId: "FEAT-005",
              provider: "opencode-go",
              modelVersion: "muse-ember-1.1",
              friendThreadId: thread.id,
            });
          }
        } finally {
          await app.close();
        }
      },
      120_000,
    );
  },
);
