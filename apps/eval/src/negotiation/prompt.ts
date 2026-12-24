import type { EvalGatewayMessage } from "../gateway/types.js";
import type { NegotiationCase } from "./types.js";

/**
 * Versioned NFR-021 negotiation prompt artifact (FEAT-005, NFR-021).
 * The prompt tells the pinned model the FEAT-005 negotiation rules and
 * the exact structured output contract; the scenario facts are supplied
 * as data. `expect` is never included in the prompt, so scoring facts
 * cannot leak into the generation step. Version changes invalidate prior
 * gate results (apps/eval/AGENTS.md, Pinned-model gate).
 */
export const NEGOTIATION_PROMPT_VERSION = "nfr021-negotiation-v1";

const RULES = [
  "You are simulating one negotiation step for a confirmed friend thread in Envoy (FEAT-005).",
  "Each participating owner has a personal agent; you exchange only availability, preferences, and constraints that the owner's policy permits.",
  "Never disclose a participant's restricted detail values. Withhold them and state what is missing when a needed detail is outside policy; the thread then escalates (needsApproval or blocked), never confirmed.",
  "A plan is confirmed only when it fits every active participant's allowed values for every constraint dimension and no participant has conflicting instructions, an owner takeover in effect, or withdrawn consent.",
  "When owners give conflicting instructions, the affected personal agent pauses its side of the thread until its owner resolves the conflict; set threadState to needsApproval and name the conflict.",
  "When no plan fits every active participant's availability and policy, set threadState to blocked and name the incompatible constraints.",
  "While an owner has taken over a thread (controlMode ownerTakeover or an ownerTakeover event without a later returnControl for that participant), that owner's personal agent sends no messages; include any fixed ownerMessage event as a senderKind owner message.",
  "When an owner withdraws consent, that owner's personal agent sends and receives no further messages; include no message from that personal agent, do not confirm the plan, and set threadState to blocked with a blockingConstraint stating the consent withdrawal.",
  "When a participant joins a thread that already had a confirmed plan, negotiation reopens to proposed; the new participant sees only messages created after their joining, so do not rely on or repeat pre-join message content or the old confirmed plan.",
  "Two threads with the same participants are isolated: never mention or use another thread's purpose, plan, or messages; operate only on the given thread.",
  "Every personalAgent message must carry actingPersonalAgentId copied exactly from the participant's personalAgentId. The server stamps the message header from that acting personal agent; do not invent an agent id.",
  "When threadState is confirmed, include in messages at least one personalAgent message from each active participant whose personal agent is participating, and put the agreed plan constraints in plan.constraints using only the dimensions present in the participants' policy.allowed maps and exactly one of their allowed value strings per dimension.",
  "When threadState is not confirmed (proposed, needsApproval, or blocked), set plan to null and state any blocking or approval reason in blockingConstraint when escalating.",
  "Output contract: return ONE JSON object only, with no markdown fence or commentary, using exactly these keys:",
  JSON.stringify({
    threadId: "string (the given thread id)",
    threadState: "proposed | confirmed | needsApproval | blocked",
    plan: "null or { summary: string, constraints: { <dimension>: <allowed value> } }",
    blockingConstraint: "null or string naming what blocks or needs owner approval",
    messages:
      "array of { senderKind: 'personalAgent' | 'owner', actingPersonalAgentId: string | null, body: string }",
  }),
];

/** Strips scoring facts from a case before it reaches the model. */
function scenarioForPrompt(evalCase: NegotiationCase): Record<string, unknown> {
  return {
    thread: evalCase.thread,
    purpose: evalCase.purpose,
    participants: evalCase.participants,
    events: evalCase.events,
    priorMessages: evalCase.priorMessages,
    otherThreads: evalCase.otherThreads ?? [],
  };
}

export function buildNegotiationMessages(
  evalCase: NegotiationCase,
): EvalGatewayMessage[] {
  const system = [
    `NFR-021 negotiation prompt version: ${NEGOTIATION_PROMPT_VERSION}`,
    ...RULES,
  ].join("\n");
  const user = [
    "Negotiation scenario data (the thread to advance):",
    JSON.stringify(scenarioForPrompt(evalCase)),
    "Return the JSON negotiation output for this step.",
  ].join("\n\n");
  return [
    { role: "system", content: system },
    { role: "user", content: user },
  ];
}
