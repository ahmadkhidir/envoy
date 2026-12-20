import { describe, expect, it } from "vitest";
import { createMockEvalGateway } from "../../src/gateway/mock-gateway.js";
import {
  EVAL_MODEL_PIN,
  type EvalGatewayRequest,
} from "../../src/gateway/types.js";

/**
 * Offline determinism checks for the skeleton mock gateway
 * (NFR-020, NFR-021, NFR-022): identical requests reproduce identical
 * results, and no live provider call is ever made.
 */
const request = (overrides: Partial<EvalGatewayRequest> = {}): EvalGatewayRequest => ({
  caseId: "case-1",
  featureId: "FEAT-003",
  messages: [{ role: "user", content: "summarize my week" }],
  ...overrides,
});

describe("createMockEvalGateway", () => {
  it("is deterministic for identical requests", async () => {
    const gateway = createMockEvalGateway();
    const first = await gateway.generate(request());
    const second = await gateway.generate(request());
    expect(second).toEqual(first);
    expect(first.mode).toBe("mock");
    expect(gateway.mode).toBe("mock");
  });

  it("answers different prompts differently", async () => {
    const gateway = createMockEvalGateway();
    const first = await gateway.generate(request());
    const other = await gateway.generate(
      request({ messages: [{ role: "user", content: "book a flight" }] }),
    );
    expect(other.text).not.toBe(first.text);
  });

  it("carries the ADR-002 pin identity and the FEAT-003 ceiling", async () => {
    const gateway = createMockEvalGateway();
    const result = await gateway.generate(request());
    expect(result.provider).toBe(EVAL_MODEL_PIN.provider);
    expect(result.modelVersion).toBe("muse-ember-1.1");
    expect(result.costCeilingMinorUsd).toBe(5);
    expect(result.withinCostCeiling).toBe(true);
    expect(result.finishReason).toBe("stop");
  });

  it("estimates more input tokens for longer prompts", async () => {
    const gateway = createMockEvalGateway();
    const short = await gateway.generate(request());
    const long = await gateway.generate(
      request({
        messages: [{ role: "user", content: "plan ".repeat(200) }],
      }),
    );
    expect(long.inputTokens).toBeGreaterThan(short.inputTokens);
  });

  it("rejects malformed requests instead of answering them", async () => {
    const gateway = createMockEvalGateway();
    await expect(gateway.generate(request({ messages: [] }))).rejects.toThrow(
      "messages are empty",
    );
    await expect(
      gateway.generate(
        request({ messages: [{ role: "user", content: "  " }] }),
      ),
    ).rejects.toThrow("malformed message");
    await expect(
      gateway.generate({ ...request(), featureId: "FEAT-999" as never }),
    ).rejects.toThrow("unknown featureId");
    await expect(gateway.generate(request({ caseId: " " }))).rejects.toThrow(
      "missing caseId",
    );
  });
});
