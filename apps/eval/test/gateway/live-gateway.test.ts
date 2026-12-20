import { describe, expect, it } from "vitest";
import {
  createLiveEvalGateway,
  defaultServerGatewayModuleUrl,
  SERVER_GATEWAY_PIN,
} from "../../src/gateway/live-gateway.js";
import type { EvalGatewayRequest } from "../../src/gateway/types.js";

/**
 * Live-adapter checks (NFR-020, ADR-002) against a fake server-gateway
 * module injected at the import seam: pin assertion before any call,
 * live-mode configuration, and result mapping. No test reaches the
 * network; the real module is the server Model Gateway build.
 */
const request: EvalGatewayRequest = {
  caseId: "nfr020-answer-correctness-001",
  featureId: "FEAT-003",
  messages: [{ role: "user", content: "Where do I like Italian food?" }],
};

function fakeServerModule(overrides: Record<string, unknown> = {}) {
  const calls: Array<{ sessionId?: string }> = [];
  return {
    calls,
    module: {
      MODEL_GATEWAY_PIN: SERVER_GATEWAY_PIN,
      parseModelGatewayConfig: (source: Record<string, string | undefined>) => {
        if (!source.OPENCODE_GO_API_KEY) {
          throw new Error(
            "MODEL_GATEWAY_LIVE is enabled but OPENCODE_GO_API_KEY is not set",
          );
        }
        return { mode: "live", apiKey: source.OPENCODE_GO_API_KEY, timeoutMs: 30_000 };
      },
      createModelGateway: () => ({
        mode: "live",
        async generate(input: { sessionId?: string }) {
          calls.push(input);
          return {
            text: "Osteria Verde",
            finishReason: "stop",
            mode: "live",
            usage: {
              provider: "opencode-go",
              modelVersion: "muse-ember-1.1",
              inputTokens: 120,
              outputTokens: 8,
              costMinor: 1,
            },
            costCeilingMinorUsd: 5,
            withinCostCeiling: true,
          };
        },
      }),
      ...overrides,
    },
  };
}

describe("createLiveEvalGateway", () => {
  it("maps a live server-gateway result onto the eval shape", async () => {
    const { calls, module } = fakeServerModule();
    const gateway = await createLiveEvalGateway({
      env: { OPENCODE_GO_API_KEY: "test-key-value" },
      importModule: async () => module,
    });
    expect(gateway.mode).toBe("live");
    const result = await gateway.generate(request);
    expect(result).toMatchObject({
      text: "Osteria Verde",
      mode: "live",
      provider: "opencode-go",
      modelVersion: "muse-ember-1.1",
      costMinor: 1,
      costCeilingMinorUsd: 5,
      withinCostCeiling: true,
    });
    expect(calls[0]?.sessionId).toBe("eval-nfr020-answer-correctness-001");
  });

  it("aborts on pin mismatch before any case runs", async () => {
    const { module } = fakeServerModule({
      MODEL_GATEWAY_PIN: { ...SERVER_GATEWAY_PIN, modelVersion: "other-1.0" },
    });
    await expect(
      createLiveEvalGateway({
        env: { OPENCODE_GO_API_KEY: "test-key-value" },
        importModule: async () => module,
      }),
    ).rejects.toThrow("pin mismatch");
  });

  it("fails closed when the server build is missing", async () => {
    await expect(
      createLiveEvalGateway({
        env: { OPENCODE_GO_API_KEY: "test-key-value" },
        importModule: async () => {
          throw new Error("Cannot find module");
        },
      }),
    ).rejects.toThrow("server Model Gateway build not found");
  });

  it("surfaces the server config error when the key is absent, without the key value", async () => {
    const { module } = fakeServerModule();
    await expect(
      createLiveEvalGateway({
        env: {},
        importModule: async () => module,
      }),
    ).rejects.toThrow("OPENCODE_GO_API_KEY is not set");
  });
});

describe("defaultServerGatewayModuleUrl", () => {
  it("points at the built server Model Gateway module", () => {
    expect(defaultServerGatewayModuleUrl()).toContain(
      "server/dist/model-gateway/model-gateway.js",
    );
  });
});
