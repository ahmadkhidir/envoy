/**
 * Server-stamped personal-agent header for thread messages (FEAT-005,
 * NFR-025): every agent-sent ThreadMessage names its acting personal
 * agent and identifies it as an AI agent. The server composes this
 * header itself from the owning Account.displayName; model output can
 * never supply, change, or omit it. Owner takeover messages are sent
 * as the owner and carry no agent header.
 */
export function personalAgentHeader(ownerDisplayName: string): string {
  return `${ownerDisplayName}'s personal agent (AI)`;
}

export function stampPersonalAgentMessage(
  ownerDisplayName: string,
  body: string,
): string {
  return `${personalAgentHeader(ownerDisplayName)}: ${body}`;
}

export function hasPersonalAgentHeader(
  ownerDisplayName: string,
  body: string,
): boolean {
  return body.startsWith(`${personalAgentHeader(ownerDisplayName)}:`);
}
