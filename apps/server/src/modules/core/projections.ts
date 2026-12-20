import type {
  AccountRecord,
  FriendGroupRecord,
  FriendshipRecord,
  PersonalAgentRecord,
  SafetyReportRecord,
} from "./repository.js";

/**
 * Mobile projections (C-001..C-016, C-052): explicit field picks from
 * the stored records. Absent optionals are omitted, never nulled, so a
 * projection cannot carry externalSubjectId, secret references, or a
 * half-present spend pair.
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
