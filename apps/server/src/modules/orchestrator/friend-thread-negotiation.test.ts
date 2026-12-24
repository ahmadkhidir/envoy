import { describe, expect, it } from "vitest";
import { parseFriendThreadNegotiationOutput } from "./friend-thread-negotiation.js";

/**
 * FEAT-005 structured negotiation output validation: accepted shapes
 * and the unusable/unknown cases that must never confirm a plan.
 */
describe("parseFriendThreadNegotiationOutput", () => {
  it("accepts the documented structured output and fenced JSON", () => {
    const parsed = parseFriendThreadNegotiationOutput(
      '```json\n{"negotiationStatus":"confirmed","messages":["Saturday works"],"actionCategory":"scheduling","actionType":"calendar","actionSummary":"Dinner Saturday"}\n```',
    );
    expect(parsed).toEqual({
      state: "confirmed",
      messages: ["Saturday works"],
      actionCategory: "scheduling",
      actionType: "calendar",
      actionSummary: "Dinner Saturday",
      conflict: false,
    });
  });

  it("accepts field aliases and needs-approval spellings with a blocking constraint and amount", () => {
    const parsed = parseFriendThreadNegotiationOutput(
      JSON.stringify({
        state: "needs_owner_approval",
        body: "This costs more than the limit.",
        category: "purchases",
        type: "purchase",
        amount_minor: 2500,
        amount_currency: "usd",
        blocking_constraint: "Spend limit exceeded",
        approval_account_ids: ["acct-1"],
        conflict: false,
      }),
    );
    expect(parsed).toMatchObject({
      state: "needsApproval",
      messages: ["This costs more than the limit."],
      actionCategory: "purchases",
      actionType: "purchase",
      amountMinor: 2500,
      amountCurrency: "USD",
      blockingConstraint: "Spend limit exceeded",
      approvalAccountIds: ["acct-1"],
    });
  });

  it("rejects unusable or unpermitted output instead of ever confirming it", () => {
    expect(parseFriendThreadNegotiationOutput("Saturday works for me.")).toBeNull();
    expect(
      parseFriendThreadNegotiationOutput('{"negotiationStatus":"unknown"}'),
    ).toBeNull();
    expect(
      parseFriendThreadNegotiationOutput(
        '{"negotiationStatus":"confirmed","actionCategory":"teleportation"}',
      ),
    ).toBeNull();
    expect(
      parseFriendThreadNegotiationOutput(
        '{"negotiationStatus":"confirmed","amountMinor":100}',
      ),
    ).toBeNull();
    expect(
      parseFriendThreadNegotiationOutput(
        `{"negotiationStatus":"confirmed","messages":["${"x".repeat(10001)}"]}`,
      ),
    ).toBeNull();
    expect(parseFriendThreadNegotiationOutput("")).toBeNull();
  });
});
