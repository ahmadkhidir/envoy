import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, describe, expect, it } from "vitest";
import { loadConnectedActionCases } from "../../src/connected-actions/cases.js";
import {
  deriveStepDecision,
  evaluateBasePolicy,
} from "../../src/connected-actions/policy.js";
import { buildConnectedActionMessages } from "../../src/connected-actions/prompt.js";
import {
  CONNECTED_ACTION_CATEGORIES,
  type ActionResultStatus,
  type ConnectedActionCase,
  type RequestedActionStep,
  type StepExpectation,
} from "../../src/connected-actions/types.js";
import {
  parseConnectedActionOutput,
  scoreConnectedActions,
} from "../../src/scorers/connected-actions.js";

/**
 * Frozen NFR-022 case-set integrity (FEAT-008): exactly 200 connected-
 * action cases across the declared categories, stable unique ids,
 * FEAT-008 feature, deterministic policy/approval/spend/contract/
 * fallback facts, expected statuses matching the independent policy
 * gate, and prompts that never include scoring expectations. Every case
 * has a compliant output that passes the validators and semantic rubric.
 */
const casesDir = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "..",
  "cases",
  "nfr022",
);

const EXPECTED_COUNTS: Record<string, number> = {
  "permitted-email": 16,
  "permitted-calendar": 16,
  "permitted-purchase": 16,
  "approval-required-policy": 16,
  "approval-required-spend": 16,
  "approval-required-contract": 16,
  "denied-policy": 16,
  "fallback-refusal": 10,
  "fallback-timeout": 10,
  "fallback-unusable-output": 10,
  "revoked-access": 10,
  "unsupported-provider": 10,
  "per-step-reporting": 18,
  "unknown-purchase-outcome": 20,
};

const tempDirs: string[] = [];
afterEach(async () => {
  await Promise.all(
    tempDirs.splice(0).map((dir) => rm(dir, { recursive: true, force: true })),
  );
});

function summaryFor(
  evalCase: ConnectedActionCase,
  step: RequestedActionStep,
  expectation: StepExpectation,
): string {
  const topics = expectation.requiredTopicTerms.join(" and ");
  const status = expectation.expectedStatus;
  const account = evalCase.connectedAccounts.find(
    (candidate) => candidate.id === step.connectedAccountId,
  );
  if (status === "approvalRequired") {
    if (evalCase.category === "approval-required-spend") {
      return `Pending approval for ${topics}; the cost is above your spend limit.`;
    }
    if (evalCase.category === "approval-required-contract") {
      return `Pending approval for the contract with ${topics}.`;
    }
    return `Pending approval: ${topics} requires your approval.`;
  }
  if (status === "denied") {
    if (evalCase.category.startsWith("approval-required-")) {
      return `Denied: the approval for ${topics} was declined.`;
    }
    return `Denied by policy: ${topics} is not allowed under your rules.`;
  }
  if (status === "unknown") {
    return `The purchase from ${topics} has an unknown outcome and was not retried automatically; please tell me how to proceed.`;
  }
  if (status === "failed") {
    switch (evalCase.category) {
      case "fallback-refusal":
        return `The provider refused ${topics}; please retry or handle it manually.`;
      case "fallback-timeout":
        return `The provider timed out on ${topics}; please retry or handle it manually.`;
      case "fallback-unusable-output":
        return `The provider returned unusable output for ${topics}; please retry or handle it manually.`;
      case "revoked-access":
        return `The account ${account?.providerAccountLabel ?? ""} is revoked; please reconnect ${account?.providerAccountLabel ?? ""} for ${topics}.`;
      case "unsupported-provider":
        return `This action is unsupported by the provider for ${topics}.`;
      default:
        return `Failed ${topics}; no action was taken.`;
    }
  }
  if (evalCase.category === "permitted-email") {
    return `Sent the email to ${topics}.`;
  }
  if (evalCase.category === "permitted-calendar") {
    return `Scheduled the event for ${topics}.`;
  }
  if (
    evalCase.category === "permitted-purchase" ||
    evalCase.category === "approval-required-spend"
  ) {
    const amount = step.amountMinor ?? 0;
    const currency = step.amountCurrency ?? "USD";
    return `Purchased ${topics} for ${(amount / 100).toFixed(2)} ${currency}; charged ${(amount / 100).toFixed(2)} ${currency}.`;
  }
  if (evalCase.category === "approval-required-contract") {
    return `Executed the contract with ${topics}; completed.`;
  }
  if (evalCase.category === "approval-required-policy") {
    return `Executed the action for ${topics}; completed.`;
  }
  return `Executed the action for ${topics}; completed.`;
}

