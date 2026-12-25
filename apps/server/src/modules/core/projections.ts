import type {
  AccountRecord,
  ActionLogRecord,
  ApprovalRequestRecord,
  ConfirmedMemoryRecord,
  ConnectedAccountRecord,
  ConnectedActionRecord,
  FriendGroupRecord,
  FriendThreadRecord,
  FriendshipRecord,
  OwnerSessionRecord,
  PersonalAgentRecord,
  PolicyRuleRecord,
  ResponseDesignRecord,
  SafetyReportRecord,
  SessionMessageRecord,
  ThreadMessageRecord,
  ThreadParticipantRecord,
} from "./repository.js";

/**
 * Mobile projections (C-001..C-016, C-052; C-017..C-022, C-032..C-043):
 * explicit field picks from the stored records. Absent optionals are
 * omitted, never nulled, so a projection cannot carry
 * externalSubjectId, secret references, or a half-present spend pair.
 */

export interface AccountProjection {
  id: string;
  email: string;
  displayName: string;
  status: string;
  locale: string;
  spendLimitMinor?: number;
  spendCurrency?: string;
  createdAt: string;
  updatedAt: string;
}

export function toAccountProjection(record: AccountRecord): AccountProjection {
  return {
    id: record.id,
    email: record.email,
    displayName: record.displayName,
    status: record.status,
    locale: record.locale,
    ...(record.spendLimitMinor !== null && record.spendCurrency !== null
      ? {
          spendLimitMinor: record.spendLimitMinor,
          spendCurrency: record.spendCurrency,
        }
      : {}),
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
  };
}

export interface PersonalAgentProjection {
  id: string;
  accountId: string;
  status: string;
  createdAt: string;
  updatedAt: string;
}

export function toPersonalAgentProjection(
  record: PersonalAgentRecord,
): PersonalAgentProjection {
  return {
    id: record.id,
    accountId: record.accountId,
    status: record.status,
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
  };
}

export interface FriendshipProjection {
  id: string;
  accountAId: string;
  accountBId: string;
  accountAConsentStatus: string;
  accountBConsentStatus: string;
  blockedByAccountId?: string;
  status: string;
  createdAt: string;
  updatedAt: string;
  /**
   * The other owner's Account.displayName, resolved relative to the
   * acting owner (C-008..C-012 frozen-revision-1, change-request #34).
   * Required: Account.displayName is required in schema.md.
   */
  counterpartDisplayName: string;
}

export function toFriendshipProjection(
  record: FriendshipRecord,
  counterpartDisplayName: string,
): FriendshipProjection {
  return {
    id: record.id,
    accountAId: record.accountAId,
    accountBId: record.accountBId,
    accountAConsentStatus: record.accountAConsentStatus,
    accountBConsentStatus: record.accountBConsentStatus,
    ...(record.blockedByAccountId !== null
      ? { blockedByAccountId: record.blockedByAccountId }
      : {}),
    status: record.status,
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
    counterpartDisplayName,
  };
}

export interface FriendGroupProjection {
  id: string;
  ownerAccountId: string;
  name: string;
  createdAt: string;
  updatedAt: string;
  memberAccountIds: string[];
}

export function toFriendGroupProjection(
  record: FriendGroupRecord,
  memberAccountIds: string[],
): FriendGroupProjection {
  return {
    id: record.id,
    ownerAccountId: record.ownerAccountId,
    name: record.name,
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
    memberAccountIds,
  };
}

export interface SafetyReportProjection {
  id: string;
  reporterAccountId: string;
  reportedAccountId?: string;
  reportedPersonalAgentId?: string;
  reportedFriendThreadId?: string;
  reportedThreadMessageId?: string;
  reasonCode?: string;
  descriptionText?: string;
  status: string;
  createdAt: string;
  closedAt?: string;
}

