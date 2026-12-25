import type {
  ActionCategory,
  ApprovalActionType,
  ApprovalReason,
  PolicyEffect,
  PolicyRuleRecord,
} from "../core/repository.js";

/**
 * Policy and Approval Engine decision logic (FEAT-006/FEAT-007,
 * NFR-016): the single permission-decision surface. Pure functions over
 * the owner's stored rules — no store access here, so the orchestrator
 * and future tool steps share exactly one evaluation.
 *
 * Rules: a missing permission is a deny (deny-by-default); when rules
 * conflict the narrower scope wins (friend > friendGroup > allFriends);
 * ties at the same specificity fail safe (deny > approvalRequired >
 * allow). Purchases above the owner-set spend limit and contracts
 * return approval-required regardless of an allow rule — only a
 * recorded owner approval releases them (FEAT-007).
 */

export type PolicyDecisionKind = "allow" | "deny" | "approvalRequired";

export type PolicyDecisionReason =
  | "allowed"
  | "denied-by-rule"
  | "no-permission"
  | "approval-required-by-rule"
  | "spend-limit"
  | "contract";

export interface PolicyDecision {
  decision: PolicyDecisionKind;
  reason: PolicyDecisionReason;
  ruleId?: string;
}

export interface PolicyEvaluationInput {
  actionCategory: ActionCategory;
  /** Resolved counterparty account, when the request names one. */
  counterpartyAccountId?: string | null;
  /** Owner friend-group ids that contain the counterparty. */
  counterpartyGroupIds?: readonly string[];
  /** Parsed amount for purchase-like actions, when present. */
  amountMinor?: number | null;
  amountCurrency?: string | null;
  spendLimitMinor?: number | null;
  spendCurrency?: string | null;
  isContract?: boolean;
}

const SPECIFICITY: Record<PolicyRuleRecord["scopeType"], number> = {
  friend: 3,
  friendGroup: 2,
  allFriends: 1,
};

const FAIL_SAFE_ORDER: Record<PolicyEffect, number> = {
  deny: 3,
  approvalRequired: 2,
  allow: 1,
};

function ruleMatches(
  rule: PolicyRuleRecord,
  input: PolicyEvaluationInput,
): boolean {
  if (rule.actionCategory !== input.actionCategory) return false;
  if (rule.scopeType === "allFriends") return true;
  if (rule.scopeType === "friend") {
    return (
      input.counterpartyAccountId != null &&
      rule.scopeAccountId === input.counterpartyAccountId
    );
  }
  return (
    rule.scopeFriendGroupId !== null &&
    (input.counterpartyGroupIds ?? []).includes(rule.scopeFriendGroupId)
  );
}

export function evaluatePolicy(
  rules: readonly PolicyRuleRecord[],
  input: PolicyEvaluationInput,
): PolicyDecision {
  const matching = rules.filter((rule) => ruleMatches(rule, input));
  let decision: PolicyDecision;
  if (matching.length === 0) {
    decision = { decision: "deny", reason: "no-permission" };
  } else {
    const bestSpecificity = Math.max(
      ...matching.map((rule) => SPECIFICITY[rule.scopeType]),
    );
    const contenders = matching.filter(
      (rule) => SPECIFICITY[rule.scopeType] === bestSpecificity,
    );
    contenders.sort(
      (a, b) => FAIL_SAFE_ORDER[b.effect] - FAIL_SAFE_ORDER[a.effect],
    );
    const winner = contenders[0] as PolicyRuleRecord;
    if (winner.effect === "allow") {
      decision = { decision: "allow", reason: "allowed", ruleId: winner.id };
    } else if (winner.effect === "deny") {
      decision = {
        decision: "deny",
        reason: "denied-by-rule",
        ruleId: winner.id,
      };
    } else {
      decision = {
        decision: "approvalRequired",
        reason: "approval-required-by-rule",
        ruleId: winner.id,
      };
    }
  }

  // FEAT-007 gates override an allow: contracts always, and purchases
  // above the owner-set spend limit in the limit's currency.
  if (decision.decision === "allow" && input.isContract) {
    return { decision: "approvalRequired", reason: "contract" };
  }
  if (
    decision.decision === "allow" &&
    input.amountMinor != null &&
    input.spendLimitMinor != null &&
    input.amountCurrency != null &&
    input.amountCurrency === input.spendCurrency &&
    input.amountMinor > input.spendLimitMinor
  ) {
    return { decision: "approvalRequired", reason: "spend-limit" };
  }
  return decision;
}

/**
 * Deterministic ApprovalRequest.approvalReason for a FEAT-007 gate
 * (schema.md): contract, overSpendLimit, or highRisk. Only actual gate
 * triggers map; an explicit approvalRequired rule or a model/thread
 * escalation with no such trigger returns null so no reason is invented.
 */
export interface ApprovalGateFacts {
  decision?: PolicyDecision;
  isContract?: boolean;
  amountMinor?: number | null;
  amountCurrency?: string | null;
  spendLimitMinor?: number | null;
  spendCurrency?: string | null;
  highRisk?: boolean;
}

