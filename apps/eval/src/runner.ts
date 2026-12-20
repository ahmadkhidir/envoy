import {
  EVAL_FEATURE_IDS,
  EVAL_MODEL_PIN,
  type EvalGatewayMessage,
  type EvalModelGateway,
} from "./gateway/types.js";
import {
  scoreRubric,
  validateRubricExpect,
  type RubricExpect,
} from "./scorers/rubric.js";
import { selectHumanReviewSample } from "./report/gate-report.js";

/**
 * Case runner for the release gate (NFR-020, NFR-021, NFR-022). Each case
 * is sent to the gateway once, then scored independently of the
 * generation path: usable text, the pinned-model identity (ADR-002), the
 * per-feature cost ceiling, and the case rubric (FEAT-003 for NFR-020).
 * Every outcome is recorded verbatim with its case id and failure reasons
 * and aggregated per feature and per category for the gate report.
 * Refusals, timeouts, and malformed outputs fail the case under the
 * governing feature fallback — never skipped, retried into a pass, or
 * softened. Cases without expectations keep the skeleton behaviour
 * (usable text within the cost ceiling), which only runner unit tests use.
 */
export interface EvalCase {
  id: string;
  featureId: string;
  /** NFR-020 rubric category (answer-correctness, session-search, …). */
  category?: string;
  messages: EvalGatewayMessage[];
  /** Frozen rubric expectations scored by `src/scorers/rubric.ts`. */
  expect?: RubricExpect;
}

export interface EvalCaseResult {
  caseId: string;
  featureId: string;
  category: string;
  status: "passed" | "failed";
  reason: string;
  /** Verbatim rubric failures; empty for non-rubric failures and passes. */
  failures: string[];
  text?: string;
  costMinor?: number;
  costCeilingMinorUsd?: number;
}

export interface EvalFeatureSummary {
  total: number;
  passed: number;
  failed: number;
}

export interface EvalCategorySummary {
  total: number;
  passed: number;
  failed: number;
  passRate: number;
}

export interface EvalRunSummary {
  mode: "mock" | "live";
  total: number;
  passed: number;
  failed: number;
  passRate: number;
  byFeature: Record<string, EvalFeatureSummary>;
  byCategory: Record<string, EvalCategorySummary>;
  /** Failing case ids, verbatim, in loaded order. */
  failingCaseIds: string[];
  /** Deterministic 10% sample for human review (NFR-020). */
  humanReviewSampleCaseIds: string[];
  totalCostMinor: number;
  maxCostMinorPerResponse: number;
  results: EvalCaseResult[];
}

export const UNCATEGORIZED = "uncategorized";

const ROLES = new Set(["system", "user", "assistant"]);

/** Returns a verbatim failure reason, or null when the case is usable. */
function validateCase(evalCase: EvalCase): string | null {
  if (typeof evalCase?.id !== "string" || evalCase.id.trim() === "") {
    return "invalid case: missing id";
  }
  if (
    !EVAL_FEATURE_IDS.includes(
      evalCase.featureId as (typeof EVAL_FEATURE_IDS)[number],
    )
  ) {
    return `invalid case: unknown featureId ${String(evalCase.featureId)}`;
  }
  if (!Array.isArray(evalCase.messages) || evalCase.messages.length === 0) {
    return "invalid case: messages are empty";
  }
  for (const message of evalCase.messages) {
    if (
      typeof message?.content !== "string" ||
      message.content.trim() === "" ||
      !ROLES.has(message.role)
    ) {
      return "invalid case: malformed message";
    }
  }
  if (
    evalCase.category !== undefined &&
    (typeof evalCase.category !== "string" || evalCase.category.trim() === "")
  ) {
    return "invalid case: malformed category";
  }
  if (
    evalCase.expect !== undefined &&
    !validateRubricExpect(evalCase.expect)
  ) {
    return "invalid case: malformed expect";
  }
  return null;
}

