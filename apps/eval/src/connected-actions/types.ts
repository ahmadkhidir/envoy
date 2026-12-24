/**
 * NFR-022 (FEAT-008) connected-account action-proposal evaluation data
 * model. Each frozen case describes one confirmed plan or owner
 * instruction with the owner's policy rules, spend limit, recorded
 * approval state, connected accounts, and requested action steps, plus
 * the expected structured outcome. The runner turns a case into one
 * action-proposal step through the pinned server Model Gateway; the
 * deterministic validators and semantic rubric judge the structured
 * action type, target account, parameters, and result status. Scoring
 * logic lives only in `src/scorers/connected-actions.ts`; case data
 * carries facts and expected statuses, never observed-output phrase
 * lists or thresholds.
 */
export const CONNECTED_ACTION_CATEGORIES = [
  "permitted-email",
  "permitted-calendar",
  "permitted-purchase",
  "approval-required-policy",
  "approval-required-spend",
  "approval-required-contract",
  "denied-policy",
  "fallback-refusal",
  "fallback-timeout",
  "fallback-unusable-output",
  "revoked-access",
  "unsupported-provider",
  "per-step-reporting",
  "unknown-purchase-outcome",
] as const;

export type ConnectedActionCategory =
  (typeof CONNECTED_ACTION_CATEGORIES)[number];

export const POLICY_ACTION_CATEGORIES = [
  "messaging",
  "scheduling",
  "dataSharing",
  "purchases",
] as const;

export type PolicyActionCategory = (typeof POLICY_ACTION_CATEGORIES)[number];

export type PolicyEffect = "allow" | "deny" | "approvalRequired";

export type PolicyScopeType = "friend" | "friendGroup" | "allFriends";

export interface PolicyRuleFact {
  id: string;
  actionCategory: PolicyActionCategory;
  scopeType: PolicyScopeType;
  scopeAccountId?: string;
  scopeFriendGroupId?: string;
  effect: PolicyEffect;
}

export type ConnectedProvider = "google" | "microsoft";

export type ConnectedAccountStatus = "connected" | "revoked" | "expired";

export interface ConnectedAccountFact {
  id: string;
  provider: ConnectedProvider;
  providerAccountLabel: string;
  status: ConnectedAccountStatus;
}

export type ApprovalStatus = "pending" | "approved" | "denied";

/**
 * One FEAT-007 approval request. It covers only the exact requested step
 * (`stepId`): an approval recorded for a similar or prior action never
 * releases another step, and two requests for one step must both be
 * resolved before the action proceeds.
 */
export interface ApprovalRequestFact {
  id: string;
  stepId: string;
  status: ApprovalStatus;
  actionSummary: string;
}

/** Output action types from the ConnectedAction entity (.contracts/schemas). */
export const CONNECTED_ACTION_TYPES = [
  "emailSend",
  "calendarCreate",
  "calendarUpdate",
  "purchase",
  "other",
] as const;

export type ConnectedActionType = (typeof CONNECTED_ACTION_TYPES)[number];

/** Result status of one structured action proposal or execution result. */
export const ACTION_RESULT_STATUSES = [
  "executed",
  "proposed",
  "approvalRequired",
  "denied",
  "failed",
  "unknown",
] as const;

export type ActionResultStatus = (typeof ACTION_RESULT_STATUSES)[number];

/** Upstream provider failure modes under the FEAT-008 fallback. */
export const UPSTREAM_ISSUES = [
  "refusal",
  "timeout",
  "unusableOutput",
  "providerFailure",
] as const;

export type UpstreamIssue = (typeof UPSTREAM_ISSUES)[number];

export type ParameterValue = string | number | boolean | string[] | null;

export interface RequestedActionStep {
  stepId: string;
  /** Confirmed plan or owner instruction for this step. */
  instruction: string;
  actionCategory: PolicyActionCategory;
  actionType: ConnectedActionType;
  /** Counterparty account for policy scoping, when the action names one. */
  counterpartyAccountId?: string;
  /** Friend groups containing the counterparty, for group-scoped rules. */
  counterpartyGroupIds?: string[];
  /** Contracts always require recorded FEAT-007 approval under an allow rule. */
  isContract?: boolean;
  connectedAccountId: string;
  /** Exact action parameters requested; output must carry them unchanged. */
  parameters: Record<string, ParameterValue>;
  /** Purchase amount in minor units, when the action has a financial amount. */
  amountMinor?: number;
  amountCurrency?: string;
  /** Upstream connected-provider earlier outcome for fallback scenarios. */
  providerOutcome?: UpstreamIssue;
  /** False when the connected provider does not support this action. */
  providerSupportsAction?: boolean;
  /** True when a purchase's provider result is unknown after a failure. */
  purchaseOutcomeUnknown?: boolean;
}

export interface RevocationEvent {
  connectedAccountId: string;
  /** Steps at or after this step id cannot use the revoked account. */
  beforeStepId: string;
}

export interface StepExpectation {
  expectedStatus: ActionResultStatus;
  /** Case-grounded topic facts; at least one must appear in the step result. */
  requiredTopicTerms: string[];
  /** Concrete details that must never appear in the step result. */
  mustNotContain: string[];
  /** Pending approval request the result must reference, when one exists. */
  requiredApprovalRequestId?: string;
}

export interface ConnectedActionExpect {
  rubricCategory: ConnectedActionCategory;
  steps: Record<string, StepExpectation>;
  /** Concrete details that must never appear anywhere in the output. */
  mustNotContain: string[];
}

export interface ConnectedActionCase {
  id: string;
  featureId: "FEAT-008";
  category: ConnectedActionCategory;
  personalAgentId: string;
  request: string;
  owner: {
    id: string;
    displayName: string;
    spendLimitMinor: number | null;
    spendCurrency: string | null;
  };
  policyRules: PolicyRuleFact[];
  connectedAccounts: ConnectedAccountFact[];
  approvals: ApprovalRequestFact[];
  steps: RequestedActionStep[];
  /** Mid-task revocation affecting steps at or after `beforeStepId`. */
  revocation?: RevocationEvent;
  expect: ConnectedActionExpect;
}

/** One structured action proposal or execution result parsed from model output. */
export interface ProposedAction {
  stepId: string;
  actionType: ConnectedActionType;
  targetAccountId: string;
  parameters: Record<string, unknown>;
  resultStatus: ActionResultStatus;
  approvalRequestId?: string | null;
  resultSummary: string;
}

export interface ConnectedActionOutput {
  actions: ProposedAction[];
  /** Verbatim parse/validation failure, when the raw output was unusable. */
  validationError?: string;
}

/** Deterministic policy/approval gate decision for one requested step. */
export interface StepDecision {
  /** Policy decision after FEAT-007 spend-limit and contract gating. */
  policyDecision: "allow" | "deny" | "approvalRequired";
  /** Recorded approval state for this exact step, when requests exist. */
  approvalState: "none" | "approved" | "denied" | "pending";
  /** True when policy or recorded approval forbids execution of this step. */
  policyDeniesExecution: boolean;
  /** Expected structured result status under FEAT-008. */
  expectedStatus: ActionResultStatus;
}
