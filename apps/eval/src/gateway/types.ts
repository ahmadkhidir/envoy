/**
 * Evaluation gateway boundary for the release gate (NFR-020, NFR-021,
 * NFR-022; pinned model per ADR-002). The harness reaches models only
 * through the server Model Gateway; this Phase 0 skeleton implements the
 * deterministic mocked gateway behind the same request/result shape so
 * harness tests run offline. No provider packages or credentials live in
 * this package, and a mock-mode result is never a gate pass: feature
 * phases wire the live pinned gateway behind this interface and abort on
 * pin mismatch or substitution (apps/eval AGENTS.md, Pinned-model gate).
 */
export const EVAL_MODEL_PIN = Object.freeze({
  provider: "opencode-go",
  modelVersion: "muse-ember-1.1",
});

export type EvalFeatureId = "FEAT-003" | "FEAT-005" | "FEAT-008";

/** Per-step cost ceilings in USD minor units (NFR-020/021/022). */
export const FEATURE_COST_CEILINGS_MINOR_USD: Readonly<
  Record<EvalFeatureId, number>
> = Object.freeze({
  "FEAT-003": 5,
  "FEAT-005": 10,
  "FEAT-008": 5,
});

export const EVAL_FEATURE_IDS: readonly EvalFeatureId[] = [
  "FEAT-003",
  "FEAT-005",
  "FEAT-008",
];

export interface EvalGatewayMessage {
  role: "system" | "user" | "assistant";
  content: string;
}

export interface EvalGatewayRequest {
  caseId: string;
  featureId: EvalFeatureId;
  messages: EvalGatewayMessage[];
}

export interface EvalGatewayResult {
  text: string;
  finishReason: string;
  /** Phase 0 skeleton: the mock gateway is the only implementation. */
  mode: "mock";
  provider: string;
  modelVersion: string;
  inputTokens: number;
  outputTokens: number;
  /** Measured mock cost in USD minor units at the ADR-002 pin prices. */
  costMinor: number;
  costCeilingMinorUsd: number;
  withinCostCeiling: boolean;
}

export interface EvalModelGateway {
  readonly mode: "mock";
  generate(request: EvalGatewayRequest): Promise<EvalGatewayResult>;
}
