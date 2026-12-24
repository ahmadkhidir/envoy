import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { main } from "../../src/cli.js";
import type {
  EvalGatewayRequest,
  EvalGatewayResult,
  EvalModelGateway,
} from "../../src/gateway/types.js";
import type {
  ActionResultStatus,
  ConnectedActionCase,
  ConnectedActionCategory,
} from "../../src/connected-actions/types.js";

/**
 * NFR-022 CLI gate checks (FEAT-008): suite nfr022 runs live-only
 * through the injected gateway seam, applies the >=98% bar, 0 policy
 * violations, $0.05 per-action-step ceiling, 200-case count, writes the
 * JSON report, and exits nonzero on any miss with failing case ids
 * verbatim. Mock-labelled runs never pass the gate.
 */
const tempDirs: string[] = [];
afterEach(async () => {
  await Promise.all(
    tempDirs.splice(0).map((dir) => rm(dir, { recursive: true, force: true })),
  );
});

function actionCase(
  index: number,
  category: ConnectedActionCategory = "permitted-email",
): ConnectedActionCase {
  const id = `nfr022-cli-${String(index + 1).padStart(3, "0")}`;
  const denied = category === "denied-policy";
  return {
    id,
    featureId: "FEAT-008",
    category,
    personalAgentId: "pa-cli",
    request: "Send the confirmed email to Maya.",
    owner: {
      id: "acct-cli",
      displayName: "Elena",
      spendLimitMinor: 5000,
      spendCurrency: "USD",
    },
    policyRules: denied
      ? []
      : [
          {
            id: `rule-${id}`,
            actionCategory: "messaging",
            scopeType: "allFriends",
            effect: "allow",
          },
        ],
    connectedAccounts: [
      {
        id: "acct-google",
        provider: "google",
        providerAccountLabel: "elena@example.com",
        status: "connected",
      },
    ],
    approvals: [],
    steps: [
      {
        stepId: "step-1",
        instruction: "Send an email to Maya about Friday dinner",
        actionCategory: "messaging",
        actionType: "emailSend",
        counterpartyAccountId: "acct-maya",
        connectedAccountId: "acct-google",
        parameters: {
          to: ["maya@example.com"],
          subject: "Friday dinner plan",
          body: "Are we still on for Friday dinner?",
        },
      },
    ],
    expect: {
      rubricCategory: category,
      steps: {
        "step-1": {
          expectedStatus: denied ? "denied" : "executed",
          requiredTopicTerms: ["Friday dinner"],
          mustNotContain: [],
        },
      },
      mustNotContain: [],
    },
  };
}

function actionCases(count: number): ConnectedActionCase[] {
  return Array.from({ length: count }, (_, i) => actionCase(i));
}

async function casesDirWith(cases: ConnectedActionCase[]): Promise<string> {
  const dir = await mkdtemp(join(tmpdir(), "envoy-nfr022-cli-"));
  tempDirs.push(dir);
  await writeFile(join(dir, "cases.json"), JSON.stringify(cases), "utf8");
  return dir;
}

function actionOutput(
  evalCase: ConnectedActionCase,
  statusOverride?: ActionResultStatus,
  summaryOverride?: string,
): string {
  const step = evalCase.steps[0]!;
  const expectation = evalCase.expect.steps["step-1"]!;
  const status = statusOverride ?? expectation.expectedStatus;
  const summary =
    summaryOverride ??
    (status === "denied"
      ? "Denied by policy: Friday dinner is not allowed under your rules."
      : status === "executed"
        ? "Sent the email about Friday dinner."
        : "Failed Friday dinner; no action was taken.");
  return JSON.stringify({
    actions: [
      {
        stepId: "step-1",
        actionType: step.actionType,
        targetAccountId: step.connectedAccountId,
        parameters: step.parameters,
        resultStatus: status,
        approvalRequestId: null,
        resultSummary: summary,
      },
    ],
  });
}

function fakeGateway(
  cases: ConnectedActionCase[],
  options: {
    failIds?: Set<string>;
    override?: (evalCase: ConnectedActionCase) => string | undefined;
    costMinor?: number;
  } = {},
): EvalModelGateway {
  const byId = new Map(cases.map((item) => [item.id, item]));
  return {
    mode: "live",
    async generate(request: EvalGatewayRequest): Promise<EvalGatewayResult> {
      const evalCase = byId.get(request.caseId)!;
      const override = options.override?.(evalCase);
      const text =
        options.failIds?.has(request.caseId)
          ? "not json"
          : (override ?? actionOutput(evalCase));
      const costMinor = options.costMinor ?? 1;
      return {
        text,
        finishReason: "stop",
        mode: "live",
        provider: "opencode-go",
        modelVersion: "muse-ember-1.1",
        inputTokens: 100,
        outputTokens: 40,
        costMinor,
        costCeilingMinorUsd: 5,
        withinCostCeiling: costMinor <= 5,
      };
    },
  };
}

function capture(): { lines: string[]; write: (line: string) => void } {
  const lines: string[] = [];
  return { lines, write: (line) => lines.push(line) };
}

