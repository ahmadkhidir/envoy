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
export type OwnerSessionStatus = "active" | "closed";
export type SenderKind = "owner" | "personalAgent";
export type ActionCategory =
  | "messaging"
  | "scheduling"
  | "dataSharing"
  | "purchases";
export type ScopeType = "friend" | "friendGroup" | "allFriends";
export type PolicyEffect = "allow" | "deny" | "approvalRequired";
export type ApprovalActionType =
  | "email"
  | "calendar"
  | "purchase"
  | "contract"
  | "other";
export type ApprovalStatus = "pending" | "approved" | "denied";
export type ApprovalReason = "highRisk" | "overSpendLimit" | "contract";
export type ConfirmedMemoryStatus = "active" | "deleted";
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

export interface OwnerSessionRecord {
  id: string;
  accountId: string;
  personalAgentId: string;
  status: OwnerSessionStatus;
  createdAt: Date;
  updatedAt: Date;
}

export interface SessionMessageRecord {
  id: string;
  ownerSessionId: string;
  senderKind: SenderKind;
  senderAccountId: string;
  senderPersonalAgentId: string | null;
  body: string;
  createdAt: Date;
}

export interface PolicyRuleRecord {
  id: string;
  accountId: string;
  personalAgentId: string;
  actionCategory: ActionCategory;
  scopeType: ScopeType;
  scopeAccountId: string | null;
  scopeFriendGroupId: string | null;
  effect: PolicyEffect;
  createdAt: Date;
  updatedAt: Date;
}

export interface ResponseDesignRecord {
  id: string;
  accountId: string;
  personalAgentId: string;
  instructionText: string;
  createdAt: Date;
  updatedAt: Date;
}

export interface ConfirmedMemoryRecord {
  id: string;
  accountId: string;
  personalAgentId: string;
  sourceOwnerSessionId: string | null;
  label: string;
  detailText: string;
  status: ConfirmedMemoryStatus;
  confirmedAt: Date;
  deletedAt: Date | null;
  updatedAt: Date;
}

export interface ApprovalRequestRecord {
  id: string;
  accountId: string;
  personalAgentId: string;
  ownerSessionId: string | null;
  friendThreadId: string | null;
  actionCategory: ActionCategory;
  actionType: ApprovalActionType;
  actionSummary: string;
  counterpartyLabel: string;
  amountMinor: number | null;
  amountCurrency: string | null;
  approvalReason: ApprovalReason | null;
  status: ApprovalStatus;
  decidedAt: Date | null;
  createdAt: Date;
}

export type ConnectedProvider = "google" | "microsoft";
export type ConnectedAccountStatus = "connected" | "revoked" | "expired";
export interface ConnectedAccountRecord {
  id: string;
  accountId: string;
  provider: ConnectedProvider;
  providerAccountLabel: string;
  externalAccountId: string;
  secretReference: string;
  status: ConnectedAccountStatus;
  connectedAt: Date;
  revokedAt: Date | null;
  updatedAt: Date;
}

export interface ConnectedAccountPatch {
  providerAccountLabel?: string;
  externalAccountId?: string;
  secretReference?: string;
  status?: ConnectedAccountStatus;
  revokedAt?: Date | null;
  updatedAt: Date;
}

export type ConnectedActionType =
  | "emailSend"
  | "calendarCreate"
  | "calendarUpdate"
  | "purchase"
  | "other";
export type ConnectedActionStatus =
  | "proposed"
  | "executed"
  | "failed"
  | "denied"
  | "unknown";
export interface ConnectedActionRecord {
  id: string;
  connectedAccountId: string;
  approvalRequestId: string | null;
  personalAgentId: string;
  actionType: ConnectedActionType;
  targetSummary: string;
  amountMinor: number | null;
  amountCurrency: string | null;
  idempotencyKey: string;
  status: ConnectedActionStatus;
  resultSummary: string | null;
  createdAt: Date;
  completedAt: Date | null;
}

export interface ConnectedActionPatch {
  approvalRequestId?: string | null;
  status?: ConnectedActionStatus;
  resultSummary?: string | null;
  completedAt?: Date | null;
}

