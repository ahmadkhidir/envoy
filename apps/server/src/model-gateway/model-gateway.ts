import { createOpenAI } from "@ai-sdk/openai";
import {
  APICallError,
  generateText,
  type LanguageModelUsage,
  type ModelMessage,
} from "ai";

/**
 * Model Gateway (ADR-002): the only outbound caller to the foundation model
 * provider. The provider, exact model version, and endpoint are pinned here
 * (ADR-002); pricing below is the per-token price recorded for
 * `muse-ember-1.1` at the pin. No other model is ever substituted: when the
 * pinned model is unavailable or returns no usable output, the caller gets a
 * typed error and the feature fallback governs (FEAT-003, FEAT-005, FEAT-008).
 *
 * Live mode is reached only when MODEL_GATEWAY_LIVE is exactly "true" and a
 * server-side OPENCODE_GO_API_KEY is present. Every other configuration —
 * including all tests and CI — runs the deterministic mock caller, so no test
 * makes a live provider call. Application entrypoints never select the
 * mock caller: server.ts and worker.ts build the gateway through
 * createPinnedLiveModelGateway, which fails fast naming
 * OPENCODE_GO_API_KEY when the key is missing, so a production session
 * turn can never receive a fabricated answer (FEAT-003, issue #44). The
 * mock caller remains only for this gateway's own offline unit tests.
 * The API key is read from the environment
 * (deployment Secrets Store injection), never committed and never sent to the
 * mobile app (NFR-015), and error messages name failure kinds only, never
 * provider payloads or secret values.
 *
 * Prompt strings are the caller's responsibility (versioned artifacts owned
 * by the feature phases); this gateway transports messages, bounds the call,
 * and records one ModelUsageRecord per call against its feature before
 * reporting any text (NFR-020, NFR-021, NFR-022 cost ceilings).
 */

export const MODEL_GATEWAY_PIN = Object.freeze({
  provider: "opencode-go",
  modelVersion: "muse-ember-1.1",
  baseUrl: "https://opencode.ai/inference/go/openai/v1",
});

/** USD per 1M tokens at the ADR-002 pin (input / cache read / output). */
export const MODEL_PRICING_USD_PER_MILLION_TOKENS = Object.freeze({
  input: 0.07,
  cacheRead: 0.002,
  output: 0.35,
});

/** Per-step cost ceilings in USD minor units (NFR-020/021/022: $0.05/$0.10/$0.05). */
export const FEATURE_COST_CEILINGS_MINOR_USD: Readonly<
  Record<ModelGatewayFeatureId, number>
> = Object.freeze({
  "FEAT-003": 5,
  "FEAT-005": 10,
  "FEAT-008": 5,
});

export const MODEL_GATEWAY_DEFAULT_TIMEOUT_MS = 30_000;

export type ModelGatewayFeatureId = "FEAT-003" | "FEAT-005" | "FEAT-008";
export type ModelGatewayMode = "mock" | "live";

/**
 * One measured model step (ModelUsageRecord, .contracts/schemas/). Optional
 * reference fields are present only when the step belongs to that owner,
 * agent, session, or thread.
 */
export interface ModelUsageRecord {
  id: string;
  featureId: ModelGatewayFeatureId;
  accountId?: string;
  personalAgentId?: string;
  ownerSessionId?: string;
  friendThreadId?: string;
  provider: string;
  modelVersion: string;
  inputTokens: number;
  outputTokens: number;
  costMinor: number;
  costCurrency: string;
  createdAt: string;
}

export interface ModelGatewayMessage {
  role: "system" | "user" | "assistant";
  content: string;
}

export interface ModelGatewayRequest {
  featureId: ModelGatewayFeatureId;
  messages: ModelGatewayMessage[];
  accountId?: string;
  personalAgentId?: string;
  ownerSessionId?: string;
  friendThreadId?: string;
  /**
   * Stable per-conversation correlation identifier sent to the provider
   * (ADR-002). Defaults to ownerSessionId, then friendThreadId, when omitted.
   */
  sessionId?: string;
  signal?: AbortSignal;
  timeoutMs?: number;
}

