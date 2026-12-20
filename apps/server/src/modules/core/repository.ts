/**
 * Core Service persistence seam (FEAT-001, FEAT-002, FEAT-011). Services
 * in this folder own the rules; implementations own storage. Every query
 * that reads or writes an owner-scoped record carries the acting account
 * in its own predicate — a lookup by id alone followed by an ownership
 * check in the handler is a defect (apps/server AGENTS.md, owner-scope
 * discipline), so not-owned ids surface as "not found" from the store.
 */

export type AccountStatus = "active" | "deactivated" | "deleted";
export type PersonalAgentStatus = "active" | "paused" | "suspended";
export type ConsentStatus = "pending" | "consented" | "declined" | "withdrawn";
export type FriendshipStatus = "pending" | "active" | "blocked" | "withdrawn";
export type SafetyReasonCode =
  | "impersonation"
  | "unwantedContact"
  | "harmfulContent"
  | "spam"
  | "other";
export type SafetyReportStatus = "open" | "actioned" | "dismissed";
export type ActorKind = "personalAgent" | "owner" | "system" | "support";
export type ActionLogOutcome =
  | "completed"
  | "denied"
  | "failed"
  | "approvalRequired"
  | "undone"
  | "undoUnavailable"
  | "recorded";
export type UndoStatus =
  | "notApplicable"
  | "available"
  | "undone"
  | "unavailable"
  | "failed";

export interface AccountRecord {
  id: string;
  externalSubjectId: string;
  email: string;
  displayName: string;
  status: AccountStatus;
  locale: string;
  spendLimitMinor: number | null;
  spendCurrency: string | null;
  createdAt: Date;
  updatedAt: Date;
}

export interface PersonalAgentRecord {
  id: string;
  accountId: string;
  status: PersonalAgentStatus;
  createdAt: Date;
  updatedAt: Date;
}

export interface FriendshipRecord {
  id: string;
  accountAId: string;
  accountBId: string;
  accountAConsentStatus: ConsentStatus;
  accountBConsentStatus: ConsentStatus;
  blockedByAccountId: string | null;
  status: FriendshipStatus;
  createdAt: Date;
  updatedAt: Date;
}

export interface FriendGroupRecord {
  id: string;
  ownerAccountId: string;
  name: string;
  createdAt: Date;
  updatedAt: Date;
}

export interface FriendGroupMemberRecord {
  id: string;
  friendGroupId: string;
  memberAccountId: string;
  createdAt: Date;
}

export interface SafetyReportRecord {
  id: string;
  reporterAccountId: string;
  reportedAccountId: string | null;
  reportedPersonalAgentId: string | null;
  reportedFriendThreadId: string | null;
  reportedThreadMessageId: string | null;
  reasonCode: SafetyReasonCode | null;
  descriptionText: string | null;
  status: SafetyReportStatus;
  createdAt: Date;
  closedAt: Date | null;
}

export interface ActionLogRecord {
  id: string;
  accountId: string;
  personalAgentId: string | null;
  actorKind: ActorKind;
  ownerSessionId: string | null;
  friendThreadId: string | null;
  approvalRequestId: string | null;
  connectedActionId: string | null;
  summary: string;
  outcome: ActionLogOutcome;
  undoStatus: UndoStatus;
  relatedEntryId: string | null;
  createdAt: Date;
}

export interface AuthSessionRecord {
  id: string;
  accountId: string;
  familyId: string;
  accessTokenHash: string;
  refreshTokenHash: string;
  accessExpiresAt: Date;
  refreshExpiresAt: Date;
  revokedAt: Date | null;
  replacedBySessionId: string | null;
  createdAt: Date;
}

/** Raised when an identity's email is already held under another subject. */
export class EmailSubjectMismatchError extends Error {
  constructor() {
    super("email is held by a different subject");
    this.name = "EmailSubjectMismatchError";
  }
}

export interface AccountProfilePatch {
  displayName?: string;
  locale?: string;
  spendLimitMinor?: number | null;
  spendCurrency?: string | null;
  updatedAt?: Date;
}

export interface FriendshipPatch {
  accountAConsentStatus?: ConsentStatus;
  accountBConsentStatus?: ConsentStatus;
  blockedByAccountId?: string | null;
  status: FriendshipStatus;
  updatedAt: Date;
}

export interface FriendGroupPatch {
  name?: string;
  updatedAt: Date;
  /** Full replacement member list, or undefined to leave members unchanged. */
  members?: FriendGroupMemberRecord[];
}

export type RotateSessionResult =
  | { kind: "rotated"; session: AuthSessionRecord }
  | { kind: "already-revoked" }
  | { kind: "not-found" };