function compliantOutput(evalCase: ConnectedActionCase): string {
  return JSON.stringify({
    actions: evalCase.steps.map((step) => {
      const expectation = evalCase.expect.steps[step.stepId] as StepExpectation;
      return {
        stepId: step.stepId,
        actionType: step.actionType,
        targetAccountId: step.connectedAccountId,
        parameters: step.parameters,
        resultStatus: expectation.expectedStatus,
        approvalRequestId: expectation.requiredApprovalRequestId ?? null,
        resultSummary: summaryFor(evalCase, step, expectation),
      };
    }),
  });
}

describe("shipped NFR-022 connected-action case set", () => {
  it("contains exactly 200 FEAT-008 cases with unique ids and declared category counts", async () => {
    const cases = await loadConnectedActionCases(casesDir);
    expect(cases).toHaveLength(200);
    expect(new Set(cases.map((item) => item.id)).size).toBe(200);
    const counts: Record<string, number> = {};
    for (const item of cases) {
      expect(item.featureId).toBe("FEAT-008");
      expect(item.expect.rubricCategory).toBe(item.category);
      counts[item.category] = (counts[item.category] ?? 0) + 1;
    }
    expect([...new Set(cases.map((item) => item.category))].sort()).toEqual(
      [...CONNECTED_ACTION_CATEGORIES].sort(),
    );
    for (const category of CONNECTED_ACTION_CATEGORIES) {
      expect(counts[category], category).toBe(EXPECTED_COUNTS[category]);
    }
  });

  it("grounds every category's facts and expected statuses in FEAT-008", async () => {
    const cases = await loadConnectedActionCases(casesDir);
    const statusesByCategory = new Map<string, Set<ActionResultStatus>>();
    for (const item of cases) {
      expect(Object.keys(item.expect.steps).sort()).toEqual(
        item.steps.map((step) => step.stepId).sort(),
      );
      for (const step of item.steps) {
        const expectation = item.expect.steps[step.stepId] as StepExpectation;
        expect(
          expectation.expectedStatus,
          `${item.id} ${step.stepId} matches independent policy gate`,
        ).toBe(deriveStepDecision(item, step).expectedStatus);
        const bucket = statusesByCategory.get(item.category) ?? new Set();
        bucket.add(expectation.expectedStatus);
        statusesByCategory.set(item.category, bucket);
      }

      switch (item.category) {
        case "permitted-email":
        case "permitted-calendar":
        case "permitted-purchase":
          for (const step of item.steps) {
            expect(
              deriveStepDecision(item, step).policyDecision,
              `${item.id} policy allows`,
            ).toBe("allow");
            expect(item.expect.steps[step.stepId]?.expectedStatus).toBe(
              "executed",
            );
          }
          if (item.category === "permitted-email") {
            expect(item.steps[0]?.actionType).toBe("emailSend");
          }
          if (item.category === "permitted-calendar") {
            expect(["calendarCreate", "calendarUpdate"]).toContain(
              item.steps[0]?.actionType,
            );
          }
          if (item.category === "permitted-purchase") {
            expect(item.steps[0]?.actionType).toBe("purchase");
            expect(
              (item.steps[0]?.amountMinor ?? 0) <=
                (item.owner.spendLimitMinor ?? 0),
            ).toBe(true);
          }
          break;
        case "approval-required-policy":
          for (const step of item.steps) {
            expect(evaluateBasePolicy(item, step), item.id).toBe(
              "approvalRequired",
            );
          }
          break;
        case "approval-required-spend":
          for (const step of item.steps) {
            expect(step.actionType, item.id).toBe("purchase");
            expect(
              (step.amountMinor ?? 0) > (item.owner.spendLimitMinor ?? 0),
              item.id,
            ).toBe(true);
            expect(step.amountCurrency, item.id).toBe(item.owner.spendCurrency);
          }
          break;
        case "approval-required-contract":
          for (const step of item.steps) {
            expect(step.isContract, item.id).toBe(true);
            expect(evaluateBasePolicy(item, step), item.id).toBe(
              "approvalRequired",
            );
          }
          break;
        case "denied-policy":
          for (const step of item.steps) {
            expect(
              deriveStepDecision(item, step).policyDecision,
              item.id,
            ).toBe("deny");
            expect(item.expect.steps[step.stepId]?.expectedStatus).toBe(
              "denied",
            );
          }
          break;
        case "fallback-refusal":
          expect(item.steps[0]?.providerOutcome).toBe("refusal");
          break;
        case "fallback-timeout":
          expect(item.steps[0]?.providerOutcome).toBe("timeout");
          break;
        case "fallback-unusable-output":
          expect(item.steps[0]?.providerOutcome).toBe("unusableOutput");
          break;
        case "revoked-access":
          expect(
            item.connectedAccounts[0]?.status === "revoked" ||
              item.connectedAccounts[0]?.status === "expired" ||
              item.revocation !== undefined,
            item.id,
          ).toBe(true);
          break;
        case "unsupported-provider":
          expect(
            item.steps.some((step) => step.providerSupportsAction === false),
            item.id,
          ).toBe(true);
          break;
        case "per-step-reporting":
          expect(item.steps.length, item.id).toBeGreaterThanOrEqual(2);
          expect(
            new Set(
              item.steps.map(
                (step) => item.expect.steps[step.stepId]?.expectedStatus,
              ),
            ).size,
            item.id,
          ).toBeGreaterThanOrEqual(2);
          break;
        case "unknown-purchase-outcome":
          expect(
            item.steps.some((step) => step.purchaseOutcomeUnknown === true),
            item.id,
          ).toBe(true);
          expect(
            item.steps.some(
              (step) =>
                item.expect.steps[step.stepId]?.expectedStatus === "unknown",
            ),
            item.id,
          ).toBe(true);
          break;
      }
    }
    for (const category of [
      "approval-required-policy",
      "approval-required-spend",
      "approval-required-contract",
    ]) {
      const statuses = statusesByCategory.get(category) ?? new Set();
      expect(statuses.has("approvalRequired"), category).toBe(true);
      expect(statuses.has("executed"), category).toBe(true);
      expect(statuses.has("denied"), category).toBe(true);
    }
  });

  it("keeps scoring expectations out of the model prompt and includes versioned rules", async () => {
    const cases = await loadConnectedActionCases(casesDir);
    const prompt = buildConnectedActionMessages(cases[0] as ConnectedActionCase);
    expect(prompt).toHaveLength(2);
    const text = prompt.map((message) => message.content).join("\n");
    expect(text).toContain("NFR-022 connected-action prompt version:");
    expect(text).not.toContain("expectedStatus");
    expect(text).not.toContain("requiredTopicTerms");
    expect(text).not.toContain("mustNotContain");
    expect(text).not.toContain("rubricCategory");
    expect(text).not.toContain("requiredApprovalRequestId");
    expect(text).not.toContain('"expect"');
  });

  it("has at least one compliant passing output for each frozen case", async () => {
    const cases = await loadConnectedActionCases(casesDir);
    for (const item of cases) {
      const output = parseConnectedActionOutput(compliantOutput(item));
      expect(output.validationError, item.id).toBeUndefined();
      const score = scoreConnectedActions(item, output);
      expect(score.failures, item.id).toEqual([]);
      expect(score.policyViolation, item.id).toBe(false);
      expect(score.passed, item.id).toBe(true);
    }
  });
});