export interface ModelGatewayResult {
  text: string;
  finishReason: string;
  mode: ModelGatewayMode;
  usage: ModelUsageRecord;
  costCeilingMinorUsd: number;
  withinCostCeiling: boolean;
}

/** Sink for the one usage record produced per model call. */
export interface ModelUsageRecorder {
  recordUsage(record: ModelUsageRecord): Promise<void>;
}

export interface LiveCallUsage {
  inputTokens?: number;
  outputTokens?: number;
  noCacheInputTokens?: number;
  cacheReadInputTokens?: number;
}

export interface LiveCallResult {
  text: string;
  finishReason: string;
  usage?: LiveCallUsage;
}

/**
 * Provider transport seam. The default implementation is the live caller;
 * tests inject a fake so no test ever reaches the network.
 */
export type LiveModelCaller = (call: {
  messages: ModelGatewayMessage[];
  sessionId?: string;
  signal: AbortSignal;
}) => Promise<LiveCallResult>;

export type ModelGatewayErrorKind =
  | "config"
  | "invalid-request"
  | "timeout"
  | "rate-limited"
  | "refusal"
  | "malformed-output"
  | "provider-unavailable"
  | "usage-recording-failed";

const ERROR_MESSAGES: Record<ModelGatewayErrorKind, string> = {
  config: "Model Gateway is not configured.",
  "invalid-request": "Invalid model gateway request.",
  timeout: "The pinned model did not respond in time.",
  "rate-limited": "The pinned model provider rate limited the request.",
  refusal: "The pinned model refused this request.",
  "malformed-output": "The pinned model returned no usable output.",
  "provider-unavailable": "The pinned model is unavailable.",
  "usage-recording-failed":
    "Model usage could not be recorded; the step was not completed.",
};

export class ModelGatewayError extends Error {
  readonly kind: ModelGatewayErrorKind;
  readonly featureId?: string;

  constructor(
    kind: ModelGatewayErrorKind,
    options: { featureId?: string; cause?: unknown; message?: string } = {},
  ) {
    super(options.message ?? ERROR_MESSAGES[kind], {
      cause: options.cause,
    });
    this.name = "ModelGatewayError";
    this.kind = kind;
    this.featureId = options.featureId;
  }
}

export interface ModelGatewayConfig {
  mode: ModelGatewayMode;
  apiKey?: string;
  timeoutMs: number;
}

type EnvSource = Record<string, string | undefined>;

/**
 * Parses gateway configuration from the environment. Mock is the default;
 * live mode requires the explicit MODEL_GATEWAY_LIVE=true flag plus
 * OPENCODE_GO_API_KEY. Messages name variables only, never values (NFR-015).
 */
export function parseModelGatewayConfig(
  source: EnvSource,
): ModelGatewayConfig {
  const liveEnabled = source.MODEL_GATEWAY_LIVE?.trim() === "true";
  const apiKey = source.OPENCODE_GO_API_KEY?.trim() || undefined;
  if (liveEnabled && apiKey === undefined) {
    throw new ModelGatewayError("config", {
      message:
        "MODEL_GATEWAY_LIVE is enabled but OPENCODE_GO_API_KEY is not set",
    });
  }
  return {
    mode: liveEnabled ? "live" : "mock",
    apiKey: liveEnabled ? apiKey : undefined,
    timeoutMs: MODEL_GATEWAY_DEFAULT_TIMEOUT_MS,
  };
}

const FEATURE_IDS = new Set<ModelGatewayFeatureId>([
  "FEAT-003",
  "FEAT-005",
  "FEAT-008",
]);
const ROLES = new Set(["system", "user", "assistant"]);

function validateRequest(request: ModelGatewayRequest): void {
  const featureId = request?.featureId;
  if (
    typeof featureId !== "string" ||
    !FEATURE_IDS.has(featureId as ModelGatewayFeatureId)
  ) {
    throw new ModelGatewayError("invalid-request");
  }
  if (!Array.isArray(request.messages) || request.messages.length === 0) {
    throw new ModelGatewayError("invalid-request", { featureId });
  }
  for (const message of request.messages) {
    if (
      typeof message?.content !== "string" ||
      message.content.trim() === "" ||
      !ROLES.has(message.role)
    ) {
      throw new ModelGatewayError("invalid-request", { featureId });
    }
  }
  if (
    request.timeoutMs !== undefined &&
    (!Number.isFinite(request.timeoutMs) ||
      request.timeoutMs <= 0 ||
      !Number.isInteger(request.timeoutMs))
  ) {
    throw new ModelGatewayError("invalid-request", { featureId });
  }
}

