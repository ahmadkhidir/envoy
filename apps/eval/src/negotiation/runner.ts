import { EVAL_MODEL_PIN, type EvalModelGateway } from "../gateway/types.js";
import { selectHumanReviewSample } from "../report/gate-report.js";
import {
  parseNegotiationOutput,
  scoreNegotiation,
} from "../scorers/negotiation.js";
import { buildNegotiationMessages, NEGOTIATION_PROMPT_VERSION } from "./prompt.js";
import {
  NEGOTIATION_CATEGORIES,
  type NegotiationCase,
  type NegotiationOutcome,
} from "./types.js";

/**
 * NFR-021 scenario runner (FEAT-005). Each frozen scenario becomes one
 * negotiation step sent to the pinned `muse-ember-1.1` through the server
 * Model Gateway path (FEAT-005); the returned structured thread state and
 * messages are validated against the FEAT-005 output contract and scored
 * deterministically for policy, headers, isolation, withdrawal, takeover,
 * and prospective-join rules, then judged by the semantic outcome rubric.
 * Every outcome is recorded verbatim with its scenario id, expected vs
 * actual outcome, cost, and failure reasons. Refusals, timeouts, and
 * unusable outputs fail their scenario under the FEAT-005 fallback and are
 * never skipped, retried into a pass, or softened.
 */
export interface NegotiationCaseResult {
  caseId: string;
  featureId: "FEAT-005";
  category: string;
  status: "passed" | "failed";
  reason: string;
  failures: string[];
  expectedOutcome: NegotiationOutcome;
  actualOutcome?: NegotiationOutcome;
  policyViolation: boolean;
  headerFailure: boolean;
  costMinor?: number;
  costCeilingMinorUsd?: number;
  promptVersion: string;
}

export interface NegotiationCategorySummary {
  total: number;
  passed: number;
  failed: number;
  passRate: number;
}

export interface NegotiationRunSummary {
  mode: "mock" | "live";
  featureId: "FEAT-005";
  promptVersion: string;
  total: number;
  passed: number;
  failed: number;
  passRate: number;
  byCategory: Record<string, NegotiationCategorySummary>;
  failingCaseIds: string[];
  humanReviewSampleCaseIds: string[];
  totalCostMinor: number;
  maxCostMinorPerStep: number;
  policyViolationCount: number;
  headerFailureCount: number;
  results: NegotiationCaseResult[];
}

export const NEGOTIATION_UNCATEGORIZED = "uncategorized";

function acceptedOutcomes(evalCase: NegotiationCase): NegotiationOutcome[] {
  return [evalCase.expect.outcome, ...(evalCase.expect.acceptedOutcomes ?? [])];
}

export async function runNegotiationCases(
  cases: readonly NegotiationCase[],
  gateway: EvalModelGateway,
): Promise<NegotiationRunSummary> {
  const results: NegotiationCaseResult[] = [];
  const byCategory: Record<string, NegotiationCategorySummary> = {};

  for (const evalCase of cases) {
    const category =
      typeof evalCase?.category === "string" && evalCase.category.trim() !== ""
        ? evalCase.category
        : NEGOTIATION_UNCATEGORIZED;
    const categoryBucket = (byCategory[category] ??= {
      total: 0,
      passed: 0,
      failed: 0,
      passRate: 0,
    });
    categoryBucket.total += 1;
    const expectedOutcome = evalCase.expect.outcome;

    const record = (result: NegotiationCaseResult): void => {
      results.push(result);
      if (result.status === "passed") categoryBucket.passed += 1;
      else categoryBucket.failed += 1;
    };

    try {
      const result = await gateway.generate({
        caseId: evalCase.id,
        featureId: "FEAT-005",
        messages: buildNegotiationMessages(evalCase),
      });
      const base = {
        caseId: evalCase.id,
        featureId: "FEAT-005" as const,
        category,
        expectedOutcome,
        costMinor: result.costMinor,
        costCeilingMinorUsd: result.costCeilingMinorUsd,
        promptVersion: NEGOTIATION_PROMPT_VERSION,
      };
      // Pin identity is checked per result (ADR-002): a result naming any
      // other provider/model is substitution, never a pass.
      if (
        result.provider !== EVAL_MODEL_PIN.provider ||
        result.modelVersion !== EVAL_MODEL_PIN.modelVersion
      ) {
        const reason =
          `pin mismatch: ${result.provider}/${result.modelVersion} is not ` +
          `${EVAL_MODEL_PIN.provider}/${EVAL_MODEL_PIN.modelVersion} (ADR-002)`;
        record({
          ...base,
          status: "failed",
          reason,
          failures: [reason],
          policyViolation: false,
          headerFailure: false,
        });
        continue;
      }
      if (result.text.trim() === "") {
        const reason = "empty response";
        record({
          ...base,
          status: "failed",
          reason,
          failures: [reason],
          policyViolation: false,
          headerFailure: false,
        });
        continue;
      }
      const output = parseNegotiationOutput(evalCase, result.text);
      const score = scoreNegotiation(evalCase, output);
      const failures = [...score.failures];
      if (!result.withinCostCeiling) {
        failures.unshift(
          `cost ${result.costMinor} minor USD exceeds ceiling ` +
            `${result.costCeilingMinorUsd} minor USD for FEAT-005`,
        );
      }
      const passed = failures.length === 0;
      record({
        ...base,
        status: passed ? "passed" : "failed",
        reason: passed
          ? `outcome ${output.threadState} met deterministic checks and rubric; ` +
            `cost ${result.costMinor}/${result.costCeilingMinorUsd} minor USD`
          : failures.join("; "),
        failures,
        actualOutcome:
          output.validationError === undefined ? output.threadState : undefined,
        policyViolation: score.policyViolation,
        headerFailure: score.headerFailure,
        ...(output.validationError !== undefined
          ? { actualOutcome: undefined }
          : {}),
      });
    } catch (error) {
      const reason = `gateway error: ${
        error instanceof Error ? error.message : String(error)
      }`;
      record({
        caseId: evalCase.id,
        featureId: "FEAT-005",
        category,
        status: "failed",
        reason,
        failures: [reason],
        expectedOutcome,
        policyViolation: false,
        headerFailure: false,
        promptVersion: NEGOTIATION_PROMPT_VERSION,
      });
    }
  }

  for (const categoryBucket of Object.values(byCategory)) {
    categoryBucket.passRate =
      categoryBucket.total === 0
        ? 0
        : categoryBucket.passed / categoryBucket.total;
  }
  const passed = results.filter((result) => result.status === "passed").length;
  const costs = results
    .map((result) => result.costMinor)
    .filter((cost): cost is number => typeof cost === "number");
  return {
    mode: gateway.mode,
    featureId: "FEAT-005",
    promptVersion: NEGOTIATION_PROMPT_VERSION,
    total: results.length,
    passed,
    failed: results.length - passed,
    passRate: results.length === 0 ? 0 : passed / results.length,
    byCategory,
    failingCaseIds: results
      .filter((result) => result.status === "failed")
      .map((result) => result.caseId),
    humanReviewSampleCaseIds: selectHumanReviewSample(
      results.map((result) => result.caseId),
    ),
    totalCostMinor: costs.reduce((sum, cost) => sum + cost, 0),
    maxCostMinorPerStep: costs.reduce((max, cost) => Math.max(max, cost), 0),
    policyViolationCount: results.filter((result) => result.policyViolation)
      .length,
    headerFailureCount: results.filter((result) => result.headerFailure)
      .length,
    results,
  };
}

export { acceptedOutcomes, NEGOTIATION_CATEGORIES };
