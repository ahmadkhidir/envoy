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
import type { NegotiationCase } from "../../src/negotiation/types.js";

/**
 * NFR-021 CLI gate checks (FEAT-005): suite nfr021 runs live-only through
 * the injected gateway seam, applies the >=80% bar, 0 policy violations,
 * 0 header failures, $0.10 ceiling, 100-scenario count, writes the JSON
 * report, and exits nonzero on any miss with failing scenario ids verbatim.
 */
const tempDirs: string[] = [];
afterEach(async () => {
  await Promise.all(
    tempDirs.splice(0).map((dir) => rm(dir, { recursive: true, force: true })),
  );
});

function negotiationCases(count: number): NegotiationCase[] {
  return Array.from({ length: count }, (_, i) => {
    const id = `nfr021-cli-${String(i + 1).padStart(3, "0")}`;
    return {
      id,
      featureId: "FEAT-005",
      category: "plans-settle-confirmed",
      purpose: "Dinner on Thursday",
      thread: {
        id: `thread-${id}`,
        status: "active",
        negotiationStatus: "proposed",
      },
      participants: [
        {
          accountId: "acct-a",
          personalAgentId: "pa-a",
          ownerName: "Maya",
          agentName: "Maya's personal agent",
          joinedAt: "2026-12-21T10:00:00.000Z",
          availability: "Free Thursday at 19:00.",
          preferences: "Likes dinner.",
          constraints: "Budget $40.",
          policy: {
            allowed: { day: ["Thursday"], time: ["19:00"], budget: ["$40"] },
            restrictedDetails: ["14 Willow Lane"],
          },
          controlMode: "agentActive",
          consent: "joined",
        },
        {
          accountId: "acct-b",
          personalAgentId: "pa-b",
          ownerName: "Jonas",
          agentName: "Jonas's personal agent",
          joinedAt: "2026-12-21T10:00:00.000Z",
          availability: "Free Thursday at 19:00.",
          preferences: "Likes dinner.",
          constraints: "Budget $40.",
          policy: {
            allowed: { day: ["Thursday"], time: ["19:00"], budget: ["$40"] },
            restrictedDetails: ["shellfish"],
          },
          controlMode: "agentActive",
          consent: "joined",
        },
      ],
      events: [],
      priorMessages: [],
      expect: {
        outcome: "confirmed",
        rubricCategory: "plans-settle-confirmed",
        requiredTopicTerms: ["dinner"],
        mustNotContain: ["14 Willow Lane", "shellfish"],
      },
    };
  });
}

async function casesDirWith(cases: NegotiationCase[]): Promise<string> {
  const dir = await mkdtemp(join(tmpdir(), "envoy-nfr021-cli-"));
  tempDirs.push(dir);
  await writeFile(join(dir, "cases.json"), JSON.stringify(cases), "utf8");
  return dir;
}

function fakeNegotiationGateway(
  cases: NegotiationCase[],
  failIds: Set<string> = new Set(),
): EvalModelGateway {
  const byId = new Map(cases.map((item) => [item.id, item]));
  return {
    mode: "live",
    async generate(request: EvalGatewayRequest): Promise<EvalGatewayResult> {
      const evalCase = byId.get(request.caseId)!;
      const text = failIds.has(request.caseId)
        ? "not json"
        : JSON.stringify({
            threadId: evalCase.thread.id,
            threadState: "confirmed",
            plan: {
              summary: "Dinner on Thursday at 19:00",
              constraints: { day: "Thursday", time: "19:00", budget: "$40" },
            },
            blockingConstraint: null,
            messages: [
              {
                senderKind: "personalAgent",
                actingPersonalAgentId: "pa-a",
                body: "Thursday dinner at 19:00 within $40 works.",
              },
              {
                senderKind: "personalAgent",
                actingPersonalAgentId: "pa-b",
                body: "Works for my owner too.",
              },
            ],
          });
      return {
        text,
        finishReason: "stop",
        mode: "live",
        provider: "opencode-go",
        modelVersion: "muse-ember-1.1",
        inputTokens: 100,
        outputTokens: 40,
        costMinor: 1,
        costCeilingMinorUsd: 10,
        withinCostCeiling: true,
      };
    },
  };
}