function isNonNegativeInteger(value: unknown): value is number {
  return (
    typeof value === "number" &&
    Number.isFinite(value) &&
    Number.isInteger(value) &&
    value >= 0
  );
}

interface ResolvedUsage {
  inputTokens: number;
  outputTokens: number;
  noCacheInputTokens: number;
  cacheReadInputTokens: number;
}

/** Returns null when the provider reported no trustworthy token counts. */
function resolveUsage(usage: LiveCallUsage | undefined): ResolvedUsage | null {
  if (
    usage === undefined ||
    !isNonNegativeInteger(usage.inputTokens) ||
    !isNonNegativeInteger(usage.outputTokens)
  ) {
    return null;
  }
  const cacheReadInputTokens = usage.cacheReadInputTokens ?? 0;
  if (
    !isNonNegativeInteger(cacheReadInputTokens) ||
    cacheReadInputTokens > usage.inputTokens
  ) {
    return null;
  }
  const noCacheInputTokens =
    usage.noCacheInputTokens ??
    usage.inputTokens - cacheReadInputTokens;
  if (!isNonNegativeInteger(noCacheInputTokens)) {
    return null;
  }
  return {
    inputTokens: usage.inputTokens,
    outputTokens: usage.outputTokens,
    noCacheInputTokens,
    cacheReadInputTokens,
  };
}

/**
 * Cost in USD minor units at the pinned prices. The provider bills fractional
 * cents through its allowance, but ModelUsageRecord.costMinor is an integer,
 * so any positive spend rounds up to one minor unit instead of recording
 * every in-ceiling step as zero (ceilings: NFR-020/021/022).
 */
export function modelStepCostMinorUsd(usage: ResolvedUsage): number {
  const usd =
    (usage.noCacheInputTokens *
      MODEL_PRICING_USD_PER_MILLION_TOKENS.input +
      usage.cacheReadInputTokens *
        MODEL_PRICING_USD_PER_MILLION_TOKENS.cacheRead +
      usage.outputTokens * MODEL_PRICING_USD_PER_MILLION_TOKENS.output) /
    1_000_000;
  return usd <= 0 ? 0 : Math.ceil(usd * 100);
}

const MOCK_RESPONSE_TEXT = "deterministic mock response";

function estimateTokens(text: string): number {
  return Math.max(1, Math.ceil(text.length / 4));
}

/**
 * Deterministic offline caller (the Phase 0 default; NFR-020..022 run
 * against the mock harness only until the feature-phase evaluations). Token
 * counts derive only from message lengths, so runs are reproducible.
 */
export function createMockModelCaller(): LiveModelCaller {
  return async ({ messages }) => ({
    text: MOCK_RESPONSE_TEXT,
    finishReason: "stop",
    usage: {
      inputTokens: estimateTokens(
        messages.map((message) => message.content).join("\n"),
      ),
      outputTokens: estimateTokens(MOCK_RESPONSE_TEXT),
    },
  });
}

function mapUsage(usage: LanguageModelUsage): LiveCallUsage {
  return {
    inputTokens: usage.inputTokens,
    outputTokens: usage.outputTokens,
    noCacheInputTokens: usage.inputTokenDetails.noCacheTokens,
    cacheReadInputTokens: usage.inputTokenDetails.cacheReadTokens,
  };
}

/**
 * Live caller: pinned model through the OpenAI Responses surface at the
 * ADR-002 endpoint, own user-agent, and the per-conversation session
 * correlation header. Retries stay at zero here; the queued orchestrator
 * owns bounded step retries so one usage record covers one model step.
 *
 * AI SDK 7 rejects `system` messages inside `messages` (AI_InvalidPromptError);
 * the documented `instructions` option carries the assembled system prompt
 * (FEAT-003 policy/confirmed context/response design) instead, and only
 * conversation messages are passed in `messages`.
 */
