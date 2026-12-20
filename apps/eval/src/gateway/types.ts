/**
 * Evaluation gateway boundary for the release gate (NFR-020, NFR-021,
 * NFR-022; pinned model per ADR-002). The harness reaches models only
 * through the server Model Gateway (`apps/server` `model-gateway` module,
 * reached by `live-gateway.ts`); the deterministic mocked gateway behind
 * the same request/result shape serves runner unit tests offline. No
 * provider packages live in this package, and a mock-mode result is never
 * a gate pass: the CLI refuses to run the gate against the mock transport,
 * and the live adapter aborts on pin mismatch or substitution (apps/eval
 * AGENTS.md, Pinned-model gate).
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

export type EvalGatewayMode = "mock" | "live";

export interface EvalGatewayResult {
  text: string;
  finishReason: string;
  mode: EvalGatewayMode;
  provider: string;
  modelVersion: string;
  inputTokens: number;
  outputTokens: number;
  /** Measured cost in USD minor units at the ADR-002 pin prices. */
  costMinor: number;
  costCeilingMinorUsd: number;
  withinCostCeiling: boolean;
}

export interface EvalModelGateway {
  readonly mode: EvalGatewayMode;
  generate(request: EvalGatewayRequest): Promise<EvalGatewayResult>;
}
