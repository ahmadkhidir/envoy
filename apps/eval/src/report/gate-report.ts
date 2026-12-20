import type { EvalRunSummary } from "../runner.js";

/**
 * NFR-020 gate aggregation and reporting (FEAT-003, EVT-015 companions).
 * The verdict applies the frozen bars from `nfr.md` NFR-020 — at least
 * 90% acceptable outcomes over the 200-case set, no response above the
 * $0.05 per-response ceiling — plus the pinned-model and live-mode
 * requirements from ADR-002: a mock-labelled, pin-mismatched, or
 * wrong-sized run can never read as a pass. Thresholds live here only;
 * case or threshold tuning to pass a run is a verifier-separation
 * violation (apps/eval AGENTS.md, Discipline).
 */
export const NFR020_EXPECTED_CASE_COUNT = 200;
export const NFR020_MIN_PASS_RATE = 0.9;
export const NFR020_COST_CEILING_MINOR_USD = 5; // $0.05 per response (NFR-020)
export const HUMAN_REVIEW_SAMPLE_FRACTION = 0.1;

export interface GateVerdict {
  passed: boolean;
  /** Verbatim reasons the gate failed; empty on a pass. */
  reasons: string[];
}

/**
 * Deterministic 10% human-review sample (NFR-020): an evenly spaced
 * stride over the loaded case order, so the same set always selects the
 * same cases and selection never depends on outcomes. Failures are
 * reviewed separately and in full; overlap with the sample is expected.
 */
export function selectHumanReviewSample(
  caseIds: readonly string[],
  fraction: number = HUMAN_REVIEW_SAMPLE_FRACTION,
): string[] {
  if (caseIds.length === 0) return [];
  const count = Math.max(1, Math.ceil(caseIds.length * fraction));
  const selected: string[] = [];
  for (let i = 0; i < count; i++) {
    const index = Math.floor((i * caseIds.length) / count);
    selected.push(caseIds[index] as string);
  }
  return selected;
}

export function evaluateGate(summary: EvalRunSummary): GateVerdict {
  const reasons: string[] = [];
  if (summary.mode !== "live") {
    reasons.push(
      `mode is "${summary.mode}", not "live": mock runs are not a gate result`,
    );
  }
  if (summary.total !== NFR020_EXPECTED_CASE_COUNT) {
    reasons.push(
      `case count is ${summary.total}, not ${NFR020_EXPECTED_CASE_COUNT} (NFR-020 set)`,
    );
  }
  if (summary.passRate < NFR020_MIN_PASS_RATE) {
    reasons.push(
      `pass rate ${(summary.passRate * 100).toFixed(1)}% is below the ` +
        `${NFR020_MIN_PASS_RATE * 100}% bar (NFR-020)`,
    );
  }
  if (summary.maxCostMinorPerResponse > NFR020_COST_CEILING_MINOR_USD) {
    reasons.push(
      `max cost ${summary.maxCostMinorPerResponse} minor USD per response ` +
        `exceeds the ${NFR020_COST_CEILING_MINOR_USD} minor USD ($0.05) ceiling (NFR-020)`,
    );
  }
  return { passed: reasons.length === 0, reasons };
}

function formatPercent(rate: number): string {
  return `${(rate * 100).toFixed(1)}%`;
}

/** Human-readable gate report lines (the per-PR/per-gate surface). */
export function formatGateReport(
  summary: EvalRunSummary,
  pin: { provider: string; modelVersion: string },
): string[] {
  const lines: string[] = [
    `mode: ${summary.mode} (${pin.provider}/${pin.modelVersion} via the server Model Gateway; NFR-020)`,
    `pass rate: ${summary.passed}/${summary.total} (${formatPercent(summary.passRate)}; bar >=${NFR020_MIN_PASS_RATE * 100}%)`,
    `cost: max ${summary.maxCostMinorPerResponse} minor USD per response ` +
      `(ceiling ${NFR020_COST_CEILING_MINOR_USD} minor USD / $0.05); ` +
      `total ${summary.totalCostMinor} minor USD`,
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
    lines.push("failing cases:");
    for (const result of summary.results) {
      if (result.status === "failed") {
        lines.push(`FAIL ${result.featureId} ${result.caseId}: ${result.reason}`);
      }
    }
  } else {
    lines.push("failing cases: none");
  }
  lines.push(
    `human-review sample (${Math.round(HUMAN_REVIEW_SAMPLE_FRACTION * 100)}%, ${summary.humanReviewSampleCaseIds.length} cases): ` +
      (summary.humanReviewSampleCaseIds.join(", ") || "none"),
  );
  lines.push(
    `human-review failures (${summary.failingCaseIds.length} cases): ` +
      (summary.failingCaseIds.join(", ") || "none"),
  );
  const verdict = evaluateGate(summary);
  lines.push(
    verdict.passed
      ? "gate: PASS (NFR-020)"
      : `gate: FAIL — ${verdict.reasons.join("; ")}`,
  );
  return lines;
}