export function approvalReasonForGate(
  facts: ApprovalGateFacts,
): ApprovalReason | null {
  if (
    facts.decision !== undefined &&
    facts.decision.decision !== "approvalRequired"
  ) {
    return null;
  }
  const reason = facts.decision?.reason;
  if (facts.isContract === true || reason === "contract") return "contract";
  const purchaseAboveLimit =
    facts.amountMinor != null &&
    facts.spendLimitMinor != null &&
    facts.amountCurrency != null &&
    facts.spendCurrency != null &&
    facts.amountCurrency === facts.spendCurrency &&
    facts.amountMinor > facts.spendLimitMinor;
  if (reason === "spend-limit" || purchaseAboveLimit) return "overSpendLimit";
  if (facts.highRisk === true) return "highRisk";
  return null;
}

/**
 * Deterministic intent classification for an owner-session turn
 * (FEAT-003 conflict path, FEAT-006). The turn contract carries only
 * free text, so the gate recognises explicit action language —
 * buy/order, schedule/book, share/send-details, sign a contract, or a
 * messaging verb aimed at a person — and leaves plain questions and
 * answers ungated, since policy governs agent actions toward others,
 * not the owner asking their own agent a question. Classification
 * never widens permission: unclassified turns still pass through
 * retrieval scoping and the model fallback rules.
 */
export interface SessionIntent {
  actionCategory: ActionCategory;
  actionType: ApprovalActionType;
  isContract: boolean;
}

const CONTRACT_RE = /\b(sign|agree to|accept)\b[^.]*\b(contract|agreement)\b/i;
const PURCHASE_RE = /\b(buy|purchase|order|pay for|spend on)\b/i;
const SCHEDULING_RE =
  /\b(schedule|reschedule|book|set up|arrange)\b[^.]*\b(meeting|call|appointment|dinner|lunch|session|time|table)\b|\b(schedule|reschedule)\b/i;
const DATA_SHARING_RE =
  /\bshare\b|\b(send|give|pass on)\b[^.]*\b(details|data|address|phone number|contact details|document|file|information)\b/i;
const MESSAGING_RE =
  /\b(message|text|email|e-mail|call|ring|contact|tell|ask|remind)\s+(?:\w+\s+){0,2}(him|her|them|my friend|my friends|the group)\b|\b(message|text|email|e-mail|call|ring|contact|tell|ask|remind)\s+[A-Z][a-z]+\b/;

export function classifySessionIntent(body: string): SessionIntent | null {
  if (CONTRACT_RE.test(body)) {
    return { actionCategory: "purchases", actionType: "contract", isContract: true };
  }
  if (PURCHASE_RE.test(body)) {
    return { actionCategory: "purchases", actionType: "purchase", isContract: false };
  }
  if (SCHEDULING_RE.test(body)) {
    return { actionCategory: "scheduling", actionType: "calendar", isContract: false };
  }
  if (DATA_SHARING_RE.test(body)) {
    return { actionCategory: "dataSharing", actionType: "other", isContract: false };
  }
  if (MESSAGING_RE.test(body)) {
    return { actionCategory: "messaging", actionType: "other", isContract: false };
  }
  return null;
}

export interface ParsedAmount {
  amountMinor: number;
  amountCurrency: string;
}

const CURRENCY_WORDS: Record<string, string> = {
  dollars: "USD",
  dollar: "USD",
  euros: "EUR",
  euro: "EUR",
  pounds: "GBP",
  pound: "GBP",
};

/** Parses an explicit amount ("$50", "50 USD", "20 euros") to minor units. */
export function parseSessionAmount(body: string): ParsedAmount | null {
  const symbol = /\$\s*(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{2}))?/.exec(body);
  if (symbol) {
    const whole = Number((symbol[1] as string).replace(/,/g, ""));
    const cents = symbol[2] ? Number(symbol[2]) : 0;
    return { amountMinor: whole * 100 + cents, amountCurrency: "USD" };
  }
  const coded = /(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{2}))?\s*(USD|EUR|GBP)\b/i.exec(body);
  if (coded) {
    const whole = Number((coded[1] as string).replace(/,/g, ""));
    const cents = coded[2] ? Number(coded[2]) : 0;
    return {
      amountMinor: whole * 100 + cents,
      amountCurrency: (coded[3] as string).toUpperCase(),
    };
  }
  const word = /(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{2}))?\s+(dollars?|euros?|pounds?)\b/i.exec(body);
  if (word) {
    const whole = Number((word[1] as string).replace(/,/g, ""));
    const cents = word[2] ? Number(word[2]) : 0;
    return {
      amountMinor: whole * 100 + cents,
      amountCurrency: CURRENCY_WORDS[(word[3] as string).toLowerCase()] as string,
    };
  }
  return null;
}

/** Plain-language category phrases for owner-facing decline copy. */
export const ACTION_CATEGORY_PHRASES: Record<ActionCategory, string> = {
  messaging: "message people on your behalf",
  scheduling: "schedule things on your behalf",
  dataSharing: "share your details with other people",
  purchases: "make purchases on your behalf",
};
