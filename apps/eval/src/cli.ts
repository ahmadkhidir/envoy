import { readdir, readFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { createMockEvalGateway } from "./gateway/mock-gateway.js";
import { EVAL_FEATURE_IDS } from "./gateway/types.js";
import {
  runEvalCases,
  type EvalCase,
  type EvalRunSummary,
} from "./runner.js";

/**
 * Evaluation harness CLI entrypoint (NFR-020, NFR-021, NFR-022). Phase 0
 * skeleton: loads JSON cases from `cases/` (none shipped yet), runs them
 * through the deterministic mock gateway, and reports per-case outcomes
 * plus per-feature totals. Mock mode is explicit in every run line and is
 * never a release-gate pass; the live pinned-model gate replaces the mock
 * behind the same entrypoint in the feature phases. Exit codes: 0 = all
 * cases passed (or no cases in skeleton), 1 = a case failed or cases
 * could not be loaded, 2 = usage error.
 */
export interface CliOptions {
  casesDir?: string;
}

const USAGE = [
  "Usage: envoy-eval [--cases-dir <path>]",
  "Runs evaluation cases through the deterministic mock gateway (skeleton).",
];

function defaultCasesDir(): string {
  // src/cli.ts and dist/cli.js both sit one level below the package root.
  return join(dirname(fileURLToPath(import.meta.url)), "..", "cases");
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
  const messages = candidate["messages"];
  if (!Array.isArray(messages) || messages.length === 0) return false;
  return messages.every(
    (message) =>
      typeof message === "object" &&
      message !== null &&
      typeof (message as Record<string, unknown>)["content"] === "string" &&
      ["system", "user", "assistant"].includes(
        String((message as Record<string, unknown>)["role"]),
      ),
  );
}

/**
 * Loads `*.json` cases from the cases directory in filename order. A
 * missing directory means no cases (the skeleton ships none); a malformed
 * file fails loudly with the file name instead of being silently skipped.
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
    if (!isValidCaseShape(parsed)) {
      throw new Error(`invalid eval case file ${file}: unexpected case shape`);
    }
    cases.push(parsed);
  }
  return cases;
}

export function formatSummary(summary: EvalRunSummary): string[] {
  const lines: string[] = [];
  for (const result of summary.results) {
    const verdict = result.status === "passed" ? "PASS" : "FAIL";
    lines.push(`${verdict} ${result.featureId} ${result.caseId}: ${result.reason}`);
  }
  lines.push(
    `total=${summary.total} passed=${summary.passed} failed=${summary.failed}`,
  );
  return lines;
}

export async function main(
  argv: readonly string[],
  write: (line: string) => void,
  options: CliOptions = {},
): Promise<number> {
  let casesDir = options.casesDir ?? defaultCasesDir();
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--help" || arg === "-h") {
      for (const line of USAGE) write(line);
      return 0;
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
    write(`eval: unknown argument ${arg}`);
    return 2;
  }

  let cases: EvalCase[];
  try {
    cases = await loadCases(casesDir);
  } catch (error) {
    write(`eval: ${error instanceof Error ? error.message : String(error)}`);
    return 1;
  }

  write(
    "mode: mock (deterministic offline gateway; not a release gate result)",
  );
  if (cases.length === 0) {
    write(`No evaluation cases found in ${casesDir}; skeleton run only.`);
    write("total=0 passed=0 failed=0");
    return 0;
  }

  const summary = await runEvalCases(cases, createMockEvalGateway());
  for (const line of formatSummary(summary)) write(line);
  return summary.failed > 0 ? 1 : 0;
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
