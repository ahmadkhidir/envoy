import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import {
  EVAL_MODEL_PIN,
  FEATURE_COST_CEILINGS_MINOR_USD,
  type EvalGatewayRequest,
  type EvalGatewayResult,
  type EvalModelGateway,
} from "./types.js";

/**
 * Live gate transport (NFR-020, ADR-002): the harness reaches the pinned
 * `muse-ember-1.1` only through the server Model Gateway in `apps/server`
 * — the single outbound caller to the foundation provider — never by
 * calling the provider directly and never via a provider package in this
 * package (apps/eval AGENTS.md, Gateway-only model access). The server
 * gateway is consumed from its built output
 * (`apps/server/dist/model-gateway/model-gateway.js`, produced by
 * `pnpm --filter @envoy/server build`), dynamically imported so this
 * package needs no provider dependency and no cross-package source import.
 *
 * The pin is asserted before any case runs: provider, exact model
 * version, and endpoint must match the ADR-002 pin recorded in
 * `EVAL_MODEL_PIN`, and live mode requires the server gateway's own
 * configuration contract (`MODEL_GATEWAY_LIVE=true` plus
 * `OPENCODE_GO_API_KEY`). On any mismatch or missing build this factory
 * throws and the CLI exits nonzero — never a recorded pass.
 *
 * Usage records are captured in memory and surfaced per case through the
 * result's token/cost fields (and the CLI JSON report); the eval process
 * holds no database connection, so persisting ModelUsageRecord rows to
 * the Relational Store remains the server recorder's path when the
 * gateway runs in the server process.
 */
type EnvSource = Record<string, string | undefined>;

interface ServerGatewayResult {
  text: string;
  finishReason: string;
  mode: string;
  usage: {
    provider: string;
    modelVersion: string;
    inputTokens: number;
    outputTokens: number;
    costMinor: number;
  };
  costCeilingMinorUsd: number;
  withinCostCeiling: boolean;
}

interface ServerModelGateway {
  readonly mode: string;
  generate(request: {
    featureId: string;
    messages: EvalGatewayRequest["messages"];
    sessionId?: string;
  }): Promise<ServerGatewayResult>;
}

interface ServerGatewayModule {
  MODEL_GATEWAY_PIN?: {
    provider?: unknown;
    modelVersion?: unknown;
    baseUrl?: unknown;
  };
  parseModelGatewayConfig?: (source: EnvSource) => {
    mode: string;
    apiKey?: string;
    timeoutMs: number;
  };
  createModelGateway?: (options: {
    config: { mode: string; apiKey?: string; timeoutMs: number };
    recorder: { recordUsage(record: unknown): Promise<void> };
  }) => ServerModelGateway;
}

export const SERVER_GATEWAY_PIN = Object.freeze({
  provider: "opencode-go",
  modelVersion: "muse-ember-1.1",
  baseUrl: "https://opencode.ai/inference/go/openai/v1",
});

export interface LiveGatewayOptions {
  env?: EnvSource;
  /** Test seam: replaces the dynamic import of the built server gateway. */
  importModule?: (url: string) => Promise<unknown>;
  /** Override for the built server gateway module URL (tests, layouts). */
  moduleUrl?: string;
}

/**
 * Default location of the built server gateway. Both `src/gateway/` (via
 * a TS runner) and `dist/gateway/` (the shipped CLI) sit two levels below
 * the package root, so `../../server/dist/...` from this file's directory
 * resolves to `apps/server/dist/model-gateway/model-gateway.js`.
 */
export function defaultServerGatewayModuleUrl(): string {
  const packageRoot = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
  return pathToFileURL(
    join(packageRoot, "..", "server", "dist", "model-gateway", "model-gateway.js"),
  ).href;
}

export async function createLiveEvalGateway(
  options: LiveGatewayOptions = {},
): Promise<EvalModelGateway> {
  const env = options.env ?? process.env;
  const importModule =
    options.importModule ??
    ((url: string) => import(/* @vite-ignore */ url) as Promise<unknown>);
  const moduleUrl = options.moduleUrl ?? defaultServerGatewayModuleUrl();

  let loaded: unknown;
  try {
    loaded = await importModule(moduleUrl);
  } catch {
    throw new Error(
      "server Model Gateway build not found; run `pnpm --filter @envoy/server build` first",
    );
  }
  const gatewayModule = loaded as ServerGatewayModule;
  const pin = gatewayModule.MODEL_GATEWAY_PIN;
  if (
    pin === undefined ||
    pin.provider !== SERVER_GATEWAY_PIN.provider ||
    pin.modelVersion !== SERVER_GATEWAY_PIN.modelVersion ||
    pin.baseUrl !== SERVER_GATEWAY_PIN.baseUrl
  ) {
    throw new Error(
      `server Model Gateway pin mismatch: expected ${SERVER_GATEWAY_PIN.provider}/${SERVER_GATEWAY_PIN.modelVersion} at ${SERVER_GATEWAY_PIN.baseUrl}`,
    );
  }
  if (
    pin.provider !== EVAL_MODEL_PIN.provider ||
    pin.modelVersion !== EVAL_MODEL_PIN.modelVersion
  ) {
    throw new Error(
      `eval model pin mismatch: server gateway reports ${String(pin.provider)}/${String(pin.modelVersion)}, harness pin is ${EVAL_MODEL_PIN.provider}/${EVAL_MODEL_PIN.modelVersion}`,
    );
  }
  if (
    typeof gatewayModule.parseModelGatewayConfig !== "function" ||
    typeof gatewayModule.createModelGateway !== "function"
  ) {
    throw new Error("server Model Gateway module has an unexpected shape");
  }

  let config: ReturnType<NonNullable<ServerGatewayModule["parseModelGatewayConfig"]>>;
  try {
    config = gatewayModule.parseModelGatewayConfig({
      MODEL_GATEWAY_LIVE: "true",
      OPENCODE_GO_API_KEY: env.OPENCODE_GO_API_KEY,
    });
  } catch (error) {
    throw new Error(error instanceof Error ? error.message : String(error));
  }
  if (config.mode !== "live") {
    throw new Error(
      "server Model Gateway did not enter live mode (MODEL_GATEWAY_LIVE=true and OPENCODE_GO_API_KEY are required)",
    );
  }

  const gateway = gatewayModule.createModelGateway({
    config,
    recorder: {
      async recordUsage() {
        // Captured in memory by the server gateway result itself (token
        // counts and measured cost ride on every result); see module note.
      },
    },
  });
  if (gateway.mode !== "live") {
    throw new Error("server Model Gateway did not enter live mode");
  }

  return {
    mode: "live",
    async generate(request: EvalGatewayRequest): Promise<EvalGatewayResult> {
      const result = await gateway.generate({
        featureId: request.featureId,
        messages: request.messages,
        // Stable per-case correlation (ADR-002 session identifier).
        sessionId: `eval-${request.caseId}`,
      });
      return {
        text: result.text,
        finishReason: result.finishReason,
        mode: "live",
        provider: result.usage.provider,
        modelVersion: result.usage.modelVersion,
        inputTokens: result.usage.inputTokens,
        outputTokens: result.usage.outputTokens,
        costMinor: result.usage.costMinor,
        costCeilingMinorUsd:
          result.costCeilingMinorUsd ??
          FEATURE_COST_CEILINGS_MINOR_USD[request.featureId],
        withinCostCeiling: result.withinCostCeiling,
      };
    },
  };
}
