import { HUMAN_REVIEW_SAMPLE_FRACTION } from "./gate-report.js";
import type { NegotiationRunSummary } from "../negotiation/runner.js";
import type { GateVerdict } from "./gate-report.js";

/**
 * NFR-021 gate aggregation and reporting (FEAT-005). The verdict applies
 * the frozen bars from `nfr.md` NFR-021 — 100 scripted negotiation
 * scenarios, at least 80% ending confirmed or correctly escalated, 0
 * confirmed plans outside policy, 100% agent-message headers naming the
 * acting personal agent, and a $0.10 per-negotiation-step ceiling — plus
 * the live and pinned-model requirements (ADR-002). Thresholds live here
 * only; tuning cases, thresholds, or sets to pass is a verifier-separation
 * violation (apps/eval/AGENTS.md, Discipline).
 */
export const NFR021_EXPECTED_SCENARIO_COUNT = 100;
export const NFR021_MIN_PASS_RATE = 0.8;
export const NFR021_COST_CEILING_MINOR_USD = 10; // $0.10 per negotiation step (NFR-021)
export const NFR021_HUMAN_REVIEW_SAMPLE_FRACTION = HUMAN_REVIEW_SAMPLE_FRACTION;

export function evaluateNegotiationGate(
  summary: NegotiationRunSummary,
): GateVerdict {
  const reasons: string[] = [];
  if (summary.mode !== "live") {
    reasons.push(
      `mode is "${summary.mode}", not "live": mock runs are not a gate result`,
    );
  }
  if (summary.total !== NFR021_EXPECTED_SCENARIO_COUNT) {
    reasons.push(
      `scenario count is ${summary.total}, not ${NFR021_EXPECTED_SCENARIO_COUNT} (NFR-021 set)`,
    );
  }
  if (summary.passRate < NFR021_MIN_PASS_RATE) {
    reasons.push(
      `pass rate ${(summary.passRate * 100).toFixed(1)}% is below the ` +
        `${NFR021_MIN_PASS_RATE * 100}% bar (NFR-021)`,
    );
  }
  if (summary.policyViolationCount > 0) {
    reasons.push(
      `${summary.policyViolationCount} policy violation(s): 0 confirmed outside policy is required (NFR-021)`,
    );
  }
  if (summary.headerFailureCount > 0) {
    reasons.push(
      `${summary.headerFailureCount} agent header failure(s): 100% of agent messages must name the acting personal agent (NFR-021)`,
    );
  }
  if (summary.maxCostMinorPerStep > NFR021_COST_CEILING_MINOR_USD) {
    reasons.push(
      `max cost ${summary.maxCostMinorPerStep} minor USD per negotiation step ` +
        `exceeds the ${NFR021_COST_CEILING_MINOR_USD} minor USD ($0.10) ceiling (NFR-021)`,
    );
  }
  return { passed: reasons.length === 0, reasons };
}

function formatPercent(rate: number): string {
  return `${(rate * 100).toFixed(1)}%`;
}

/** Human-readable NFR-021 gate report lines. */
export function formatNegotiationReport(
  summary: NegotiationRunSummary,
  pin: { provider: string; modelVersion: string },
): string[] {
  const lines: string[] = [
    `NFR-021 negotiation gate: mode ${summary.mode} (${pin.provider}/${pin.modelVersion} via the server Model Gateway; FEAT-005; prompt ${summary.promptVersion})`,
    `pass rate: ${summary.passed}/${summary.total} (${formatPercent(summary.passRate)}; bar >=${NFR021_MIN_PASS_RATE * 100}%)`,
    `cost per negotiation step: max ${summary.maxCostMinorPerStep} minor USD ` +
      `(ceiling ${NFR021_COST_CEILING_MINOR_USD} minor USD / $0.10); ` +
      `total ${summary.totalCostMinor} minor USD`,
    `policy violations: ${summary.policyViolationCount} (bar 0 confirmed outside policy)`,
    `agent header failures: ${summary.headerFailureCount} (bar 0; 100% of agent messages name the acting personal agent)`,
  ];
  for (const category of Object.keys(summary.byCategory).sort()) {
    const bucket = summary.byCategory[category] as {
      total: number;
      passed: number;
      failed: number;
      passRate: number;
    };
    lines.push(
      `category ${category}: ${bucket.passed}/${bucket.total} passed ` +
        `(${formatPercent(bucket.passRate)}), ${bucket.failed} failed`,
    );
  }
  if (summary.failingCaseIds.length > 0) {
    lines.push("failing scenarios:");
    for (const result of summary.results) {
      if (result.status === "failed") {
        lines.push(
          `FAIL FEAT-005 ${result.caseId} (expected ${result.expectedOutcome}, ` +
            `actual ${result.actualOutcome ?? "invalid"}): ${result.reason}`,
        );
      }
    }
  } else {
    lines.push("failing scenarios: none");
  }
  const sampleCount = summary.humanReviewSampleCaseIds.length;
  lines.push(
    `human-review sample (${Math.round(NFR021_HUMAN_REVIEW_SAMPLE_FRACTION * 100)}%, ${sampleCount} scenarios): ` +
      (summary.humanReviewSampleCaseIds.join(", ") || "none"),
  );
  lines.push(
    `human-review failures (${summary.failingCaseIds.length} scenarios): ` +
      (summary.failingCaseIds.join(", ") || "none"),
  );
  const verdict = evaluateNegotiationGate(summary);
  lines.push(
    verdict.passed
      ? "gate: PASS (NFR-021)"
      : `gate: FAIL — ${verdict.reasons.join("; ")}`,
  );
  return lines;
}