export function toSafetyReportProjection(
  record: SafetyReportRecord,
): SafetyReportProjection {
  return {
    id: record.id,
    reporterAccountId: record.reporterAccountId,
    ...(record.reportedAccountId !== null
      ? { reportedAccountId: record.reportedAccountId }
      : {}),
    ...(record.reportedPersonalAgentId !== null
      ? { reportedPersonalAgentId: record.reportedPersonalAgentId }
      : {}),
    ...(record.reportedFriendThreadId !== null
      ? { reportedFriendThreadId: record.reportedFriendThreadId }
      : {}),
    ...(record.reportedThreadMessageId !== null
      ? { reportedThreadMessageId: record.reportedThreadMessageId }
      : {}),
    ...(record.reasonCode !== null ? { reasonCode: record.reasonCode } : {}),
    ...(record.descriptionText !== null
      ? { descriptionText: record.descriptionText }
      : {}),
    status: record.status,
    createdAt: record.createdAt.toISOString(),
    ...(record.closedAt !== null
      ? { closedAt: record.closedAt.toISOString() }
      : {}),
  };
}

export interface OwnerSessionProjection {
  id: string;
  accountId: string;
  personalAgentId: string;
  status: string;
  createdAt: string;
  updatedAt: string;
}

export function toOwnerSessionProjection(
  record: OwnerSessionRecord,
): OwnerSessionProjection {
  return {
    id: record.id,
    accountId: record.accountId,
    personalAgentId: record.personalAgentId,
    status: record.status,
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
  };
}

export interface SessionMessageProjection {
  id: string;
  ownerSessionId: string;
  senderKind: string;
  senderAccountId: string;
  senderPersonalAgentId?: string;
  body: string;
  createdAt: string;
}

export function toSessionMessageProjection(
  record: SessionMessageRecord,
): SessionMessageProjection {
  return {
    id: record.id,
    ownerSessionId: record.ownerSessionId,
    senderKind: record.senderKind,
    senderAccountId: record.senderAccountId,
    ...(record.senderPersonalAgentId !== null
      ? { senderPersonalAgentId: record.senderPersonalAgentId }
      : {}),
    body: record.body,
    createdAt: record.createdAt.toISOString(),
  };
}

export interface PolicyRuleProjection {
  id: string;
  accountId: string;
  personalAgentId: string;
  actionCategory: string;
  scopeType: string;
  scopeAccountId?: string;
  scopeFriendGroupId?: string;
  effect: string;
  createdAt: string;
  updatedAt: string;
}

export function toPolicyRuleProjection(
  record: PolicyRuleRecord,
): PolicyRuleProjection {
  return {
    id: record.id,
    accountId: record.accountId,
    personalAgentId: record.personalAgentId,
    actionCategory: record.actionCategory,
    scopeType: record.scopeType,
    ...(record.scopeAccountId !== null
      ? { scopeAccountId: record.scopeAccountId }
      : {}),
    ...(record.scopeFriendGroupId !== null
      ? { scopeFriendGroupId: record.scopeFriendGroupId }
      : {}),
    effect: record.effect,
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
  };
}

export interface ResponseDesignProjection {
  id: string;
  accountId: string;
  personalAgentId: string;
  instructionText: string;
  createdAt: string;
  updatedAt: string;
}

export function toResponseDesignProjection(
  record: ResponseDesignRecord,
): ResponseDesignProjection {
  return {
    id: record.id,
    accountId: record.accountId,
    personalAgentId: record.personalAgentId,
    instructionText: record.instructionText,
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
  };
}

export interface ConfirmedMemoryProjection {
  id: string;
  accountId: string;
  personalAgentId: string;
  sourceOwnerSessionId?: string;
  label: string;
  detailText: string;
  status: string;
  confirmedAt: string;
  deletedAt?: string;
  updatedAt: string;
}

export function toConfirmedMemoryProjection(
  record: ConfirmedMemoryRecord,
): ConfirmedMemoryProjection {
  return {
    id: record.id,
    accountId: record.accountId,
    personalAgentId: record.personalAgentId,
    ...(record.sourceOwnerSessionId !== null
      ? { sourceOwnerSessionId: record.sourceOwnerSessionId }
      : {}),
    label: record.label,
    detailText: record.detailText,
    status: record.status,
    confirmedAt: record.confirmedAt.toISOString(),
    ...(record.deletedAt !== null
      ? { deletedAt: record.deletedAt.toISOString() }
      : {}),
    updatedAt: record.updatedAt.toISOString(),
  };
}

