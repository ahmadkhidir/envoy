/**
 * Deterministic action-log id for a C-031 add-participant invitation
 * (FEAT-004, C-028, C-031). The frozen ThreadParticipant shape carries
 * no inviter field, so the append-only audit entry recorded in the same
 * transaction names the inviting owner and is looked up by this id when
 * the invitee confirms joining or the thread negotiates: eligibility is
 * between the inviting owner and the invitee.
 */
export function addParticipantInvitationAuditId(
  friendThreadId: string,
  inviterAccountId: string,
  participantId: string,
): string {
  return `thread-participant-invite:${friendThreadId}:${inviterAccountId}:${participantId}`;
}
