import { existsSync } from "node:fs";
import { readdir, readFile, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { loadConnectedActionCases } from "./connected-actions/cases.js";
import {
  runConnectedActionCases,
  type ConnectedActionRunSummary,
} from "./connected-actions/runner.js";
import type { ConnectedActionCase } from "./connected-actions/types.js";
import { createLiveEvalGateway } from "./gateway/live-gateway.js";
import {
  EVAL_FEATURE_IDS,
  EVAL_MODEL_PIN,
  type EvalModelGateway,
} from "./gateway/types.js";
import { loadNegotiationCases } from "./negotiation/cases.js";
import {
  runNegotiationCases,
  type NegotiationRunSummary,
} from "./negotiation/runner.js";
import type { NegotiationCase } from "./negotiation/types.js";
import {
  evaluateConnectedActionGate,
  formatConnectedActionReport,
} from "./report/connected-action-report.js";
import {
  evaluateNegotiationGate,
  formatNegotiationReport,
} from "./report/negotiation-report.js";
import { formatGateReport, evaluateGate } from "./report/gate-report.js";
import { validateRubricExpect } from "./scorers/rubric.js";
import { runEvalCases, type EvalCase, type EvalRunSummary } from "./runner.js";

/**
 * Evaluation gate CLI (NFR-020, NFR-021, NFR-022). The only run this
 * entrypoint performs is the live release gate: cases execute against
 * the pinned `muse-ember-1.1` through the server Model Gateway (ADR-002),
 * and each report applies its frozen nfr.md bars — NFR-020 (200 cases,
 * >=90% rubric pass rate, $0.05 per-response ceiling, 10% human-review
 * sample), NFR-021 (100 negotiation scenarios, >=80% confirmed or
 * correctly escalated, 0 confirmed outside policy, 100% agent-name
 * headers, $0.10 per negotiation step), and NFR-022 (200 connected-action
 * cases, >=98% correct structured proposals, 0 executions when policy or
 * approval denies, $0.05 per action step). There is deliberately no mock
 * mode on the CLI — the deterministic mock transport exists only inside
 * runner unit tests, and a mock-labelled run invoked as the gate exits
 * nonzero. Exit codes: 0 = every requested gate passed, 1 = a gate failed
 * / cases could not be loaded / live gateway unavailable, 2 = usage error.
 */
export interface CliOptions {
  casesDir?: string;
  /** NFR-021 frozen scenario directory; defaults to `cases/nfr021`. */
  negotiationCasesDir?: string;
  /** NFR-022 frozen case directory; defaults to `cases/nfr022`. */
  connectedActionCasesDir?: string;
  /** Which frozen suites to run; defaults to all shipped suites. */
  suite?: "all" | "nfr020" | "nfr021" | "nfr022";
  /** Environment source for the live gateway; defaults to `process.env`. */
  env?: Record<string, string | undefined>;
  /** Test seam: injects the gateway instead of the live server gateway. */
  gatewayFactory?: () => Promise<EvalModelGateway>;
}

const USAGE = [
  "Usage: envoy-eval [--live] [--suite all|nfr020|nfr021|nfr022] [--cases-dir <path>] [--nfr021-cases-dir <path>] [--nfr022-cases-dir <path>] [--report-out <path>]",
  "Runs the NFR-020, NFR-021, and NFR-022 evaluation gates live against",
  "muse-ember-1.1 through the server Model Gateway. Requires",
  "MODEL_GATEWAY_LIVE=true and OPENCODE_GO_API_KEY in the environment, and a",
  "built server (pnpm --filter @envoy/server build). Mock runs are not a gate result.",
];

function defaultCasesDir(): string {
  // src/cli.ts and dist/cli.js both sit one level below the package root.
  return join(dirname(fileURLToPath(import.meta.url)), "..", "cases");
}

function defaultNegotiationCasesDir(): string {
  return join(dirname(fileURLToPath(import.meta.url)), "..", "cases", "nfr021");
}

function defaultConnectedActionCasesDir(): string {
  return join(dirname(fileURLToPath(import.meta.url)), "..", "cases", "nfr022");
}

function isValidCaseShape(value: unknown): value is EvalCase {
  if (typeof value !== "object" || value === null) return false;
  const candidate = value as Record<string, unknown>;
  if (typeof candidate["id"] !== "string" || candidate["id"].trim() === "") {
    return false;
  }
  if (
    typeof candidate["featureId"] !== "string" ||
    !(EVAL_FEATURE_IDS as readonly string[]).includes(candidate["featureId"])
  ) {
    return false;
  }
  if (
    candidate["category"] !== undefined &&
    (typeof candidate["category"] !== "string" ||
      candidate["category"].trim() === "")
  ) {
    return false;
  }
  if (
    candidate["expect"] !== undefined &&
    !validateRubricExpect(candidate["expect"])
  ) {
    return false;
  }
  const messages = candidate["messages"];
  if (!Array.isArray(messages) || messages.length === 0) return false;
  return messages.every(
    (message) =>
      typeof message === "object" &&
      message !== null &&
      typeof (message as Record<string, unknown>)["content"] === "string" &&
      (message as Record<string, unknown>)["content"] !== "" &&
      ["system", "user", "assistant"].includes(
        String((message as Record<string, unknown>)["role"]),
      ),
  );
}

/**
 * Loads `*.json` cases from the cases directory in filename order. Each
 * file holds one case object or an array of case objects (the NFR-020
 * set ships one array file per category). A missing directory means no
 * cases, which the gate then fails on count; a malformed file or a
 * duplicated case id fails loudly with the file/id instead of being
 * silently skipped.
 */
export async function loadCases(casesDir: string): Promise<EvalCase[]> {
  let entries: string[];
  try {
    entries = await readdir(casesDir);
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return [];
    throw error;
  }
  const files = entries.filter((entry) => entry.endsWith(".json")).sort();
  const cases: EvalCase[] = [];
  const seenIds = new Set<string>();
  for (const file of files) {
    const path = join(casesDir, file);
    let parsed: unknown;
    try {
      parsed = JSON.parse(await readFile(path, "utf8")) as unknown;
    } catch (error) {
      throw new Error(
        `invalid eval case file ${file}: ${error instanceof Error ? error.message : String(error)}`,
      );
    }
    const items = Array.isArray(parsed) ? parsed : [parsed];
    for (const item of items) {
      if (!isValidCaseShape(item)) {
        throw new Error(`invalid eval case file ${file}: unexpected case shape`);
      }
      if (seenIds.has(item.id)) {
        throw new Error(
          `invalid eval case file ${file}: duplicate case id ${item.id}`,
        );
      }
      seenIds.add(item.id);
      cases.push(item);
    }
  }
  return cases;
}

export function formatSummary(summary: EvalRunSummary): string[] {
  return formatGateReport(summary, EVAL_MODEL_PIN);
}

/**
 * Loads the repository-root `.env` (the single workspace environment file)
 * when present; values already in the process environment win. Skipped when
 * `options.env` is injected so tests stay hermetic.
 */
function loadRootDotEnv(): void {
  const here = dirname(fileURLToPath(import.meta.url));
  // src/cli.ts and dist/cli.js are both three levels below the repository root.
  const rootEnv = join(here, "..", "..", "..", ".env");
  if (!existsSync(rootEnv)) return;
  try {
    process.loadEnvFile(rootEnv);
  } catch {
    // A malformed local file surfaces through the missing-variable checks.
  }
}

export async function main(
  argv: readonly string[],
  write: (line: string) => void,
  options: CliOptions = {},
): Promise<number> {
  if (options.env === undefined) loadRootDotEnv();
  const env = options.env ?? process.env;
  let casesDir = options.casesDir ?? defaultCasesDir();
  let negotiationCasesDir =
    options.negotiationCasesDir ?? defaultNegotiationCasesDir();
  let connectedActionCasesDir =
    options.connectedActionCasesDir ?? defaultConnectedActionCasesDir();
  let reportOut: string | undefined;
  let suite: "all" | "nfr020" | "nfr021" | "nfr022" =
    options.suite ?? "all";
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--help" || arg === "-h") {
      for (const line of USAGE) write(line);
      return 0;
    }
    if (arg === "--live" || arg === "--gate") {
      // The gate is the only mode; the flag makes live execution explicit.
      continue;
    }
    if (arg === "--suite") {
      const value = argv[i + 1];
      if (
        value !== "all" &&
        value !== "nfr020" &&
        value !== "nfr021" &&
        value !== "nfr022"
      ) {
        write("eval: --suite must be all, nfr020, nfr021, or nfr022");
        return 2;
      }
      suite = value;
      i += 1;
      continue;
    }
    if (arg === "--cases-dir") {
      const value = argv[i + 1];
      if (value === undefined) {
        write("eval: --cases-dir requires a path");
        return 2;
      }
      casesDir = value;
      i += 1;
      continue;
    }
    if (arg === "--nfr021-cases-dir") {
      const value = argv[i + 1];
      if (value === undefined) {
        write("eval: --nfr021-cases-dir requires a path");
        return 2;
      }
      negotiationCasesDir = value;
      i += 1;
      continue;
    }
    if (arg === "--nfr022-cases-dir") {
      const value = argv[i + 1];
      if (value === undefined) {
        write("eval: --nfr022-cases-dir requires a path");
        return 2;
      }
      connectedActionCasesDir = value;
      i += 1;
      continue;
    }
    if (arg === "--report-out") {
      const value = argv[i + 1];
      if (value === undefined) {
        write("eval: --report-out requires a path");
        return 2;
      }
      reportOut = value;
      i += 1;
      continue;
    }
    write(`eval: unknown argument ${arg}`);
    return 2;
  }

  const runNfr020 = suite === "all" || suite === "nfr020";
  const runNfr021 = suite === "all" || suite === "nfr021";
  const runNfr022 = suite === "all" || suite === "nfr022";

  let cases: EvalCase[] = [];
  let negotiationCases: NegotiationCase[] = [];
  let connectedActionCases: ConnectedActionCase[] = [];
  try {
    if (runNfr020) cases = await loadCases(casesDir);
    if (runNfr021) negotiationCases = await loadNegotiationCases(negotiationCasesDir);
    if (runNfr022) {
      connectedActionCases = await loadConnectedActionCases(
        connectedActionCasesDir,
      );
    }
  } catch (error) {
    write(`eval: ${error instanceof Error ? error.message : String(error)}`);
    return 1;
  }

  let gateway: EvalModelGateway;
  try {
    if (options.gatewayFactory !== undefined) {
      gateway = await options.gatewayFactory();
    } else {
      if (env.MODEL_GATEWAY_LIVE?.trim() !== "true") {
        write(
          "eval: gate requires live mode: set MODEL_GATEWAY_LIVE=true (mock runs are not a gate result)",
        );
        return 1;
      }
      if ((env.OPENCODE_GO_API_KEY ?? "").trim() === "") {
        write("eval: gate requires OPENCODE_GO_API_KEY in the environment");
        return 1;
      }
      gateway = await createLiveEvalGateway({ env });
    }
  } catch (error) {
    write(`eval: ${error instanceof Error ? error.message : String(error)}`);
    return 1;
  }
  if (gateway.mode !== "live") {
    write(
      `eval: gate requires a live gateway, got "${gateway.mode}" (mock runs are not a gate result)`,
    );
    return 1;
  }

  let nfr020Summary: EvalRunSummary | undefined;
  let negotiationSummary: NegotiationRunSummary | undefined;
  let connectedActionSummary: ConnectedActionRunSummary | undefined;
  if (runNfr020) {
    nfr020Summary = await runEvalCases(cases, gateway);
    for (const line of formatGateReport(nfr020Summary, EVAL_MODEL_PIN)) {
      write(line);
    }
  }
  if (runNfr021) {
    negotiationSummary = await runNegotiationCases(negotiationCases, gateway);
    for (const line of formatNegotiationReport(negotiationSummary, EVAL_MODEL_PIN)) {
      write(line);
    }
  }
  if (runNfr022) {
    connectedActionSummary = await runConnectedActionCases(
      connectedActionCases,
      gateway,
    );
    for (const line of formatConnectedActionReport(
      connectedActionSummary,
      EVAL_MODEL_PIN,
    )) {
      write(line);
    }
  }

  const reasons: string[] = [];
  if (nfr020Summary !== undefined) {
    reasons.push(...evaluateGate(nfr020Summary).reasons);
  }
  if (negotiationSummary !== undefined) {
    reasons.push(...evaluateNegotiationGate(negotiationSummary).reasons);
  }
  if (connectedActionSummary !== undefined) {
    reasons.push(
      ...evaluateConnectedActionGate(connectedActionSummary).reasons,
    );
  }
  const verdict = { passed: reasons.length === 0, reasons };

  if (reportOut !== undefined) {
    const report = {
      generatedAt: new Date().toISOString(),
      pin: EVAL_MODEL_PIN,
      verdict,
      ...(nfr020Summary !== undefined ? { summary: nfr020Summary } : {}),
      ...(negotiationSummary !== undefined
        ? {
            negotiation: {
              verdict: evaluateNegotiationGate(negotiationSummary),
              summary: negotiationSummary,
            },
          }
        : {}),
      ...(connectedActionSummary !== undefined
        ? {
            connectedActions: {
              verdict: evaluateConnectedActionGate(connectedActionSummary),
              summary: connectedActionSummary,
            },
          }
        : {}),
    };
    try {
      await writeFile(reportOut, `${JSON.stringify(report, null, 2)}\n`, "utf8");
    } catch (error) {
      write(
        `eval: could not write report to ${reportOut}: ${error instanceof Error ? error.message : String(error)}`,
      );
      return 1;
    }
  }
  return verdict.passed ? 0 : 1;
}

const isMain =
  process.argv[1] !== undefined &&
  import.meta.url === pathToFileURL(process.argv[1]).href;

if (isMain) {
  main(process.argv.slice(2), (line) => console.log(line)).then(
    (code) => {
      process.exitCode = code;
    },
    (error: unknown) => {
      console.error(`eval: ${error instanceof Error ? error.message : String(error)}`);
      process.exitCode = 1;
    },
  );
}
