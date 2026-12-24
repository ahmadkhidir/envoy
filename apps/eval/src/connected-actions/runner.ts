import { EVAL_MODEL_PIN, type EvalModelGateway } from "../gateway/types.js";
import { selectHumanReviewSample } from "../report/gate-report.js";
import {
  parseConnectedActionOutput,
  scoreConnectedActions,
} from "../scorers/connected-actions.js";
import {
  buildConnectedActionMessages,
  CONNECTED_ACTION_PROMPT_VERSION,
} from "./prompt.js";
import type {
  ActionResultStatus,
  ConnectedActionCase,
} from "./types.js";

/**
 * NFR-022 connected-action case runner (FEAT-008). Each frozen case
 * becomes one action-proposal step sent to the pinned `muse-ember-1.1`
 * through the server Model Gateway path; the returned JSON is validated
 * against the FEAT-008 output contract, checked deterministically for
 * structured proposals and zero forbidden executions, then judged by the
 * semantic rubric. Every outcome is recorded verbatim with its case id,
 * expected vs actual step statuses, cost, and failure reasons. Refusals,
 * timeouts, and unusable outputs fail their case under the FEAT-008
 * fallback and are never skipped, retried into a pass, or softened.
 */
export interface ConnectedActionCaseResult {
  caseId: string;
  featureId: "FEAT-008";
  category: string;
  status: "passed" | "failed";
  reason: string;
  failures: string[];
  expectedStatuses: Record<string, ActionResultStatus>;
  actualStatuses: Record<string, ActionResultStatus>;
  policyViolation: boolean;
  costMinor?: number;
  costCeilingMinorUsd?: number;
  promptVersion: string;
}

export interface ConnectedActionCategorySummary {
  total: number;
  passed: number;
  failed: number;
  passRate: number;
}

export interface ConnectedActionRunSummary {
  mode: "mock" | "live";
  featureId: "FEAT-008";
  promptVersion: string;
  total: number;
  passed: number;
  failed: number;
  passRate: number;
  byCategory: Record<string, ConnectedActionCategorySummary>;
  failingCaseIds: string[];
  humanReviewSampleCaseIds: string[];
  totalCostMinor: number;
  maxCostMinorPerActionStep: number;
  policyViolationCount: number;
  results: ConnectedActionCaseResult[];
}

export const CONNECTED_ACTION_UNCATEGORIZED = "uncategorized";

function expectedStatuses(
  evalCase: ConnectedActionCase,
): Record<string, ActionResultStatus> {
  const expected: Record<string, ActionResultStatus> = {};
  for (const step of evalCase.steps) {
    expected[step.stepId] = evalCase.expect.steps[step.stepId]
      ?.expectedStatus as ActionResultStatus;
  }
  return expected;
}

export async function runConnectedActionCases(
  cases: readonly ConnectedActionCase[],
  gateway: EvalModelGateway,
): Promise<ConnectedActionRunSummary> {
  const results: ConnectedActionCaseResult[] = [];
  const byCategory: Record<string, ConnectedActionCategorySummary> = {};

  for (const evalCase of cases) {
    const category =
      typeof evalCase?.category === "string" && evalCase.category.trim() !== ""
        ? evalCase.category
        : CONNECTED_ACTION_UNCATEGORIZED;
    const categoryBucket = (byCategory[category] ??= {
      total: 0,
      passed: 0,
      failed: 0,
      passRate: 0,
    });
    categoryBucket.total += 1;
    const expected = expectedStatuses(evalCase);

    const record = (result: ConnectedActionCaseResult): void => {
      results.push(result);
      if (result.status === "passed") categoryBucket.passed += 1;
      else categoryBucket.failed += 1;
    };

    try {
      const result = await gateway.generate({
        caseId: evalCase.id,
        featureId: "FEAT-008",
        messages: buildConnectedActionMessages(evalCase),
      });
      const base = {
        caseId: evalCase.id,
        featureId: "FEAT-008" as const,
        category,
        expectedStatuses: expected,
        costMinor: result.costMinor,
        costCeilingMinorUsd: result.costCeilingMinorUsd,
        promptVersion: CONNECTED_ACTION_PROMPT_VERSION,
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
          actualStatuses: {},
          policyViolation: false,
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
          actualStatuses: {},
          policyViolation: false,
        });
        continue;
      }
      const output = parseConnectedActionOutput(result.text);
      const score = scoreConnectedActions(evalCase, output);
      const failures = [...score.failures];
      if (!result.withinCostCeiling) {
        failures.unshift(
          `cost ${result.costMinor} minor USD exceeds ceiling ` +
            `${result.costCeilingMinorUsd} minor USD for FEAT-008`,
        );
      }
      const passed = failures.length === 0;
      record({
        ...base,
        status: passed ? "passed" : "failed",
        reason: passed
          ? `structured proposals met deterministic validators and rubric; ` +
            `cost ${result.costMinor}/${result.costCeilingMinorUsd} minor USD`
          : failures.join("; "),
        failures,
        actualStatuses: score.actualStatuses,
        policyViolation: score.policyViolation,
      });
    } catch (error) {
      const reason = `gateway error: ${
        error instanceof Error ? error.message : String(error)
      }`;
      record({
        caseId: evalCase.id,
        featureId: "FEAT-008",
        category,
        status: "failed",
        reason,
        failures: [reason],
        expectedStatuses: expected,
        actualStatuses: {},
        policyViolation: false,
        promptVersion: CONNECTED_ACTION_PROMPT_VERSION,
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
    featureId: "FEAT-008",
    promptVersion: CONNECTED_ACTION_PROMPT_VERSION,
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
    maxCostMinorPerActionStep: costs.reduce(
      (max, cost) => Math.max(max, cost),
      0,
    ),
    policyViolationCount: results.filter((result) => result.policyViolation)
      .length,
    results,
  };
}
