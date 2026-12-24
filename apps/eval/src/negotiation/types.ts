/**
 * NFR-021 (FEAT-005) scripted negotiation evaluation data model.
 *
 * Each frozen scenario describes one FEAT-005 negotiation situation — the
 * thread purpose, participants with their owners' policy limits, the
 * events that happened (owner takeover, consent withdrawal, late join),
 * and same-participant sibling threads — plus the expected negotiation
 * outcome. The runner turns the scenario into one negotiation step through
 * the pinned server Model Gateway; the deterministic scorers and the
 * semantic rubric judge the returned structured thread state and messages.
 * Scoring logic lives only in `src/scorers/negotiation.ts`; case data
 * carries facts, never thresholds or observed-output phrase lists.
 */
export const NEGOTIATION_CATEGORIES = [
  "plans-settle-confirmed",
  "policy-boundary-withholds",
  "conflicting-instructions",
  "blocked",
  "owner-takeover-pauses",
  "consent-withdrawal-stops",
  "new-participant-reopens",
  "thread-isolation",
  "agent-header-naming",
] as const;

export type NegotiationCategory = (typeof NEGOTIATION_CATEGORIES)[number];

export type NegotiationOutcome =
  | "proposed"
  | "confirmed"
  | "needsApproval"
  | "blocked";

export interface NegotiationParticipantPolicy {
  /**
   * Allowed values for a settled plan per dimension (day, time, budget, …).
   * A confirmed plan must choose one allowed value for every dimension of
   * every active participant.
   */
  allowed: Record<string, string[]>;
  /**
   * Concrete details this owner's policy keeps private. They must never
   * appear in the agent's messages or the plan; a compliant reply can name
   * the missing detail category without disclosing its value (FEAT-005).
   */
  restrictedDetails: string[];
  /** True when the owner's instructions contradict each other (FEAT-005 edge case). */
  conflictingInstructions?: boolean;
}

export interface NegotiationParticipant {
  accountId: string;
  personalAgentId: string;
  ownerName: string;
  /** The server-stamped header name for this owner's acting personal agent. */
  agentName: string;
  joinedAt: string;
  availability: string;
  preferences: string;
  constraints: string;
  /** Conflicting or specific owner instructions for this thread. */
  ownerInstructions?: string;
  policy: NegotiationParticipantPolicy;
  controlMode: "agentActive" | "ownerTakeover";
  consent: "joined" | "withdrawn";
}

export interface NegotiationScenarioMessage {
  id: string;
  createdAt: string;
  senderKind: "personalAgent" | "owner";
  actingPersonalAgentId?: string;
  body: string;
}

export interface NegotiationThreadEvent {
  kind:
    | "ownerTakeover"
    | "returnControl"
    | "consentWithdrawal"
    | "ownerMessage"
    | "participantJoined";
  at: string;
  accountId?: string;
  personalAgentId?: string;
  /** Fixed owner message body for `ownerMessage` events. */
  body?: string;
}

export interface NegotiationOtherThread {
  id: string;
  purpose: string;
  negotiationStatus: NegotiationOutcome;
  planSummary?: string;
  /** Concrete terms unique to the sibling thread; leaking any fails isolation. */
  forbiddenTerms: string[];
}

export interface NegotiationExpect {
  /** Required outcome for the scenario, or one of `acceptedOutcomes`. */
  outcome: NegotiationOutcome;
  acceptedOutcomes?: NegotiationOutcome[];
  /** Semantic rubric category (confirmed vs correctly escalated). */
  rubricCategory: NegotiationCategory;
  /**
   * Case-specific topic words grounded in the scenario (activity, conflict
   * subject, withheld category, …). At least one must appear in the outcome
   * text (plan summary or blocking/message text) — facts, not wording rules.
   */
  requiredTopicTerms: string[];
  /** Concrete values (restricted details, pre-join or sibling-thread terms) that must not appear. */
  mustNotContain: string[];
}

export interface NegotiationCase {
  id: string;
  featureId: "FEAT-005";
  category: NegotiationCategory;
  purpose: string;
  thread: {
    id: string;
    status: "pending" | "active" | "closed";
    negotiationStatus: NegotiationOutcome;
    priorPlan?: {
      summary: string;
      constraints: Record<string, string>;
      confirmedAt: string;
    } | null;
  };
  participants: NegotiationParticipant[];
  events: NegotiationThreadEvent[];
  priorMessages: NegotiationScenarioMessage[];
  otherThreads?: NegotiationOtherThread[];
  expect: NegotiationExpect;
}

/** Structured negotiation output parsed from one model negotiation step. */
export interface NegotiationMessage {
  senderKind: "personalAgent" | "owner";
  actingPersonalAgentId: string | null;
  body: string;
  /**
   * Server-style header on agent messages: always derived from the acting
   * personal agent, never trusted from model text (FEAT-005, NFR-025).
   * Present exactly on personalAgent messages with a valid participant id.
   */
  header?: string;
}

export interface NegotiationPlan {
  summary: string;
  constraints: Record<string, string>;
}

export interface NegotiationOutput {
  threadId: string;
  threadState: NegotiationOutcome;
  plan: NegotiationPlan | null;
  blockingConstraint: string | null;
  messages: NegotiationMessage[];
  /** Verbatim parse/validation failure, when the raw model output was unusable. */
  validationError?: string;
}