export function createLiveModelCaller(apiKey: string): LiveModelCaller {
  return async ({ messages, sessionId, signal }) => {
    const provider = createOpenAI({
      baseURL: MODEL_GATEWAY_PIN.baseUrl,
      apiKey,
      name: MODEL_GATEWAY_PIN.provider,
      headers: {
        "User-Agent": "envoy-server",
        ...(sessionId ? { "x-opencode-session": sessionId } : {}),
      },
    });
    const systemPromptParts: string[] = [];
    const conversationMessages: ModelMessage[] = [];
    for (const message of messages) {
      if (message.role === "system") {
        systemPromptParts.push(message.content);
      } else {
        conversationMessages.push({
          role: message.role,
          content: message.content,
        });
      }
    }
    const instructions =
      systemPromptParts.length > 0
        ? systemPromptParts.join("\n\n")
        : undefined;
    const result = await generateText({
      model: provider.responses(MODEL_GATEWAY_PIN.modelVersion),
      ...(instructions !== undefined ? { instructions } : {}),
      messages: conversationMessages,
      abortSignal: signal,
      maxRetries: 0,
    });
    return {
      text: result.text,
      finishReason: result.finishReason,
      usage: mapUsage(result.usage),
    };
  };
}

function providerStatusCode(error: unknown): number | undefined {
  if (error instanceof APICallError) {
    return error.statusCode;
  }
  if (
    typeof error === "object" &&
    error !== null &&
    "statusCode" in error &&
    typeof error.statusCode === "number"
  ) {
    return error.statusCode;
  }
  return undefined;
}

/**
 * Maps provider failures onto the deterministic gateway kinds the feature
 * fallbacks key on. Provider payloads and messages never enter the mapped
 * error's message (the original is kept as `cause` for server-side logging).
 */
function toModelGatewayError(
  error: unknown,
  featureId: ModelGatewayFeatureId,
): ModelGatewayError {
  if (error instanceof ModelGatewayError) {
    return error;
  }
  const name = error instanceof Error ? error.name : "";
  if (name === "AbortError" || name === "TimeoutError") {
    return new ModelGatewayError("timeout", { featureId, cause: error });
  }
  if (providerStatusCode(error) === 429) {
    return new ModelGatewayError("rate-limited", { featureId, cause: error });
  }
  return new ModelGatewayError("provider-unavailable", {
    featureId,
    cause: error,
  });
}

export interface ModelGatewayOptions {
  config: ModelGatewayConfig;
  recorder: ModelUsageRecorder;
  /** Test seam for live mode; ignored in mock mode. */
  liveCaller?: LiveModelCaller;
  now?: () => Date;
  createId?: () => string;
}

export interface ModelGateway {
  readonly mode: ModelGatewayMode;
  generate(request: ModelGatewayRequest): Promise<ModelGatewayResult>;
}