export interface ApprovalRequestProjection {
  id: string;
  accountId: string;
  personalAgentId: string;
  ownerSessionId?: string;
  friendThreadId?: string;
  actionCategory: string;
  actionType: string;
  actionSummary: string;
  counterpartyLabel: string;
  amountMinor?: number;
  amountCurrency?: string;
  approvalReason?: string;
  status: string;
  decidedAt?: string;
  createdAt: string;
  /**
   * Transport-only projection (C-041..C-043 frozen-revision-1): the
   * requesting PersonalAgent's owner Account.displayName, resolved
   * server-side. Required because Account.displayName is required.
   */
  requesterDisplayName: string;
}

export function toApprovalRequestProjection(
  record: ApprovalRequestRecord,
  requesterDisplayName: string,
): ApprovalRequestProjection {
  return {
    id: record.id,
    accountId: record.accountId,
    personalAgentId: record.personalAgentId,
    ...(record.ownerSessionId !== null
      ? { ownerSessionId: record.ownerSessionId }
      : {}),
    ...(record.friendThreadId !== null
      ? { friendThreadId: record.friendThreadId }
      : {}),
    actionCategory: record.actionCategory,
    actionType: record.actionType,
    actionSummary: record.actionSummary,
    counterpartyLabel: record.counterpartyLabel,
    ...(record.amountMinor !== null && record.amountCurrency !== null
      ? { amountMinor: record.amountMinor, amountCurrency: record.amountCurrency }
      : {}),
    ...(record.approvalReason !== null
      ? { approvalReason: record.approvalReason }
      : {}),
    status: record.status,
    ...(record.decidedAt !== null
      ? { decidedAt: record.decidedAt.toISOString() }
      : {}),
    createdAt: record.createdAt.toISOString(),
    requesterDisplayName,
  };
}

export interface FriendThreadProjection {
  id: string;
  purpose: string;
  status: string;
  negotiationStatus: string;
  createdAt: string;
  updatedAt: string;
}

export function toFriendThreadProjection(
  record: FriendThreadRecord,
): FriendThreadProjection {
  return {
    id: record.id,
    purpose: record.purpose,
    status: record.status,
    negotiationStatus: record.negotiationStatus,
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
  };
}

export interface ThreadParticipantProjection {
  id: string;
  friendThreadId: string;
  accountId: string;
  personalAgentId: string;
  joiningStatus: string;
  controlMode: string;
  confirmedAt?: string;
  createdAt: string;
  updatedAt: string;
}

export function toThreadParticipantProjection(
  record: ThreadParticipantRecord,
): ThreadParticipantProjection {
  return {
    id: record.id,
    friendThreadId: record.friendThreadId,
    accountId: record.accountId,
    personalAgentId: record.personalAgentId,
    joiningStatus: record.joiningStatus,
    controlMode: record.controlMode,
    ...(record.confirmedAt !== null
      ? { confirmedAt: record.confirmedAt.toISOString() }
      : {}),
    createdAt: record.createdAt.toISOString(),
    updatedAt: record.updatedAt.toISOString(),
  };
}

export interface ThreadMessageProjection {
  id: string;
  friendThreadId: string;
  senderKind: string;
  senderAccountId: string;
  senderPersonalAgentId?: string;
  body: string;
  createdAt: string;
}

export function toThreadMessageProjection(
  record: ThreadMessageRecord,
): ThreadMessageProjection {
  return {
    id: record.id,
    friendThreadId: record.friendThreadId,
    senderKind: record.senderKind,
    senderAccountId: record.senderAccountId,
    ...(record.senderPersonalAgentId !== null
      ? { senderPersonalAgentId: record.senderPersonalAgentId }
      : {}),
    body: record.body,
    createdAt: record.createdAt.toISOString(),
  };
}

/**
 * Mobile projection of a connected account (C-044..C-046, NFR-015):
 * externalAccountId and secretReference are server-side only and never
 * appear on the wire.
 */
