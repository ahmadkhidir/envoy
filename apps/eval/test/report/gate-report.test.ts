import { describe, expect, it } from "vitest";
import {
  evaluateGate,
  selectHumanReviewSample,
} from "../../src/report/gate-report.js";
import type { EvalRunSummary } from "../../src/runner.js";

/**
 * Gate-bar checks (NFR-020): the frozen bars are 200 cases, >=90% pass
 * rate, $0.05 per-response ceiling, live pinned mode only. Boundary
 * values (180/200, cost exactly at ceiling) pass; one step past fails.
 */
function summary(overrides: Partial<EvalRunSummary> = {}): EvalRunSummary {
  return {
    mode: "live",
    total: 200,
    passed: 180,
    failed: 20,
    passRate: 0.9,
    byFeature: {},
    byCategory: {},
    failingCaseIds: [],
    humanReviewSampleCaseIds: [],
    totalCostMinor: 200,
    maxCostMinorPerResponse: 5,
    results: [],
    ...overrides,
  };
}

describe("evaluateGate", () => {
  it("passes exactly at the bars", () => {
    expect(evaluateGate(summary())).toEqual({ passed: true, reasons: [] });
  });

  it("fails a mock-labelled run even with perfect scores", () => {
    const verdict = evaluateGate(summary({ mode: "mock", passed: 200, failed: 0, passRate: 1 }));
    expect(verdict.passed).toBe(false);
    expect(verdict.reasons.join(" ")).toContain("not a gate result");
  });

  it("fails below 90%, at the wrong case count, and over the cost ceiling", () => {
    expect(evaluateGate(summary({ passed: 179, passRate: 179 / 200 })).passed).toBe(false);
    expect(evaluateGate(summary({ total: 199 })).passed).toBe(false);
    expect(evaluateGate(summary({ maxCostMinorPerResponse: 6 })).passed).toBe(false);
  });
});

describe("selectHumanReviewSample", () => {
  it("selects an evenly spaced deterministic 10% of 200 cases", () => {
    const ids = Array.from({ length: 200 }, (_, i) => `case-${i + 1}`);
    const sample = selectHumanReviewSample(ids);
    expect(sample).toHaveLength(20);
    expect(sample[0]).toBe("case-1");
    expect(sample[1]).toBe("case-11");
    expect(sample[19]).toBe("case-191");
    expect(selectHumanReviewSample(ids)).toEqual(sample);
  });

  it("handles empty and tiny sets", () => {
    expect(selectHumanReviewSample([])).toEqual([]);
    expect(selectHumanReviewSample(["only"])).toEqual(["only"]);
  });
});
