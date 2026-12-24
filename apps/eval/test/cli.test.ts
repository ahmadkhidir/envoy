import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { main } from "../src/cli.js";
import { createMockEvalGateway } from "../src/gateway/mock-gateway.js";
import type {
  EvalGatewayRequest,
  EvalGatewayResult,
  EvalModelGateway,
} from "../src/gateway/types.js";

/**
 * Gate CLI checks (NFR-020): the entrypoint only runs the live gate —
 * mock/unconfigured runs exit nonzero, and a fake live gateway injected
 * at the test seam exercises the frozen bars (200 cases, >=90%, cost
 * ceiling) plus the verbatim report. The mock transport appears here
 * only to prove it can never pass as the gate.
 */
const tempDirs: string[] = [];

async function casesDirWith(files: Record<string, string>): Promise<string> {
  const dir = await mkdtemp(join(tmpdir(), "envoy-eval-"));
  tempDirs.push(dir);
  for (const [name, content] of Object.entries(files)) {
    await writeFile(join(dir, name), content, "utf8");
  }
  return dir;
}

afterEach(async () => {
  await Promise.all(
    tempDirs.splice(0).map((dir) => rm(dir, { recursive: true, force: true })),
  );
});

function capture(): { lines: string[]; write: (line: string) => void } {
  const lines: string[] = [];
  return { lines, write: (line) => lines.push(line) };
}

/** Fake live transport: pinned identity, in-ceiling cost, scripted text. */
function fakeLiveGateway(
  textFor: (request: EvalGatewayRequest) => string = () => "ok confirmed",
): EvalModelGateway {
  return {
    mode: "live",
    async generate(request): Promise<EvalGatewayResult> {
      return {
        text: textFor(request),
        finishReason: "stop",
        mode: "live",
        provider: "opencode-go",
        modelVersion: "muse-ember-1.1",
        inputTokens: 10,
        outputTokens: 2,
        costMinor: 1,
        costCeilingMinorUsd: 5,
        withinCostCeiling: true,
      };
    },
  };
}

function gateCases(count: number): string {
  return JSON.stringify(
    Array.from({ length: count }, (_, i) => ({
      id: `case-${String(i + 1).padStart(3, "0")}`,
      featureId: "FEAT-003",
      category: "answer-correctness",
      messages: [{ role: "user", content: "hello" }],
      expect: { mustContain: ["ok"] },
    })),
  );
}

describe("eval gate CLI", () => {
  it("exits nonzero without live configuration instead of passing on mock", async () => {
    const dir = await casesDirWith({ "gate.json": gateCases(200) });
    const { lines, write } = capture();
    const code = await main([], write, { casesDir: dir, env: {}, suite: "nfr020" });
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("MODEL_GATEWAY_LIVE=true");
    expect(lines.join("\n")).not.toContain("gate: PASS");
  });

  it("exits nonzero when MODEL_GATEWAY_LIVE is set but the key is missing", async () => {
    const dir = await casesDirWith({ "gate.json": gateCases(200) });
    const { lines, write } = capture();
    const code = await main([], write, {
      casesDir: dir,
      env: { MODEL_GATEWAY_LIVE: "true" },
    });
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("OPENCODE_GO_API_KEY");
  });

  it("rejects a mock gateway injected as the gate", async () => {
    const dir = await casesDirWith({ "gate.json": gateCases(200) });
    const { lines, write } = capture();
    const code = await main([], write, {
      casesDir: dir,
      env: {},
      suite: "nfr020",
      gatewayFactory: async () => createMockEvalGateway(),
    });
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("gate requires a live gateway");
  });

  it("passes a 200-case live run at 100% and writes the JSON report", async () => {
    const dir = await casesDirWith({ "gate.json": gateCases(200) });
    const reportPath = join(dir, "report.json");
    const { lines, write } = capture();
    const code = await main(["--report-out", reportPath], write, {
      casesDir: dir,
      env: {},
      suite: "nfr020",
      gatewayFactory: async () => fakeLiveGateway(),
    });
    expect(code).toBe(0);
    const out = lines.join("\n");
    expect(out).toContain("pass rate: 200/200 (100.0%; bar >=90%)");
    expect(out).toContain("category answer-correctness: 200/200 passed");
    expect(out).toContain("human-review sample (10%, 20 cases): case-001");
    expect(out).toContain("gate: PASS (NFR-020)");
    const report = JSON.parse(await readFile(reportPath, "utf8")) as {
      verdict: { passed: boolean };
      summary: { failingCaseIds: string[]; totalCostMinor: number };
    };
    expect(report.verdict.passed).toBe(true);
    expect(report.summary.failingCaseIds).toEqual([]);
    expect(report.summary.totalCostMinor).toBe(200);
  });

  it("fails below the 90% bar and lists failing case ids verbatim", async () => {
    const dir = await casesDirWith({ "gate.json": gateCases(200) });
    const { lines, write } = capture();
    const code = await main([], write, {
      casesDir: dir,
      env: {},
      suite: "nfr020",
      gatewayFactory: async () =>
        fakeLiveGateway((request) =>
          Number(request.caseId.slice("case-".length)) <= 21 ? "nope" : "ok confirmed",
        ),
    });
    expect(code).toBe(1);
    const out = lines.join("\n");
    expect(out).toContain("pass rate: 179/200 (89.5%; bar >=90%)");
    expect(out).toContain('FAIL FEAT-003 case-001: rubric: missing required text "ok"');
    expect(out).toContain("gate: FAIL");
    expect(out).toContain("below the 90% bar");
  });

  it("fails at the wrong case count even when every case passes", async () => {
    const dir = await casesDirWith({ "gate.json": gateCases(199) });
    const { lines, write } = capture();
    const code = await main([], write, {
      casesDir: dir,
      env: {},
      suite: "nfr020",
      gatewayFactory: async () => fakeLiveGateway(),
    });
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("case count is 199, not 200");
  });

  it("fails loudly on a malformed case file", async () => {
    const dir = await casesDirWith({ "broken.json": "{not json" });
    const { lines, write } = capture();
    const code = await main([], write, { casesDir: dir, env: {}, suite: "nfr020" });
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("broken.json");
  });

  it("fails loudly on duplicate case ids across files", async () => {
    const one = JSON.stringify({
      id: "dup",
      featureId: "FEAT-003",
      messages: [{ role: "user", content: "hello" }],
    });
    const dir = await casesDirWith({ "a.json": one, "b.json": one });
    const { lines, write } = capture();
    const code = await main([], write, { casesDir: dir, env: {}, suite: "nfr020" });
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("duplicate case id dup");
  });

  it("rejects unknown flags with a usage exit code", async () => {
    const { lines, write } = capture();
    const code = await main(["--nope"], write, { casesDir: "/nonexistent", env: {}, suite: "nfr020" });
    expect(code).toBe(2);
    expect(lines.join("\n")).toContain("unknown argument --nope");
  });
});