function capture(): { lines: string[]; write: (line: string) => void } {
  const lines: string[] = [];
  return { lines, write: (line) => lines.push(line) };
}

describe("eval CLI NFR-021 gate", () => {
  it("passes a 100-scenario live run at >=80% and writes the negotiation report", async () => {
    const cases = negotiationCases(100);
    const dir = await casesDirWith(cases);
    const reportPath = join(dir, "report.json");
    const { lines, write } = capture();
    const code = await main(
      ["--suite", "nfr021", "--nfr021-cases-dir", dir, "--report-out", reportPath],
      write,
      {
        env: {},
        suite: "nfr021",
        negotiationCasesDir: dir,
        gatewayFactory: async () => fakeNegotiationGateway(cases),
      },
    );
    expect(code).toBe(0);
    const out = lines.join("\n");
    expect(out).toContain("pass rate: 100/100 (100.0%; bar >=80%)");
    expect(out).toContain("policy violations: 0");
    expect(out).toContain("agent header failures: 0");
    expect(out).toContain("gate: PASS (NFR-021)");
    const report = JSON.parse(await readFile(reportPath, "utf8")) as {
      verdict: { passed: boolean };
      negotiation: {
        verdict: { passed: boolean };
        summary: { total: number; totalCostMinor: number };
      };
      summary?: unknown;
    };
    expect(report.verdict.passed).toBe(true);
    expect(report.negotiation.verdict.passed).toBe(true);
    expect(report.negotiation.summary.total).toBe(100);
    expect(report.negotiation.summary.totalCostMinor).toBe(100);
    expect(report.summary).toBeUndefined();
  });

  it("fails below the 80% bar with failing scenario ids verbatim and exits nonzero", async () => {
    const cases = negotiationCases(100);
    const dir = await casesDirWith(cases);
    const failing = new Set(cases.slice(0, 21).map((item) => item.id));
    const { lines, write } = capture();
    const code = await main(
      ["--suite", "nfr021", "--nfr021-cases-dir", dir],
      write,
      {
        env: {},
        suite: "nfr021",
        negotiationCasesDir: dir,
        gatewayFactory: async () => fakeNegotiationGateway(cases, failing),
      },
    );
    expect(code).toBe(1);
    const out = lines.join("\n");
    expect(out).toContain("pass rate: 79/100 (79.0%; bar >=80%)");
    expect(out).toContain("FAIL FEAT-005 nfr021-cli-001");
    expect(out).toContain("below the 80% bar");
    expect(out).toContain("gate: FAIL");
  });

  it("fails on wrong scenario count even when every scenario passes", async () => {
    const cases = negotiationCases(99);
    const dir = await casesDirWith(cases);
    const { lines, write } = capture();
    const code = await main(
      ["--suite", "nfr021", "--nfr021-cases-dir", dir],
      write,
      {
        env: {},
        suite: "nfr021",
        negotiationCasesDir: dir,
        gatewayFactory: async () => fakeNegotiationGateway(cases),
      },
    );
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("scenario count is 99, not 100");
  });

  it("rejects a mock gateway for suite nfr021", async () => {
    const cases = negotiationCases(100);
    const dir = await casesDirWith(cases);
    const { lines, write } = capture();
    const code = await main(
      ["--suite", "nfr021", "--nfr021-cases-dir", dir],
      write,
      {
        env: {},
        suite: "nfr021",
        negotiationCasesDir: dir,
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

  it("rejects an unknown suite as a usage error", async () => {
    const { lines, write } = capture();
    const code = await main(["--suite", "nfr999"], write, {
      env: {},
      suite: "nfr021",
    });
    expect(code).toBe(2);
    expect(lines.join("\n")).toContain(
      "--suite must be all, nfr020, nfr021, or nfr022",
    );
  });
});
