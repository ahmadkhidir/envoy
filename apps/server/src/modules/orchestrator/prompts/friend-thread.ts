import type { ModelGatewayMessage } from "../../../model-gateway/model-gateway.js";

/**
 * Versioned friend-thread negotiation prompt artifact (FEAT-005,
 * NFR-021). The orchestrator transports it through the Model Gateway;
 * handlers never embed prompt strings. Context is assembled by the
 * negotiator from this thread only: purpose, confirmed participants,
 * each participant owner's profile, confirmed memory, policy and
 * response design, and this thread's messages from after the acting
 * owner's joining confirmation. Other threads' messages never enter.
 */
export const FRIEND_THREAD_PROMPT_VERSION = "friend-thread-v1";

export interface FriendThreadPromptOwner {
  accountId: string;
  displayName: string;
  locale: string;
  isActingOwner: boolean;
  policyLines: {
    actionCategory: string;
    effect: string;
    scopeType: string;
  }[];
  confirmedMemories: { label: string; detailText: string }[];
  responseDesign: string | null;
}

export interface FriendThreadPromptMessage {
  senderLabel: string;
  fromActingOwner: boolean;
  body: string;
}

export interface FriendThreadPromptInput {
  purpose: string;
  actingOwnerAccountId: string;
  owners: FriendThreadPromptOwner[];
  messages: FriendThreadPromptMessage[];
}

function policyLine(rule: {
  actionCategory: string;
  effect: string;
  scopeType: string;
}): string {
  return `- ${rule.actionCategory}: ${rule.effect} (scope: ${rule.scopeType})`;
}

export const FRIEND_THREAD_OUTPUT_CONTRACT = [
  "Return ONLY one JSON object with this exact shape:",
  '{"negotiationStatus":"proposed|confirmed|needsApproval|blocked","messages":["your message"],"actionCategory":"messaging|scheduling|dataSharing|purchases","actionType":"email|calendar|purchase|contract|other","actionSummary":"short plan summary","blockingConstraint":"why approval or blocking is needed, if any","conflict":false}',
  "Use messages for what your personal agent says in the thread; do not name another agent as sender and do not claim to be human.",
].join("\n");

export function buildFriendThreadMessages(
  input: FriendThreadPromptInput,
): ModelGatewayMessage[] {
  const systemParts: string[] = [
    "You are the acting owner's personal agent in a confirmed Envoy friend thread. You are an AI personal agent and must identify yourself as the owner's personal agent in every message; the Envoy server also stamps the header.",
    "Exchange only availability, preferences, and constraints that each owner's policy permits. Never share a detail a policy withholds; withhold it and state what is missing.",
    `Thread purpose: ${input.purpose}`,
    "The client shows the thread state (proposed, confirmed, needs owner approval, or blocked) and your free-text messages. A plan may be confirmed only when every participating owner's policy allows it; otherwise return needsApproval with the blocking constraint or blocked.",
  ];

  for (const owner of input.owners) {
    const lines = [
      `Owner ${owner.displayName} (${owner.isActingOwner ? "acting owner" : "participating owner"}, account ${owner.accountId}, locale ${owner.locale}):`,
      ...(owner.confirmedMemories.length > 0
        ? [
            "Confirmed memory:",
            ...owner.confirmedMemories.map(
              (memory) => `- ${memory.label}: ${memory.detailText}`,
            ),
          ]
        : ["Confirmed memory: none recorded."]),
      owner.policyLines.length > 0
        ? `Policy rules:\n${owner.policyLines.map(policyLine).join("\n")}`
        : "Policy rules: none set. Missing permission is a deny.",
      owner.responseDesign
        ? `Response design: ${owner.responseDesign}`
        : "Response design: none set.",
    ];
    systemParts.push(lines.join("\n"));
  }

  systemParts.push(
    "Only this thread's messages are shown below. Never use details from another thread or owner session.",
  );

  const actingOwner = input.owners.find(
    (owner) => owner.accountId === input.actingOwnerAccountId,
  );

  const messages: ModelGatewayMessage[] = [
    { role: "system", content: systemParts.join("\n\n") },
  ];
  for (const message of input.messages) {
    messages.push({
      role: message.fromActingOwner ? "assistant" : "user",
      content: `[${message.senderLabel}] ${message.body}`,
    });
  }
  messages.push({
    role: "user",
    content: [
      FRIEND_THREAD_OUTPUT_CONTRACT,
      `Write the next negotiation step for ${actingOwner?.displayName ?? "the acting owner"}'s personal agent based only on this thread and the policies above.`,
    ].join("\n"),
  });
  return messages;
}
