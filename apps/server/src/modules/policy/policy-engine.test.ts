import { describe, expect, it } from "vitest";
import type { PolicyRuleRecord } from "../core/repository.js";
import {
  classifySessionIntent,
  evaluatePolicy,
  parseSessionAmount,
} from "./policy-engine.js";

/**
 * Policy and Approval Engine decisions (FEAT-006/FEAT-007, NFR-016):
 * deny-by-default, narrower-scope-wins with fail-safe ties, and the
 * spend-limit / contract approval gates overriding an allow.
 */

function rule(
  partial: Partial<PolicyRuleRecord> & Pick<PolicyRuleRecord, "effect">,
): PolicyRuleRecord {
  const base: PolicyRuleRecord = {
    id: "rule-1",
    accountId: "acct-1",
    personalAgentId: "agent-1",
    actionCategory: "messaging",
    scopeType: "allFriends",
    scopeAccountId: null,
    scopeFriendGroupId: null,
    effect: "allow",
    createdAt: new Date(),
    updatedAt: new Date(),
  };
  return { ...base, ...partial };
}

describe("evaluatePolicy", () => {
  it("denies by default when no rule permits the category", () => {
    expect(
      evaluatePolicy([], { actionCategory: "messaging" }),
    ).toEqual({ decision: "deny", reason: "no-permission" });
    expect(
      evaluatePolicy([rule({ effect: "allow", actionCategory: "scheduling" })], {
        actionCategory: "messaging",
      }).decision,
    ).toBe("deny");
  });

  it("narrower scope wins: friend deny beats allFriends allow", () => {
    const rules = [
      rule({ id: "wide", effect: "allow" }),
      rule({
        id: "narrow",
        effect: "deny",
        scopeType: "friend",
        scopeAccountId: "friend-1",
      }),
    ];
    expect(
      evaluatePolicy(rules, {
        actionCategory: "messaging",
        counterpartyAccountId: "friend-1",
        counterpartyGroupIds: [],
      }),
    ).toMatchObject({ decision: "deny", reason: "denied-by-rule", ruleId: "narrow" });
    // A different friend only matches the wide rule.
    expect(
      evaluatePolicy(rules, {
        actionCategory: "messaging",
        counterpartyAccountId: "friend-2",
        counterpartyGroupIds: [],
      }).decision,
    ).toBe("allow");
  });

  it("friend-group scope matches through the counterparty's groups, friend scope wins over it", () => {
    const rules = [
      rule({ id: "grp", effect: "allow", scopeType: "friendGroup", scopeFriendGroupId: "g1" }),
      rule({
        id: "friend",
        effect: "approvalRequired",
        scopeType: "friend",
        scopeAccountId: "friend-1",
      }),
    ];
    expect(
      evaluatePolicy(rules, {
        actionCategory: "messaging",
        counterpartyAccountId: "friend-1",
        counterpartyGroupIds: ["g1"],
      }),
    ).toMatchObject({ decision: "approvalRequired", ruleId: "friend" });
    expect(
      evaluatePolicy(rules, {
        actionCategory: "messaging",
        counterpartyAccountId: "friend-2",
        counterpartyGroupIds: ["g1"],
      }).decision,
    ).toBe("allow");
  });

  it("ties at the same specificity fail safe toward deny", () => {
    const rules = [rule({ id: "a", effect: "allow" }), rule({ id: "b", effect: "deny" })];
    expect(evaluatePolicy(rules, { actionCategory: "messaging" }).decision).toBe("deny");
    const approvalTie = [
      rule({ id: "a", effect: "allow" }),
      rule({ id: "b", effect: "approvalRequired" }),
    ];
    expect(evaluatePolicy(approvalTie, { actionCategory: "messaging" }).decision).toBe(
      "approvalRequired",
    );
  });

  it("spend limit and contract turn an allow into approval-required (FEAT-007)", () => {
    const rules = [rule({ effect: "allow", actionCategory: "purchases" })];
    expect(
      evaluatePolicy(rules, {
        actionCategory: "purchases",
        amountMinor: 50_000,
        amountCurrency: "USD",
        spendLimitMinor: 1_000,
        spendCurrency: "USD",
      }),
    ).toEqual({ decision: "approvalRequired", reason: "spend-limit" });
    expect(
      evaluatePolicy(rules, {
        actionCategory: "purchases",
        amountMinor: 500,
        amountCurrency: "USD",
        spendLimitMinor: 1_000,
        spendCurrency: "USD",
      }).decision,
    ).toBe("allow");
    expect(
      evaluatePolicy(rules, { actionCategory: "purchases", isContract: true }),
    ).toEqual({ decision: "approvalRequired", reason: "contract" });
  });
});

describe("classifySessionIntent / parseSessionAmount", () => {
  it("classifies explicit action language and leaves plain questions ungated", () => {
    expect(classifySessionIntent("buy a train ticket please")?.actionCategory).toBe("purchases");
    expect(classifySessionIntent("schedule a meeting with Jonas")?.actionCategory).toBe("scheduling");
    expect(classifySessionIntent("message Jonas about the flights")?.actionCategory).toBe("messaging");
    expect(classifySessionIntent("share my details with Jonas")?.actionCategory).toBe("dataSharing");
    expect(classifySessionIntent("sign the contract with the venue")?.actionType).toBe("contract");
    expect(classifySessionIntent("what is my favourite drink?")).toBeNull();
    expect(classifySessionIntent("tell me about confirmed memory")).toBeNull();
  });

  it("parses explicit amounts to minor units", () => {
    expect(parseSessionAmount("buy a bike for $500")).toEqual({
      amountMinor: 50_000,
      amountCurrency: "USD",
    });
    expect(parseSessionAmount("spend 20 euros on lunch")).toEqual({
      amountMinor: 2_000,
      amountCurrency: "EUR",
    });
    expect(parseSessionAmount("no amount here")).toBeNull();
  });
});
