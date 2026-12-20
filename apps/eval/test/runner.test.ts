import { describe, expect, it } from "vitest";
import { createMockEvalGateway } from "../src/gateway/mock-gateway.js";
import { runEvalCases, type EvalCase } from "../src/runner.js";
import type { EvalModelGateway } from "../src/gateway/types.js";

/**
 * Skeleton runner checks (NFR-020, NFR-021, NFR-022): cases are scored
 * once, verbatim, and aggregated per feature; a gateway failure fails only
 * its own case. Synthetic cases live in tests only — `cases/` ships no
 * real evaluation sets in Phase 0.
 */
const passingCase: EvalCase = {
  id: "feat003-smoke",
  featureId: "FEAT-003",
  messages: [{ role: "user", content: "what did I decide yesterday?" }],
};

describe("runEvalCases", () => {
  it("passes a small case through the mock gateway and aggregates it", async () => {
    const summary = await runEvalCases([passingCase], createMockEvalGateway());
    expect(summary.mode).toBe("mock");
    expect(summary).toMatchObject({ total: 1, passed: 1, failed: 0 });
    expect(summary.byFeature["FEAT-003"]).toEqual({
      total: 1,
      passed: 1,
      failed: 0,
    });
    expect(summary.results[0]?.status).toBe("passed");
    expect(summary.results[0]?.reason).toContain("within cost ceiling");
  });

  it("fails a case whose measured cost exceeds the feature ceiling", async () => {
    const huge: EvalCase = {
      id: "feat003-huge",
      featureId: "FEAT-003",
      messages: [{ role: "user", content: "x".repeat(10_000_000) }],
    };
    const summary = await runEvalCases([huge], createMockEvalGateway());
    expect(summary).toMatchObject({ total: 1, passed: 0, failed: 1 });
    expect(summary.results[0]?.reason).toContain("exceeds ceiling");
  });

  it("records a gateway throw verbatim and still runs later cases", async () => {
    const throwingGateway: EvalModelGateway = {
      mode: "mock",
      async generate(request) {
        if (request.caseId === "boom") throw new Error("provider exploded");
        return createMockEvalGateway().generate(request);
      },
    };
    const summary = await runEvalCases(
      [{ ...passingCase, id: "boom", featureId: "FEAT-005" }, passingCase],
      throwingGateway,
    );
    expect(summary).toMatchObject({ total: 2, passed: 1, failed: 1 });
    expect(summary.results[0]?.reason).toBe("gateway error: provider exploded");
    expect(summary.results[1]?.status).toBe("passed");
    expect(summary.byFeature["FEAT-005"]).toEqual({
      total: 1,
      passed: 0,
      failed: 1,
    });
  });

  it("fails invalid cases without calling the gateway", async () => {
    let calls = 0;
    const countingGateway: EvalModelGateway = {
      mode: "mock",
      async generate(request) {
        calls += 1;
        return createMockEvalGateway().generate(request);
      },
    };
    const summary = await runEvalCases(
      [{ id: "empty", featureId: "FEAT-008", messages: [] }],
      countingGateway,
    );
    expect(calls).toBe(0);
    expect(summary.failed).toBe(1);
    expect(summary.results[0]?.reason).toContain("messages are empty");
  });

  it("is deterministic across repeated runs with the mock gateway", async () => {
    const gateway = createMockEvalGateway();
    const first = await runEvalCases([passingCase], gateway);
    const second = await runEvalCases([passingCase], gateway);
    expect(second).toEqual(first);
  });
});