export type FriendThreadStatus = "pending" | "active" | "closed";
export type NegotiationStatus =
  | "proposed"
  | "confirmed"
  | "needsApproval"
  | "blocked";
export type JoiningStatus =
  | "invited"
  | "confirmed"
  | "declined"
  | "left"
  | "blocked";
export type ControlMode = "agentActive" | "ownerTakeover";
export type ThreadMessageSenderKind = "owner" | "personalAgent";

export interface FriendThreadRecord {
  id: string;
  purpose: string;
  status: FriendThreadStatus;
  negotiationStatus: NegotiationStatus;
  createdAt: Date;
  updatedAt: Date;
}

export interface ThreadParticipantRecord {
  id: string;
  friendThreadId: string;
  accountId: string;
  personalAgentId: string;
  joiningStatus: JoiningStatus;
  controlMode: ControlMode;
  confirmedAt: Date | null;
  createdAt: Date;
  updatedAt: Date;
}

export interface ThreadMessageRecord {
  id: string;
  friendThreadId: string;
  senderKind: ThreadMessageSenderKind;
  senderAccountId: string;
  senderPersonalAgentId: string | null;
  body: string;
  createdAt: Date;
}

export interface FriendThreadPatch {
  status?: FriendThreadStatus;
  negotiationStatus?: NegotiationStatus;
  updatedAt: Date;
}