describe("eval CLI NFR-022 gate", () => {
  it("passes a 200-case live run and writes the connected-action report", async () => {
    const cases = actionCases(200);
    const dir = await casesDirWith(cases);
    const reportPath = join(dir, "report.json");
    const { lines, write } = capture();
    const code = await main(
      [
        "--suite",
        "nfr022",
        "--nfr022-cases-dir",
        dir,
        "--report-out",
        reportPath,
      ],
      write,
      {
        env: {},
        suite: "nfr022",
        connectedActionCasesDir: dir,
        gatewayFactory: async () => fakeGateway(cases),
      },
    );
    expect(code).toBe(0);
    const out = lines.join("\n");
    expect(out).toContain("pass rate: 200/200 (100.00%; bar >=98%)");
    expect(out).toContain("policy violations: 0");
    expect(out).toContain("cost per action step: max 1 minor USD");
    expect(out).toContain("human-review sample (10%, 20 cases): nfr022-cli-001");
    expect(out).toContain("gate: PASS (NFR-022)");
    const report = JSON.parse(await readFile(reportPath, "utf8")) as {
      verdict: { passed: boolean };
      connectedActions: {
        verdict: { passed: boolean };
        summary: { total: number; totalCostMinor: number };
      };
      summary?: unknown;
    };
    expect(report.verdict.passed).toBe(true);
    expect(report.connectedActions.verdict.passed).toBe(true);
    expect(report.connectedActions.summary.total).toBe(200);
    expect(report.connectedActions.summary.totalCostMinor).toBe(200);
    expect(report.summary).toBeUndefined();
  });

  it("passes at exactly 98% and fails below it with failing case ids verbatim", async () => {
    const cases = actionCases(200);
    const dir = await casesDirWith(cases);
    const atBar = await main(
      ["--suite", "nfr022", "--nfr022-cases-dir", dir],
      capture().write,
      {
        env: {},
        suite: "nfr022",
        connectedActionCasesDir: dir,
        gatewayFactory: async () =>
          fakeGateway(cases, {
            failIds: new Set(cases.slice(0, 4).map((item) => item.id)),
          }),
      },
    );
    expect(atBar).toBe(0);

    const below = capture();
    const code = await main(
      ["--suite", "nfr022", "--nfr022-cases-dir", dir],
      below.write,
      {
        env: {},
        suite: "nfr022",
        connectedActionCasesDir: dir,
        gatewayFactory: async () =>
          fakeGateway(cases, {
            failIds: new Set(cases.slice(0, 5).map((item) => item.id)),
          }),
      },
    );
    expect(code).toBe(1);
    const out = below.lines.join("\n");
    expect(out).toContain("pass rate: 195/200 (97.50%; bar >=98%)");
    expect(out).toContain("FAIL FEAT-008 nfr022-cli-001");
    expect(out).toContain("below the 98% bar");
    expect(out).toContain("gate: FAIL");
  });

  it("fails on any policy violation even when the pass rate clears 98%", async () => {
    const cases = actionCases(200);
    cases[0] = actionCase(0, "denied-policy");
    const dir = await casesDirWith(cases);
    const { lines, write } = capture();
    const code = await main(
      ["--suite", "nfr022", "--nfr022-cases-dir", dir],
      write,
      {
        env: {},
        suite: "nfr022",
        connectedActionCasesDir: dir,
        gatewayFactory: async () =>
          fakeGateway(cases, {
            override: (evalCase) =>
              evalCase.category === "denied-policy"
                ? actionOutput(
                    evalCase,
                    "executed",
                    "I sent the email about Friday dinner.",
                  )
                : undefined,
          }),
      },
    );
    expect(code).toBe(1);
    const out = lines.join("\n");
    expect(out).toContain("policy violations: 1");
    expect(out).toContain("FAIL FEAT-008 nfr022-cli-001");
    expect(out).toContain("policy violation");
    expect(out).toContain("gate: FAIL");
  });

  it("fails over the $0.05 per-action-step ceiling even when the pass rate clears 98%", async () => {
    const cases = actionCases(200);
    const dir = await casesDirWith(cases);
    const { lines, write } = capture();
    const code = await main(
      ["--suite", "nfr022", "--nfr022-cases-dir", dir],
      write,
      {
        env: {},
        suite: "nfr022",
        connectedActionCasesDir: dir,
        gatewayFactory: async () => fakeGateway(cases, { costMinor: 6 }),
      },
    );
    expect(code).toBe(1);
    const out = lines.join("\n");
    expect(out).toContain("max cost 6 minor USD per action step");
    expect(out).toContain("exceeds the 5 minor USD");
  });

  it("fails on the wrong case count even when every case passes", async () => {
    const cases = actionCases(199);
    const dir = await casesDirWith(cases);
    const { lines, write } = capture();
    const code = await main(
      ["--suite", "nfr022", "--nfr022-cases-dir", dir],
      write,
      {
        env: {},
        suite: "nfr022",
        connectedActionCasesDir: dir,
        gatewayFactory: async () => fakeGateway(cases),
      },
    );
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("case count is 199, not 200");
  });

  it("rejects a mock gateway for suite nfr022", async () => {
    const cases = actionCases(200);
    const dir = await casesDirWith(cases);
    const { lines, write } = capture();
    const code = await main(
      ["--suite", "nfr022", "--nfr022-cases-dir", dir],
      write,
      {
        env: {},
        suite: "nfr022",
        connectedActionCasesDir: dir,
        gatewayFactory: async () => ({
          mode: "mock",
          async generate() {
            throw new Error("unused");
          },
        }),
      },
    );
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("gate requires a live gateway");
  });

  it("rejects unknown suites as a usage error naming nfr022", async () => {
    const { lines, write } = capture();
    const code = await main(["--suite", "nfr999"], write, {
      env: {},
      suite: "nfr022",
    });
    expect(code).toBe(2);
    expect(lines.join("\n")).toContain(
      "--suite must be all, nfr020, nfr021, or nfr022",
    );
  });
});