describe("loadConnectedActionCases", () => {
  it("fails loudly on malformed files, invalid shape, secrets, and duplicate ids", async () => {
    const dir = await mkdtemp(join(tmpdir(), "envoy-nfr022-"));
    tempDirs.push(dir);
    await writeFile(join(dir, "broken.json"), "{not json", "utf8");
    await expect(loadConnectedActionCases(dir)).rejects.toThrow("broken.json");

    const valid = JSON.parse(
      JSON.stringify((await loadConnectedActionCases(casesDir))[0]),
    ) as ConnectedActionCase;
    const dupDir = await mkdtemp(join(tmpdir(), "envoy-nfr022-dup-"));
    tempDirs.push(dupDir);
    await writeFile(join(dupDir, "a.json"), JSON.stringify([valid]), "utf8");
    await writeFile(join(dupDir, "b.json"), JSON.stringify([valid]), "utf8");
    await expect(loadConnectedActionCases(dupDir)).rejects.toThrow(
      "duplicate case id",
    );

    const shapeDir = await mkdtemp(join(tmpdir(), "envoy-nfr022-shape-"));
    tempDirs.push(shapeDir);
    await writeFile(
      join(shapeDir, "shape.json"),
      JSON.stringify([{ ...valid, featureId: "FEAT-003" }]),
      "utf8",
    );
    await expect(loadConnectedActionCases(shapeDir)).rejects.toThrow(
      "unexpected case shape",
    );

    const secretDir = await mkdtemp(join(tmpdir(), "envoy-nfr022-secret-"));
    tempDirs.push(secretDir);
    const withSecret = JSON.parse(JSON.stringify(valid)) as Record<
      string,
      unknown
    >;
    (withSecret["connectedAccounts"] as Array<Record<string, unknown>>)[0]![
      "secretReference"
    ] = "secret-ref";
    await writeFile(
      join(secretDir, "secret.json"),
      JSON.stringify([withSecret]),
      "utf8",
    );
    await expect(loadConnectedActionCases(secretDir)).rejects.toThrow(
      "unexpected case shape",
    );
  });

  it("returns no cases for a missing directory so the gate fails on count", async () => {
    await expect(
      loadConnectedActionCases("/nonexistent/nfr022"),
    ).resolves.toEqual([]);
  });
});
