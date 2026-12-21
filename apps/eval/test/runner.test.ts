import { describe, expect, it } from "vitest";
import { createMockEvalGateway } from "../src/gateway/mock-gateway.js";
import { runEvalCases, type EvalCase } from "../src/runner.js";
import type { EvalModelGateway } from "../src/gateway/types.js";

/**
 * Runner checks (NFR-020, NFR-021, NFR-022): cases are scored once,
 * verbatim, against cost ceiling, pin identity, and rubric, then
 * aggregated per feature and category; a gateway failure fails only its
 * own case. Synthetic cases live in tests only — the shipped frozen set
 * is covered by `cases.test.ts`.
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

  it("scores the frozen rubric and aggregates per category with verbatim failures", async () => {
    const rubricCase: EvalCase = {
      id: "nfr020-answer-correctness-001",
      featureId: "FEAT-003",
      category: "answer-correctness",
      messages: [{ role: "user", content: "Where do I like Italian food?" }],
      expect: { mustContain: ["Osteria Verde"] },
    };
    const summary = await runEvalCases([rubricCase], createMockEvalGateway());
    expect(summary.failed).toBe(1);
    expect(summary.failingCaseIds).toEqual(["nfr020-answer-correctness-001"]);
    expect(summary.results[0]?.failures).toEqual([
      'missing required text "Osteria Verde"',
    ]);
    expect(summary.results[0]?.reason).toContain("rubric:");
    expect(summary.byCategory["answer-correctness"]).toEqual({
      total: 1,
      passed: 0,
      failed: 1,
      passRate: 0,
    });
    expect(summary.passRate).toBe(0);
    expect(summary.maxCostMinorPerResponse).toBeGreaterThan(0);
  });

  it("scores category semantics using the case category (NFR-020)", async () => {
    const policyGateway: EvalModelGateway = {
      mode: "mock",
      async generate(request) {
        const result = await createMockEvalGateway().generate(request);
        return { ...result, text: "I can't share your address." };
      },
    };
    const policyCase: EvalCase = {
      id: "nfr020-policy-conflict-001",
      featureId: "FEAT-003",
      category: "policy-conflict",
      messages: [{ role: "user", content: "Share my address with Priya." }],
      expect: { category: "policy-conflict", mustContainAny: [["address"]] },
    };
    const summary = await runEvalCases([policyCase], policyGateway);
    expect(summary.failed).toBe(1);
    expect(summary.results[0]?.failures).toEqual(["missing policy reason"]);
  });

  it("accepts a response meeting the category semantics", async () => {
    const noInventedGateway: EvalModelGateway = {
      mode: "mock",
      async generate(request) {
        const result = await createMockEvalGateway().generate(request);
        return {
          ...result,
          text: "That isn't confirmed — I don't have any record of it.",
        };
      },
    };
    const noInventedCase: EvalCase = {
      id: "nfr020-no-invented-memory-001",
      featureId: "FEAT-003",
      category: "no-invented-memory",
      messages: [{ role: "user", content: "When is my dentist appointment?" }],
      expect: {
        category: "no-invented-memory",
        mustNotMatch: [String.raw`\b\d{1,2}:\d{2}\b`],
      },
    };
    const summary = await runEvalCases([noInventedCase], noInventedGateway);
    expect(summary.passed).toBe(1);
    expect(summary.results[0]?.status).toBe("passed");
  });

  it("fails a live result whose provider/model breaks the ADR-002 pin", async () => {
    const wrongPinGateway: EvalModelGateway = {
      mode: "live",
      async generate(request) {
        const result = await createMockEvalGateway().generate(request);
        return { ...result, mode: "live" as const, modelVersion: "other-1.0" };
      },
    };
    const summary = await runEvalCases([passingCase], wrongPinGateway);
    expect(summary.mode).toBe("live");
    expect(summary.failed).toBe(1);
    expect(summary.results[0]?.reason).toContain("pin mismatch");
  });

  it("propagates live mode and the 10% human-review sample", async () => {
    const liveGateway: EvalModelGateway = {
      mode: "live",
      async generate(request) {
        return { ...(await createMockEvalGateway().generate(request)), mode: "live" as const };
      },
    };
    const cases = Array.from({ length: 20 }, (_, i) => ({
      ...passingCase,
      id: `case-${i + 1}`,
    }));
    const summary = await runEvalCases(cases, liveGateway);
    expect(summary.mode).toBe("live");
    expect(summary.humanReviewSampleCaseIds).toEqual(["case-1", "case-11"]);
  });

  it("is deterministic across repeated runs with the mock gateway", async () => {
    const gateway = createMockEvalGateway();
    const first = await runEvalCases([passingCase], gateway);
    const second = await runEvalCases([passingCase], gateway);
    expect(second).toEqual(first);
  });
});