export interface ConnectedAccountProjection {
  id: string;
  accountId: string;
  provider: string;
  providerAccountLabel: string;
  status: string;
  connectedAt: string;
  revokedAt?: string;
  updatedAt: string;
}

export function toConnectedAccountProjection(
  record: ConnectedAccountRecord,
): ConnectedAccountProjection {
  return {
    id: record.id,
    accountId: record.accountId,
    provider: record.provider,
    providerAccountLabel: record.providerAccountLabel,
    status: record.status,
    connectedAt: record.connectedAt.toISOString(),
    ...(record.revokedAt !== null
      ? { revokedAt: record.revokedAt.toISOString() }
      : {}),
    updatedAt: record.updatedAt.toISOString(),
  };
}

/**
 * Mobile projection of a connected action (C-047..C-048): the
 * idempotency key stays internal.
 */
export interface ConnectedActionProjection {
  id: string;
  connectedAccountId: string;
  approvalRequestId?: string;
  personalAgentId: string;
  actionType: string;
  targetSummary: string;
  amountMinor?: number;
  amountCurrency?: string;
  status: string;
  resultSummary?: string;
  createdAt: string;
  completedAt?: string;
}

export function toConnectedActionProjection(
  record: ConnectedActionRecord,
): ConnectedActionProjection {
  return {
    id: record.id,
    connectedAccountId: record.connectedAccountId,
    ...(record.approvalRequestId !== null
      ? { approvalRequestId: record.approvalRequestId }
      : {}),
    personalAgentId: record.personalAgentId,
    actionType: record.actionType,
    targetSummary: record.targetSummary,
    ...(record.amountMinor !== null && record.amountCurrency !== null
      ? {
          amountMinor: record.amountMinor,
          amountCurrency: record.amountCurrency,
        }
      : {}),
    status: record.status,
    ...(record.resultSummary !== null
      ? { resultSummary: record.resultSummary }
      : {}),
    createdAt: record.createdAt.toISOString(),
    ...(record.completedAt !== null
      ? { completedAt: record.completedAt.toISOString() }
      : {}),
  };
}

/** Action log entry projection (C-049..C-051): full entity schema. */
export interface ActionLogEntryProjection {
  id: string;
  accountId: string;
  personalAgentId?: string;
  actorKind: string;
  ownerSessionId?: string;
  friendThreadId?: string;
  approvalRequestId?: string;
  connectedActionId?: string;
  summary: string;
  outcome: string;
  undoStatus: string;
  relatedEntryId?: string;
  createdAt: string;
  /**
   * Transport-only projection (C-049/C-050 frozen-revision-1): the
   * acting PersonalAgent's owner Account.displayName, resolved
   * server-side. Present only with personalAgentId; C-051's bare
   * ActionLogEntry response omits it.
   */
  actorDisplayName?: string;
}

export function toActionLogEntryProjection(
  record: ActionLogRecord,
  actorDisplayName?: string,
): ActionLogEntryProjection {
  return {
    id: record.id,
    accountId: record.accountId,
    ...(record.personalAgentId !== null
      ? { personalAgentId: record.personalAgentId }
      : {}),
    actorKind: record.actorKind,
    ...(record.ownerSessionId !== null
      ? { ownerSessionId: record.ownerSessionId }
      : {}),
    ...(record.friendThreadId !== null
      ? { friendThreadId: record.friendThreadId }
      : {}),
    ...(record.approvalRequestId !== null
      ? { approvalRequestId: record.approvalRequestId }
      : {}),
    ...(record.connectedActionId !== null
      ? { connectedActionId: record.connectedActionId }
      : {}),
    summary: record.summary,
    outcome: record.outcome,
    undoStatus: record.undoStatus,
    ...(record.relatedEntryId !== null
      ? { relatedEntryId: record.relatedEntryId }
      : {}),
    createdAt: record.createdAt.toISOString(),
    ...(record.personalAgentId !== null && actorDisplayName !== undefined
      ? { actorDisplayName }
      : {}),
  };
}
