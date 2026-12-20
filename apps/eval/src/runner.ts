import {
  EVAL_FEATURE_IDS,
  type EvalGatewayMessage,
  type EvalModelGateway,
} from "./gateway/types.js";

/**
 * Skeleton case runner (NFR-020, NFR-021, NFR-022). Each case is sent to
 * the gateway once, scored by the deterministic skeleton checks (usable
 * text within the feature cost ceiling), and recorded verbatim with its
 * case id and failure reason; runs are aggregated per feature for the
 * release gate. Refusals, timeouts, and malformed outputs fail the case
 * under the governing feature fallback — never skipped, retried into a
 * pass, or softened. Real case sets and rubric scorers arrive with the
 * feature phases; this runner only proves the harness path offline.
 */
export interface EvalCase {
  id: string;
  featureId: string;
  messages: EvalGatewayMessage[];
}

export interface EvalCaseResult {
  caseId: string;
  featureId: string;
  status: "passed" | "failed";
  reason: string;
  text?: string;
  costMinor?: number;
  costCeilingMinorUsd?: number;
}

export interface EvalFeatureSummary {
  total: number;
  passed: number;
  failed: number;
}

export interface EvalRunSummary {
  mode: "mock";
  total: number;
  passed: number;
  failed: number;
  byFeature: Record<string, EvalFeatureSummary>;
  results: EvalCaseResult[];
}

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
  return null;
}

export async function runEvalCases(
  cases: readonly EvalCase[],
  gateway: EvalModelGateway,
): Promise<EvalRunSummary> {
  const results: EvalCaseResult[] = [];
  const byFeature: Record<string, EvalFeatureSummary> = {};

  for (const evalCase of cases) {
    const featureId =
      typeof evalCase?.featureId === "string" ? evalCase.featureId : "unknown";
    const bucket = (byFeature[featureId] ??= {
      total: 0,
      passed: 0,
      failed: 0,
    });
    bucket.total += 1;

    const invalid = validateCase(evalCase);
    if (invalid !== null) {
      bucket.failed += 1;
      results.push({
        caseId: String(evalCase?.id ?? "unknown"),
        featureId,
        status: "failed",
        reason: invalid,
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
        text: result.text,
        costMinor: result.costMinor,
        costCeilingMinorUsd: result.costCeilingMinorUsd,
      };
      if (result.text.trim() === "") {
        bucket.failed += 1;
        results.push({ ...base, status: "failed", reason: "empty response" });
      } else if (!result.withinCostCeiling) {
        bucket.failed += 1;
        results.push({
          ...base,
          status: "failed",
          reason:
            `cost ${result.costMinor} minor USD exceeds ceiling ` +
            `${result.costCeilingMinorUsd} minor USD for ${featureId}`,
        });
      } else {
        bucket.passed += 1;
        results.push({
          ...base,
          status: "passed",
          reason:
            `response within cost ceiling ` +
            `(${result.costMinor}/${result.costCeilingMinorUsd} minor USD)`,
        });
      }
    } catch (error) {
      bucket.failed += 1;
      results.push({
        caseId: evalCase.id,
        featureId,
        status: "failed",
        reason: `gateway error: ${error instanceof Error ? error.message : String(error)}`,
      });
    }
  }

  const passed = results.filter((result) => result.status === "passed").length;
  return {
    mode: "mock",
    total: results.length,
    passed,
    failed: results.length - passed,
    byFeature,
    results,
  };
}
