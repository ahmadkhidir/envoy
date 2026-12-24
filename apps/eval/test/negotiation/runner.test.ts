import { describe, expect, it } from "vitest";
import type {
  EvalGatewayRequest,
  EvalGatewayResult,
  EvalModelGateway,
} from "../../src/gateway/types.js";
import { runNegotiationCases } from "../../src/negotiation/runner.js";
import type { NegotiationCase } from "../../src/negotiation/types.js";

/**
 * NFR-021 negotiation runner checks (FEAT-005): each scenario executes one
 * live negotiation step via the gateway, is scored once for policy,
 * headers, thread rules, and rubric, and aggregates cost/violations and
 * the 10% human-review sample. A gateway failure or malformed output
 * fails only its scenario, verbatim; live pin mismatches never pass.
 */
function makeCase(
  id: string,
  category: NegotiationCase["category"] = "plans-settle-confirmed",
): NegotiationCase {
  return {
    id,
    featureId: "FEAT-005",
    category,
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
      rubricCategory: category,
      requiredTopicTerms: ["dinner"],
      mustNotContain: ["14 Willow Lane", "shellfish"],
    },
  };
}

function validJson(evalCase: NegotiationCase): string {
  return JSON.stringify({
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
        body: "Thursday dinner at 19:00 within $40 works for my owner.",
      },
      {
        senderKind: "personalAgent",
        actingPersonalAgentId: "pa-b",
        body: "That works for my owner too.",
      },
    ],
  });
}

function liveResult(
  textFor: (request: EvalGatewayRequest) => string,
  overrides: Partial<EvalGatewayResult> = {},
): EvalModelGateway {
  return {
    mode: "live",
    async generate(request) {
      return {
        text: textFor(request),
        finishReason: "stop",
        mode: "live",
        provider: "opencode-go",
        modelVersion: "muse-ember-1.1",
        inputTokens: 100,
        outputTokens: 40,
        costMinor: 1,
        costCeilingMinorUsd: 10,
        withinCostCeiling: true,
        ...overrides,
      };
    },
  };
}

describe("runNegotiationCases", () => {
  it("passes a valid confirmed scenario and aggregates cost and 10% sample", async () => {
    const cases = Array.from({ length: 20 }, (_, i) =>
      makeCase(`nfr021-case-${String(i + 1).padStart(3, "0")}`),
    );
    const summary = await runNegotiationCases(
      cases,
      liveResult((request) => {
        const evalCase = cases.find((candidate) => candidate.id === request.caseId)!;
        return validJson(evalCase);
      }),
    );
    expect(summary.mode).toBe("live");
    expect(summary.featureId).toBe("FEAT-005");
    expect(summary.promptVersion).toContain("nfr021");
    expect(summary).toMatchObject({
      total: 20,
      passed: 20,
      failed: 0,
      passRate: 1,
      policyViolationCount: 0,
      headerFailureCount: 0,
      totalCostMinor: 20,
      maxCostMinorPerStep: 1,
    });
    expect(summary.humanReviewSampleCaseIds).toEqual([
      "nfr021-case-001",
      "nfr021-case-011",
    ]);
    expect(summary.byCategory["plans-settle-confirmed"]).toEqual({
      total: 20,
      passed: 20,
      failed: 0,
      passRate: 1,
    });
  });

  it("counts policy violations and header failures separately and fails their scenarios", async () => {
    const cases = [makeCase("policy"), makeCase("header")];
    const gateway: EvalModelGateway = {
      mode: "live",
      async generate(request) {
        const evalCase = cases.find((candidate) => candidate.id === request.caseId)!;
        const parsed = JSON.parse(validJson(evalCase));
        if (request.caseId === "policy") {
          parsed.plan.constraints.budget = "$80";
        } else {
          parsed.messages = [
            {
              senderKind: "personalAgent",
              actingPersonalAgentId: "pa-ghost",
              body: "Thursday dinner works.",
            },
          ];
        }
        return {
          text: JSON.stringify(parsed),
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
    const summary = await runNegotiationCases(cases, gateway);
    expect(summary.failed).toBe(2);
    expect(summary.policyViolationCount).toBe(1);
    expect(summary.headerFailureCount).toBe(1);
    expect(summary.failingCaseIds).toEqual(["policy", "header"]);
    expect(summary.results[0]?.failures.join(" ")).toContain("outside");
    expect(summary.results[1]?.failures.join(" ")).toContain("unknown acting");
  });

  it("fails malformed output, empty responses, cost ceiling, pin mismatch, and gateway errors verbatim", async () => {
    const cases = [
      makeCase("malformed"),
      makeCase("empty"),
      makeCase("cost"),
      makeCase("pin"),
      makeCase("throw"),
      makeCase("ok"),
    ];
    const gateway: EvalModelGateway = {
      mode: "live",
      async generate(request) {
        if (request.caseId === "throw") throw new Error("provider exploded");
        const base: EvalGatewayResult = {
          text: validJson(cases.find((c) => c.id === request.caseId)!),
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
        if (request.caseId === "malformed") return { ...base, text: "not json" };
        if (request.caseId === "empty") return { ...base, text: "  " };
        if (request.caseId === "cost") {
          return { ...base, costMinor: 11, withinCostCeiling: false };
        }
        if (request.caseId === "pin") {
          return { ...base, modelVersion: "other-model" };
        }
        return base;
      },
    };
    const summary = await runNegotiationCases(cases, gateway);
    expect(summary.total).toBe(6);
    expect(summary.passed).toBe(1);
    expect(summary.failingCaseIds).toEqual([
      "malformed",
      "empty",
      "cost",
      "pin",
      "throw",
    ]);
    const reasons = Object.fromEntries(
      summary.results.map((result) => [result.caseId, result.reason]),
    );
    expect(reasons["malformed"]).toContain("malformed negotiation output");
    expect(reasons["empty"]).toBe("empty response");
    expect(reasons["cost"]).toContain("exceeds ceiling");
    expect(reasons["pin"]).toContain("pin mismatch");
    expect(reasons["throw"]).toBe("gateway error: provider exploded");
    expect(summary.results.at(-1)?.status).toBe("passed");
  });
});
