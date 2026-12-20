import {
  EVAL_FEATURE_IDS,
  EVAL_MODEL_PIN,
  FEATURE_COST_CEILINGS_MINOR_USD,
  type EvalGatewayRequest,
  type EvalGatewayResult,
  type EvalModelGateway,
} from "./types.js";

/**
 * Deterministic offline gateway for harness tests (NFR-020..022 skeleton).
 * The response text derives only from the request (FNV-1a hash of feature
 * id plus message contents), token counts derive only from message
 * lengths, and cost derives only from those counts at the ADR-002 pin
 * prices, so repeated runs reproduce exactly and no test makes a live
 * provider call. The mock has no cache-read tokens.
 */

/** USD per 1M tokens at the ADR-002 pin (input / output). */
const PRICING_USD_PER_MILLION_TOKENS = Object.freeze({
  input: 0.07,
  output: 0.35,
});

const ROLES = new Set(["system", "user", "assistant"]);

function validateRequest(request: EvalGatewayRequest): void {
  if (typeof request?.caseId !== "string" || request.caseId.trim() === "") {
    throw new Error("invalid eval gateway request: missing caseId");
  }
  if (
    !EVAL_FEATURE_IDS.includes(request.featureId)
  ) {
    throw new Error(
      `invalid eval gateway request: unknown featureId ${String(request.featureId)}`,
    );
  }
  if (!Array.isArray(request.messages) || request.messages.length === 0) {
    throw new Error("invalid eval gateway request: messages are empty");
  }
  for (const message of request.messages) {
    if (
      typeof message?.content !== "string" ||
      message.content.trim() === "" ||
      !ROLES.has(message.role)
    ) {
      throw new Error("invalid eval gateway request: malformed message");
    }
  }
}

function estimateTokens(text: string): number {
  return Math.max(1, Math.ceil(text.length / 4));
}

/** FNV-1a 32-bit hash as 8 hex chars; stable across runs and platforms. */
function hashRequest(request: EvalGatewayRequest): string {
  const material = [
    request.featureId,
    ...request.messages.map((message) => `${message.role}:${message.content}`),
  ].join("\n");
  let hash = 0x811c9dc5;
  for (let i = 0; i < material.length; i++) {
    hash ^= material.charCodeAt(i);
    hash = Math.imul(hash, 0x01000193);
  }
  return (hash >>> 0).toString(16).padStart(8, "0");
}

/** Mirrors the server gateway rounding: any positive spend costs >= 1. */
function costMinorUsd(inputTokens: number, outputTokens: number): number {
  const usd =
    (inputTokens * PRICING_USD_PER_MILLION_TOKENS.input +
      outputTokens * PRICING_USD_PER_MILLION_TOKENS.output) /
    1_000_000;
  return usd <= 0 ? 0 : Math.ceil(usd * 100);
}

export function createMockEvalGateway(): EvalModelGateway {
  return {
    mode: "mock",

    async generate(
      request: EvalGatewayRequest,
    ): Promise<EvalGatewayResult> {
      validateRequest(request);
      const text = `deterministic-mock-response:${hashRequest(request)}`;
      const inputTokens = estimateTokens(
        request.messages.map((message) => message.content).join("\n"),
      );
      const outputTokens = estimateTokens(text);
      const costMinor = costMinorUsd(inputTokens, outputTokens);
      const costCeilingMinorUsd =
        FEATURE_COST_CEILINGS_MINOR_USD[request.featureId];
      return {
        text,
        finishReason: "stop",
        mode: "mock",
        provider: EVAL_MODEL_PIN.provider,
        modelVersion: EVAL_MODEL_PIN.modelVersion,
        inputTokens,
        outputTokens,
        costMinor,
        costCeilingMinorUsd,
        withinCostCeiling: costMinor <= costCeilingMinorUsd,
      };
    },
  };
}