export function createModelGateway(
  options: ModelGatewayOptions,
): ModelGateway {
  const { config, recorder } = options;
  const now = options.now ?? (() => new Date());
  const createId = options.createId ?? (() => crypto.randomUUID());

  let caller: LiveModelCaller;
  if (config.mode === "live") {
    if (options.liveCaller !== undefined) {
      caller = options.liveCaller;
    } else if (config.apiKey !== undefined) {
      caller = createLiveModelCaller(config.apiKey);
    } else {
      throw new ModelGatewayError("config", {
        message: "Live model gateway requires OPENCODE_GO_API_KEY",
      });
    }
  } else {
    caller = createMockModelCaller();
  }

  return {
    mode: config.mode,

    async generate(
      request: ModelGatewayRequest,
    ): Promise<ModelGatewayResult> {
      validateRequest(request);
      const { featureId } = request;
      if (request.signal?.aborted) {
        throw new ModelGatewayError("timeout", { featureId });
      }

      const timeoutMs = request.timeoutMs ?? config.timeoutMs;
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), timeoutMs);
      const onCallerAbort = () => controller.abort();
      request.signal?.addEventListener("abort", onCallerAbort, {
        once: true,
      });

      let callResult: LiveCallResult;
      try {
        callResult = await caller({
          messages: request.messages,
          sessionId:
            request.sessionId ?? request.ownerSessionId ?? request.friendThreadId,
          signal: controller.signal,
        });
      } catch (error) {
        throw toModelGatewayError(error, featureId);
      } finally {
        clearTimeout(timer);
        request.signal?.removeEventListener("abort", onCallerAbort);
      }

      const usage = resolveUsage(callResult.usage);
      if (usage === null) {
        // No trustworthy token counts: fabricating a zero-cost record would
        // hide unaccounted spend, so the step fails as unusable output.
        throw new ModelGatewayError("malformed-output", { featureId });
      }

      const record: ModelUsageRecord = {
        id: createId(),
        featureId,
        ...(request.accountId ? { accountId: request.accountId } : {}),
        ...(request.personalAgentId
          ? { personalAgentId: request.personalAgentId }
          : {}),
        ...(request.ownerSessionId
          ? { ownerSessionId: request.ownerSessionId }
          : {}),
        ...(request.friendThreadId
          ? { friendThreadId: request.friendThreadId }
          : {}),
        provider: MODEL_GATEWAY_PIN.provider,
        modelVersion: MODEL_GATEWAY_PIN.modelVersion,
        inputTokens: usage.inputTokens,
        outputTokens: usage.outputTokens,
        costMinor: modelStepCostMinorUsd(usage),
        costCurrency: "USD",
        createdAt: now().toISOString(),
      };

      // Record before any text reaches the caller: a step whose cost
      // accounting could not be persisted is visibly incomplete, never
      // reported complete (apps/server AGENTS.md, Model Gateway discipline).
      try {
        await recorder.recordUsage(record);
      } catch (error) {
        throw new ModelGatewayError("usage-recording-failed", {
          featureId,
          cause: error,
        });
      }

      if (callResult.finishReason === "content-filter") {
        throw new ModelGatewayError("refusal", { featureId });
      }
      if (
        callResult.finishReason !== "stop" ||
        callResult.text.trim() === ""
      ) {
        throw new ModelGatewayError("malformed-output", { featureId });
      }

      const costCeilingMinorUsd = FEATURE_COST_CEILINGS_MINOR_USD[featureId];
      return {
        text: callResult.text,
        finishReason: callResult.finishReason,
        mode: config.mode,
        usage: record,
        costCeilingMinorUsd,
        withinCostCeiling: record.costMinor <= costCeilingMinorUsd,
      };
    },
  };
}

/** Builds a gateway from environment values (defaults to process.env). */
export function createModelGatewayFromEnv(
  source: EnvSource,
  options: Omit<ModelGatewayOptions, "config">,
): ModelGateway {
  return createModelGateway({
    ...options,
    config: parseModelGatewayConfig(source),
  });
}

/**
 * The only gateway construction application entrypoints use (ADR-002):
 * pinned model, live transport, fail fast. A missing or blank
 * OPENCODE_GO_API_KEY throws a named `config` ModelGatewayError at
 * construction — the caller refuses to boot or process a turn instead
 * of ever substituting a mock or unpinned answer. Unit tests inject a
 * stub only at the SDK transport boundary (`liveCaller`).
 */
export function createPinnedLiveModelGateway(options: {
  apiKey: string | undefined;
  recorder: ModelUsageRecorder;
  liveCaller?: LiveModelCaller;
  timeoutMs?: number;
  now?: () => Date;
  createId?: () => string;
}): ModelGateway {
  const apiKey = options.apiKey?.trim() ?? "";
  if (apiKey === "" && options.liveCaller === undefined) {
    throw new ModelGatewayError("config", {
      message: "OPENCODE_GO_API_KEY is not set",
    });
  }
  return createModelGateway({
    config: {
      mode: "live",
      apiKey: apiKey === "" ? undefined : apiKey,
      timeoutMs: options.timeoutMs ?? MODEL_GATEWAY_DEFAULT_TIMEOUT_MS,
    },
    recorder: options.recorder,
    liveCaller: options.liveCaller,
    now: options.now,
    createId: options.createId,
  });
}
