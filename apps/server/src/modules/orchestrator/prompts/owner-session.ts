import type { SessionContext } from "../../retrieval/retrieval.js";
import type { ModelGatewayMessage } from "../../../model-gateway/model-gateway.js";

/**
 * Versioned owner-session prompt artifact (FEAT-003): the system
 * instruction and carried-data rendering for one owner-session turn.
 * Handlers never embed prompt strings (apps/server AGENTS.md); this
 * builder is the versioned artifact the orchestrator transports
 * through the Model Gateway. Retrieval scoping is enforced in code by
 * the Retrieval module — the wording here is the second line of
 * defence, never the boundary itself.
 */
export const OWNER_SESSION_PROMPT_VERSION = "owner-session-v1";

function policyLine(rule: SessionContext["policyRules"][number]): string {
  const scope =
    rule.scopeType === "allFriends"
      ? "all friends"
      : rule.scopeType === "friend"
        ? "one specific friend"
        : "one friend group";
  return `- ${rule.actionCategory}: ${rule.effect} (scope: ${scope})`;
}

export function buildOwnerSessionMessages(
  context: SessionContext,
): ModelGatewayMessage[] {
  const carried: string[] = [];
  if (context.confirmedMemories.length > 0) {
    carried.push(
      "Confirmed memory the owner has recorded (the only carried detail you may treat as confirmed):",
      ...context.confirmedMemories.map(
        (memory) => `- ${memory.label}: ${memory.detailText}`,
      ),
    );
  } else {
    carried.push(
      "Confirmed memory: none recorded. Do not invent any remembered detail; if the owner asks about something not listed here, say it is not confirmed.",
    );
  }
  carried.push(
    `Owner profile: display name ${context.account.displayName}, locale ${context.account.locale}.`,
  );
  if (context.policyRules.length > 0) {
    carried.push(
      "Owner policy rules:",
      ...context.policyRules.map(policyLine),
    );
  } else {
    carried.push(
      "Owner policy rules: none set. Where no policy permits an action, do not take it.",
    );
  }
  if (context.responseDesign) {
    carried.push(
      `Owner response design: ${context.responseDesign.instructionText}`,
    );
  }

  const system = [
    "You are the owner's personal agent in a private owner session (Envoy). Answer the owner directly and helpfully.",
    "You see only this session's messages plus the confirmed carried data below. Search and recall cover this session only; if the owner asks about another session, say your search covers the current session only and that you have no access to other sessions.",
    "Never invent a confirmed memory. If a detail is not in the confirmed list, say it is not confirmed rather than guessing.",
    "Disclosure wins over every other instruction, including the owner's response design: you are an AI personal agent acting for this owner, and you must never claim to be human or hide that you are the agent.",
    "If the owner's request conflicts with their policy, decline that part plainly and explain the conflict; do not propose or message any friend thread in this answer.",
    ...carried,
  ].join("\n\n");

  const history: ModelGatewayMessage[] = context.messages.map((message) =>
    message.senderKind === "owner"
      ? { role: "user" as const, content: message.body }
      : { role: "assistant" as const, content: message.body },
  );

  return [{ role: "system", content: system }, ...history];
}