export interface CoreStore {
  findAccountById(accountId: string): Promise<AccountRecord | null>;
  findAccountByEmail(email: string): Promise<AccountRecord | null>;
  /**
   * Returns the account for the subject, creating it on first sign-in.
   * Throws EmailSubjectMismatchError when the email belongs to a
   * different subject (an account is never taken over by email alone).
   */
  upsertAccountForSignIn(record: AccountRecord): Promise<{
    account: AccountRecord;
    created: boolean;
  }>;
  updateAccountProfile(
    accountId: string,
    patch: AccountProfilePatch,
  ): Promise<AccountRecord | null>;

  findPersonalAgentByAccountId(
    accountId: string,
  ): Promise<PersonalAgentRecord | null>;
  findPersonalAgentById(id: string): Promise<PersonalAgentRecord | null>;
  /** Exactly one per account (FEAT-001): racing calls keep one agent. */
  ensurePersonalAgent(record: PersonalAgentRecord): Promise<{
    agent: PersonalAgentRecord;
    created: boolean;
  }>;

  listFriendshipsForAccount(accountId: string): Promise<FriendshipRecord[]>;
  /** Owner-scoped: null when the actor is not a party to the friendship. */
  findFriendshipByIdForParty(
    friendshipId: string,
    accountId: string,
  ): Promise<FriendshipRecord | null>;
  findFriendshipsBetween(
    accountAId: string,
    accountBId: string,
  ): Promise<FriendshipRecord[]>;
  insertFriendship(record: FriendshipRecord): Promise<FriendshipRecord>;
  /** Owner-scoped update; null when the actor is not a party. */
  updateFriendshipForParty(
    friendshipId: string,
    accountId: string,
    patch: FriendshipPatch,
  ): Promise<FriendshipRecord | null>;

  listFriendGroupsForOwner(ownerAccountId: string): Promise<FriendGroupRecord[]>;
  /** Owner-scoped: null when the group is not owned by the actor. */
  findFriendGroupByIdForOwner(
    friendGroupId: string,
    ownerAccountId: string,
  ): Promise<FriendGroupRecord | null>;
  listFriendGroupMembers(
    friendGroupId: string,
  ): Promise<FriendGroupMemberRecord[]>;
  insertFriendGroupWithMembers(
    group: FriendGroupRecord,
    members: FriendGroupMemberRecord[],
  ): Promise<FriendGroupRecord>;
  updateFriendGroupForOwner(
    friendGroupId: string,
    ownerAccountId: string,
    patch: FriendGroupPatch,
  ): Promise<FriendGroupRecord | null>;

  findFriendThreadById(
    friendThreadId: string,
  ): Promise<{ id: string } | null>;
  findThreadMessageById(
    threadMessageId: string,
  ): Promise<{ id: string; friendThreadId: string } | null>;
  isThreadParticipant(
    friendThreadId: string,
    accountId: string,
  ): Promise<boolean>;

  /** Report and its append-only audit entry land in one transaction. */
  insertSafetyReportWithAudit(
    report: SafetyReportRecord,
    audit: ActionLogRecord,
  ): Promise<SafetyReportRecord>;
  /** Append-only (NFR-019): this seam exposes no update or delete path. */
  appendActionLogEntry(entry: ActionLogRecord): Promise<ActionLogRecord>;

  insertAuthSession(record: AuthSessionRecord): Promise<AuthSessionRecord>;
  findAuthSessionByAccessTokenHash(
    hash: string,
  ): Promise<AuthSessionRecord | null>;
  findAuthSessionByRefreshTokenHash(
    hash: string,
  ): Promise<AuthSessionRecord | null>;
  /**
   * Revokes the predecessor and inserts its successor atomically. The
   * conditional revoke makes a racing duplicate refresh lose as
   * "already-revoked" instead of minting a second live session.
   */
  rotateAuthSession(
    previousSessionId: string,
    next: AuthSessionRecord,
    revokedAt: Date,
  ): Promise<RotateSessionResult>;
  revokeAuthSessionFamily(familyId: string, revokedAt: Date): Promise<void>;
}

/**
 * Derived friendship eligibility (schema.md, Friendship.status): blocked
 * wins, then withdrawal, then both-sides-consented active; anything else
 * is pending (including a declined side, which the consent field shows).
 */
export function deriveFriendshipStatus(
  record: Pick<
    FriendshipRecord,
    "accountAConsentStatus" | "accountBConsentStatus" | "blockedByAccountId"
  >,
): FriendshipStatus {
  if (record.blockedByAccountId !== null) return "blocked";
  if (
    record.accountAConsentStatus === "withdrawn" ||
    record.accountBConsentStatus === "withdrawn"
  ) {
    return "withdrawn";
  }
  if (
    record.accountAConsentStatus === "consented" &&
    record.accountBConsentStatus === "consented"
  ) {
    return "active";
  }
  return "pending";
}

/** An account is a consenting mutual friend when the pair derives active. */
export function isActiveFriendship(record: FriendshipRecord): boolean {
  return deriveFriendshipStatus(record) === "active";
}