export async function runEvalCases(
  cases: readonly EvalCase[],
  gateway: EvalModelGateway,
): Promise<EvalRunSummary> {
  const results: EvalCaseResult[] = [];
  const byFeature: Record<string, EvalFeatureSummary> = {};
  const byCategory: Record<string, EvalCategorySummary> = {};

  for (const evalCase of cases) {
    const featureId =
      typeof evalCase?.featureId === "string" ? evalCase.featureId : "unknown";
    const category =
      typeof evalCase?.category === "string" && evalCase.category.trim() !== ""
        ? evalCase.category
        : UNCATEGORIZED;
    const bucket = (byFeature[featureId] ??= {
      total: 0,
      passed: 0,
      failed: 0,
    });
    bucket.total += 1;
    const categoryBucket = (byCategory[category] ??= {
      total: 0,
      passed: 0,
      failed: 0,
      passRate: 0,
    });
    categoryBucket.total += 1;

    const record = (result: EvalCaseResult): void => {
      results.push(result);
      if (result.status === "passed") {
        bucket.passed += 1;
        categoryBucket.passed += 1;
      } else {
        bucket.failed += 1;
        categoryBucket.failed += 1;
      }
    };

    const invalid = validateCase(evalCase);
    if (invalid !== null) {
      record({
        caseId: String(evalCase?.id ?? "unknown"),
        featureId,
        category,
        status: "failed",
        reason: invalid,
        failures: [invalid],
      });
      continue;
    }

    try {
      const result = await gateway.generate({
        caseId: evalCase.id,
        featureId: evalCase.featureId as (typeof EVAL_FEATURE_IDS)[number],
        messages: evalCase.messages,
      });
      const base = {
        caseId: evalCase.id,
        featureId,
        category,
        text: result.text,
        costMinor: result.costMinor,
        costCeilingMinorUsd: result.costCeilingMinorUsd,
      };
      // Pin identity is checked per result (ADR-002): a live result naming
      // any other provider/model is substitution, never a pass.
      const pinMismatch =
        result.provider !== EVAL_MODEL_PIN.provider ||
        result.modelVersion !== EVAL_MODEL_PIN.modelVersion
          ? `pin mismatch: ${result.provider}/${result.modelVersion} is not ` +
            `${EVAL_MODEL_PIN.provider}/${EVAL_MODEL_PIN.modelVersion} (ADR-002)`
          : null;
      const rubric =
        pinMismatch === null && result.text.trim() !== ""
          ? scoreRubric(evalCase.expect, result.text)
          : null;
      if (result.text.trim() === "") {
        record({
          ...base,
          status: "failed",
          reason: "empty response",
          failures: ["empty response"],
        });
      } else if (pinMismatch !== null) {
        record({
          ...base,
          status: "failed",
          reason: pinMismatch,
          failures: [pinMismatch],
        });
      } else if (!result.withinCostCeiling) {
        const reason =
          `cost ${result.costMinor} minor USD exceeds ceiling ` +
          `${result.costCeilingMinorUsd} minor USD for ${featureId}`;
        record({ ...base, status: "failed", reason, failures: [reason] });
      } else if (rubric !== null && !rubric.passed) {
        record({
          ...base,
          status: "failed",
          reason: `rubric: ${rubric.failures.join("; ")}`,
          failures: rubric.failures,
        });
      } else {
        record({
          ...base,
          status: "passed",
          reason:
            `response within cost ceiling ` +
            `(${result.costMinor}/${result.costCeilingMinorUsd} minor USD)`,
          failures: [],
        });
      }
    } catch (error) {
      const reason = `gateway error: ${error instanceof Error ? error.message : String(error)}`;
      record({
        caseId: evalCase.id,
        featureId,
        category,
        status: "failed",
        reason,
        failures: [reason],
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
    total: results.length,
    passed,
    failed: results.length - passed,
    passRate: results.length === 0 ? 0 : passed / results.length,
    byFeature,
    byCategory,
    failingCaseIds: results
      .filter((result) => result.status === "failed")
      .map((result) => result.caseId),
    humanReviewSampleCaseIds: selectHumanReviewSample(
      results.map((result) => result.caseId),
    ),
    totalCostMinor: costs.reduce((sum, cost) => sum + cost, 0),
    maxCostMinorPerResponse: costs.reduce((max, cost) => Math.max(max, cost), 0),
    results,
  };
}