export interface ThreadParticipantPatch {
  joiningStatus?: JoiningStatus;
  controlMode?: ControlMode;
  confirmedAt?: Date | null;
  updatedAt: Date;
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

export interface PolicyRulePatch {
  actionCategory?: ActionCategory;
  scopeType?: ScopeType;
  scopeAccountId?: string | null;
  scopeFriendGroupId?: string | null;
  effect?: PolicyEffect;
  updatedAt: Date;
}

export interface ConfirmedMemoryPatch {
  label?: string;
  detailText?: string;
  status?: ConfirmedMemoryStatus;
  deletedAt?: Date | null;
  updatedAt: Date;
}

export type RecordApprovalDecisionResult =
  | { kind: "recorded"; request: ApprovalRequestRecord }
  | { kind: "already-decided" }
  | { kind: "not-found" };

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
  /**
   * Owner-scoped display-name lookup for approval and action-log
   * projections (C-041..C-043, C-049..C-050): resolves Account.displayName
   * only when the PersonalAgent belongs to ownerAccountId. Null when the
   * agent or owner account is missing so callers fail closed without
   * looking up any unrelated account.
   */
  findPersonalAgentOwnerDisplayName(
    personalAgentId: string,
    ownerAccountId: string,
  ): Promise<string | null>;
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
  ): Promise<FriendThreadRecord | null>;
  findThreadMessageById(
    threadMessageId: string,
  ): Promise<ThreadMessageRecord | null>;
  isThreadParticipant(
    friendThreadId: string,
    accountId: string,
  ): Promise<boolean>;

  // Friend threads, joining, and negotiation state (FEAT-004/FEAT-005,
  // C-023..C-031). Owner routes read through participant-scoped predicates;
  // the worker reads one thread for its queued negotiation step.
  insertFriendThreadWithParticipants(
    thread: FriendThreadRecord,
    participants: ThreadParticipantRecord[],
    audit?: ActionLogRecord,
  ): Promise<FriendThreadRecord>;
  updateFriendThread(
    friendThreadId: string,
    patch: FriendThreadPatch,
  ): Promise<FriendThreadRecord | null>;
  updateFriendThreadForParticipant(
    friendThreadId: string,
    accountId: string,
    patch: FriendThreadPatch,
  ): Promise<FriendThreadRecord | null>;
  listFriendThreadsForAccount(
    accountId: string,
  ): Promise<FriendThreadRecord[]>;
  findFriendThreadForAccount(
    friendThreadId: string,
    accountId: string,
  ): Promise<FriendThreadRecord | null>;
  listThreadParticipants(friendThreadId: string): Promise<ThreadParticipantRecord[]>;
  listThreadParticipantsForAccount(
    friendThreadId: string,
    accountId: string,
  ): Promise<ThreadParticipantRecord[] | null>;
  findThreadParticipantForAccount(
    friendThreadId: string,
    accountId: string,
  ): Promise<ThreadParticipantRecord | null>;
  insertThreadParticipant(
    record: ThreadParticipantRecord,
  ): Promise<ThreadParticipantRecord>;
  insertThreadParticipantWithAudit(
    record: ThreadParticipantRecord,
    audit: ActionLogRecord,
    threadPatch?: FriendThreadPatch,
  ): Promise<ThreadParticipantRecord>;
  updateThreadParticipantForAccount(
    friendThreadId: string,
    accountId: string,
    patch: ThreadParticipantPatch,
  ): Promise<ThreadParticipantRecord | null>;
  updateThreadParticipantForAccountWithAudit(
    friendThreadId: string,
    accountId: string,
    patch: ThreadParticipantPatch,
    audit: ActionLogRecord | null,
    threadPatch?: FriendThreadPatch,
  ): Promise<ThreadParticipantRecord | null>;
  listThreadMessages(friendThreadId: string): Promise<ThreadMessageRecord[]>;
  listThreadMessagesForAccount(
    friendThreadId: string,
    accountId: string,
  ): Promise<ThreadMessageRecord[] | null>;
  insertThreadMessage(
    record: ThreadMessageRecord,
  ): Promise<ThreadMessageRecord>;
  findApprovalRequestById(approvalRequestId: string): Promise<ApprovalRequestRecord | null>;

  /** Report and its append-only audit entry land in one transaction. */
  insertSafetyReportWithAudit(
    report: SafetyReportRecord,
    audit: ActionLogRecord,
  ): Promise<SafetyReportRecord>;
  /** Append-only (NFR-019): this seam exposes no update or delete path. */
  appendActionLogEntry(entry: ActionLogRecord): Promise<ActionLogRecord>;
  /** Worker idempotency lookup by deterministic step entry id. */
  findActionLogEntryById(entryId: string): Promise<ActionLogRecord | null>;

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

  // Owner sessions and messages (FEAT-003, C-017..C-022). Every read is
  // scoped to the owning account in the query predicate itself.
  insertOwnerSession(record: OwnerSessionRecord): Promise<OwnerSessionRecord>;
  listOwnerSessionsForAccount(
    accountId: string,
  ): Promise<OwnerSessionRecord[]>;
  findOwnerSessionByIdForAccount(
    ownerSessionId: string,
    accountId: string,
  ): Promise<OwnerSessionRecord | null>;
  touchOwnerSessionForAccount(
    ownerSessionId: string,
    accountId: string,
    updatedAt: Date,
  ): Promise<void>;
  insertSessionMessage(
    record: SessionMessageRecord,
  ): Promise<SessionMessageRecord>;
  findSessionMessageById(
    sessionMessageId: string,
  ): Promise<SessionMessageRecord | null>;
  listSessionMessagesForSession(
    ownerSessionId: string,
    accountId: string,
  ): Promise<SessionMessageRecord[]>;
  /** Current-session-only substring search (FEAT-003 retrieval boundary). */
  searchSessionMessages(
    ownerSessionId: string,
    accountId: string,
    query: string,
  ): Promise<SessionMessageRecord[]>;

  // Policy rules and response design (FEAT-006, C-032..C-036).
  listPolicyRulesForAccount(
    accountId: string,
  ): Promise<PolicyRuleRecord[]>;
  findPolicyRuleByIdForAccount(
    policyRuleId: string,
    accountId: string,
  ): Promise<PolicyRuleRecord | null>;
  insertPolicyRule(record: PolicyRuleRecord): Promise<PolicyRuleRecord>;
  updatePolicyRuleForAccount(
    policyRuleId: string,
    accountId: string,
    patch: PolicyRulePatch,
  ): Promise<PolicyRuleRecord | null>;
  /** Owner's friend groups that contain the given member account. */
  listFriendGroupsContainingMember(
    ownerAccountId: string,
    memberAccountId: string,
  ): Promise<FriendGroupRecord[]>;
  findResponseDesignByAccountId(
    accountId: string,
  ): Promise<ResponseDesignRecord | null>;
  upsertResponseDesign(
    record: ResponseDesignRecord,
  ): Promise<ResponseDesignRecord>;

  // Confirmed memory (FEAT-010, C-037..C-040). Reads carry the owner
  // scope; deleted rows stay deleted and never re-enter later sessions.
  listActiveConfirmedMemories(
    accountId: string,
  ): Promise<ConfirmedMemoryRecord[]>;
  findConfirmedMemoryByIdForAccount(
    confirmedMemoryId: string,
    accountId: string,
  ): Promise<ConfirmedMemoryRecord | null>;
  insertConfirmedMemory(
    record: ConfirmedMemoryRecord,
  ): Promise<ConfirmedMemoryRecord>;
  updateConfirmedMemoryForAccount(
    confirmedMemoryId: string,
    accountId: string,
    patch: ConfirmedMemoryPatch,
  ): Promise<ConfirmedMemoryRecord | null>;

  // Approval requests (FEAT-007, C-041..C-043).
  listApprovalRequestsForAccount(
    accountId: string,
    status?: ApprovalStatus,
  ): Promise<ApprovalRequestRecord[]>;
  findApprovalRequestByIdForAccount(
    approvalRequestId: string,
    accountId: string,
  ): Promise<ApprovalRequestRecord | null>;
  insertApprovalRequest(
    record: ApprovalRequestRecord,
  ): Promise<ApprovalRequestRecord>;
  /**
   * Records a decision only while the request is still pending, in the
   * same transaction as its append-only audit entry (NFR-019). A second
   * decision loses as "already-decided" instead of overwriting the first.
   */
  recordApprovalDecisionForAccount(
    approvalRequestId: string,
    accountId: string,
    decision: { status: "approved" | "denied"; decidedAt: Date },
    audit: ActionLogRecord,
  ): Promise<RecordApprovalDecisionResult>;

  // Connected accounts (FEAT-008, C-044..C-046, NFR-015/NFR-034).
  // Credential values never enter these rows: secretReference is the
  // only link into the Secrets Store.
  listConnectedAccountsForAccount(
    accountId: string,
  ): Promise<ConnectedAccountRecord[]>;
  findConnectedAccountByIdForAccount(
    connectedAccountId: string,
    accountId: string,
  ): Promise<ConnectedAccountRecord | null>;
  insertConnectedAccount(
    record: ConnectedAccountRecord,
  ): Promise<ConnectedAccountRecord>;
  updateConnectedAccountForAccount(
    connectedAccountId: string,
    accountId: string,
    patch: ConnectedAccountPatch,
  ): Promise<ConnectedAccountRecord | null>;

  // Connected actions (FEAT-008, C-047..C-048). Reads join the owning
  // connected account so an owner never sees another owner's action.
  listConnectedActionsForAccount(
    accountId: string,
  ): Promise<ConnectedActionRecord[]>;
  findConnectedActionByIdForAccount(
    connectedActionId: string,
    accountId: string,
  ): Promise<ConnectedActionRecord | null>;
  findConnectedActionById(
    connectedActionId: string,
  ): Promise<ConnectedActionRecord | null>;
  findConnectedActionByIdempotencyKey(
    idempotencyKey: string,
  ): Promise<ConnectedActionRecord | null>;
  /**
   * Insert-or-return-existing keyed by idempotencyKey: a duplicate step
   * delivery returns the recorded row without re-executing (FEAT-008).
   */
  insertConnectedActionIfAbsent(
    record: ConnectedActionRecord,
  ): Promise<{ action: ConnectedActionRecord; created: boolean }>;
  updateConnectedActionForAccount(
    connectedActionId: string,
    accountId: string,
    patch: ConnectedActionPatch,
  ): Promise<ConnectedActionRecord | null>;

  // Action log reads and append-only writes (FEAT-009, C-049..C-051).
  listActionLogEntriesForAccount(
    accountId: string,
  ): Promise<ActionLogRecord[]>;
  findActionLogEntryByIdForAccount(
    entryId: string,
    accountId: string,
  ): Promise<ActionLogRecord | null>;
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
