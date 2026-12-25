import type { ModelGatewayMessage } from "../../../model-gateway/model-gateway.js";

/**
 * Versioned connected-action proposal prompt artifact (FEAT-008,
 * NFR-022). The orchestrator transports it through the Model Gateway;
 * handlers never embed prompt strings. Policy and approval checks run
 * before this model step and again in Tools before any provider call.
 */
export const CONNECTED_ACTION_PROMPT_VERSION = "connected-action-v1";

export const CONNECTED_ACTION_OUTPUT_CONTRACT = [
  "Return ONLY one JSON object with this exact shape:",
  '{"actionType":"emailSend|calendarCreate|calendarUpdate|purchase|other","targetSummary":"short owner-visible action summary","parameters":{},"requiresApproval":false}',
  "parameters for emailSend: {\"to\":\"address\",\"subject\":\"...\",\"body\":\"...\"}",
  "parameters for calendarCreate: {\"summary\":\"...\",\"start\":\"ISO-8601\",\"end\":\"ISO-8601\",\"description\":\"...\",\"attendees\":[\"address\"]}",
  "parameters for calendarUpdate: {\"eventId\":\"...\",\"summary\":\"...\",\"start\":\"ISO-8601\",\"end\":\"ISO-8601\"}",
  "parameters for purchase: {\"amountMinor\":integer,\"amountCurrency\":\"USD\",\"description\":\"...\"}",
  "Use no parameters outside these shapes. Do not include credentials, tokens, or secrets.",
].join("\n");

export interface ConnectedActionPromptInput {
  instruction: string;
  ownerDisplayName: string;
  intendedActionType: string;
  connectedProviders: string[];
  nowIso: string;
}

export function buildConnectedActionMessages(
  input: ConnectedActionPromptInput,
): ModelGatewayMessage[] {
  const system = [
    "You are the owner's personal agent preparing one structured connected-account action proposal in Envoy.",
    "Your policy already allows this action category; propose only the exact action the owner asked for. Never widen scope or add recipients the owner did not name.",
    CONNECTED_ACTION_OUTPUT_CONTRACT,
    `Current time (UTC): ${input.nowIso}`,
    `Owner profile: ${input.ownerDisplayName}.`,
    `Intended action kind: ${input.intendedActionType}.`,
    `Connected providers: ${input.connectedProviders.join(", ") || "none"}.`,
  ].join("\n\n");
  return [
    { role: "system", content: system },
    { role: "user", content: input.instruction },
  ];
}
