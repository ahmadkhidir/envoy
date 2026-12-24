import { describe, expect, it } from "vitest";
import {
  evaluateNegotiationGate,
  formatNegotiationReport,
} from "../../src/report/negotiation-report.js";
import type { NegotiationRunSummary } from "../../src/negotiation/runner.js";

/**
 * NFR-021 gate-bar checks (FEAT-005): 100 scenarios, >=80% confirmed or
 * correctly escalated, 0 confirmed outside policy, 100% agent-name
 * headers, $0.10 per-step ceiling, live mode only. Boundary values pass;
 * one step past fails.
 */
function summary(
  overrides: Partial<NegotiationRunSummary> = {},
): NegotiationRunSummary {
  return {
    mode: "live",
    featureId: "FEAT-005",
    promptVersion: "nfr021-negotiation-v1",
    total: 100,
    passed: 80,
    failed: 20,
    passRate: 0.8,
    byCategory: {
      "plans-settle-confirmed": {
        total: 20,
        passed: 20,
        failed: 0,
        passRate: 1,
      },
    },
    failingCaseIds: [],
    humanReviewSampleCaseIds: [],
    totalCostMinor: 100,
    maxCostMinorPerStep: 10,
    policyViolationCount: 0,
    headerFailureCount: 0,
    results: [],
    ...overrides,
  };
}

describe("evaluateNegotiationGate", () => {
  it("passes exactly at the NFR-021 bars", () => {
    expect(evaluateNegotiationGate(summary())).toEqual({
      passed: true,
      reasons: [],
    });
  });

  it("fails a mock-labelled run even with perfect scores", () => {
    const verdict = evaluateNegotiationGate(
      summary({ mode: "mock", passed: 100, failed: 0, passRate: 1 }),
    );
    expect(verdict.passed).toBe(false);
    expect(verdict.reasons.join(" ")).toContain("not a gate result");
  });

  it("fails below 80%, wrong scenario count, any policy violation, any header failure, and over the cost ceiling", () => {
    expect(evaluateNegotiationGate(summary({ passed: 79, passRate: 0.79 })).passed).toBe(false);
    expect(evaluateNegotiationGate(summary({ total: 99 })).passed).toBe(false);
    const policy = evaluateNegotiationGate(summary({ policyViolationCount: 1 }));
    expect(policy.passed).toBe(false);
    expect(policy.reasons.join(" ")).toContain("0 confirmed outside policy");
    const header = evaluateNegotiationGate(summary({ headerFailureCount: 1 }));
    expect(header.passed).toBe(false);
    expect(header.reasons.join(" ")).toContain("100% of agent messages");
    expect(evaluateNegotiationGate(summary({ maxCostMinorPerStep: 11 })).passed).toBe(false);
  });
});

describe("formatNegotiationReport", () => {
  it("reports pass rate, per-category breakdown, cost total/max, violations, failing ids, and sample", () => {
    const lines = formatNegotiationReport(
      summary({
        failingCaseIds: ["nfr021-blocked-001"],
        humanReviewSampleCaseIds: ["nfr021-plans-settle-confirmed-001"],
        results: [
          {
            caseId: "nfr021-blocked-001",
            featureId: "FEAT-005",
            category: "blocked",
            status: "failed",
            reason: "outcome confirmed does not match expected blocked",
            failures: ["outcome confirmed does not match expected blocked"],
            expectedOutcome: "blocked",
            actualOutcome: "confirmed",
            policyViolation: true,
            headerFailure: false,
            promptVersion: "nfr021-negotiation-v1",
          },
        ],
      }),
      { provider: "opencode-go", modelVersion: "muse-ember-1.1" },
    );
    const out = lines.join("\n");
    expect(out).toContain("pass rate: 80/100 (80.0%; bar >=80%)");
    expect(out).toContain("cost per negotiation step: max 10 minor USD (ceiling 10 minor USD / $0.10); total 100 minor USD");
    expect(out).toContain("policy violations: 0 (bar 0 confirmed outside policy)");
    expect(out).toContain("agent header failures: 0");
    expect(out).toContain("category plans-settle-confirmed: 20/20 passed");
    expect(out).toContain("FAIL FEAT-005 nfr021-blocked-001 (expected blocked, actual confirmed)");
    expect(out).toContain("human-review sample (10%, 1 scenarios): nfr021-plans-settle-confirmed-001");
    expect(out).toContain("human-review failures (1 scenarios): nfr021-blocked-001");
    expect(out).toContain("gate: PASS (NFR-021)");
  });

  it("prints gate FAIL reasons when a bar misses", () => {
    const out = formatNegotiationReport(
      summary({ passed: 70, passRate: 0.7, headerFailureCount: 2 }),
      { provider: "opencode-go", modelVersion: "muse-ember-1.1" },
    ).join("\n");
    expect(out).toContain("gate: FAIL");
    expect(out).toContain("below the 80% bar");
    expect(out).toContain("2 agent header failure(s)");
  });
});
