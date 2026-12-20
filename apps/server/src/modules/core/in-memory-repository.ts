import {
  EmailSubjectMismatchError,
  type AccountRecord,
  type ActionLogRecord,
  type ApprovalRequestRecord,
  type AuthSessionRecord,
  type ConfirmedMemoryRecord,
  type CoreStore,
  type FriendGroupMemberRecord,
  type FriendGroupRecord,
  type FriendshipRecord,
  type OwnerSessionRecord,
  type PersonalAgentRecord,
  type PolicyRuleRecord,
  type ResponseDesignRecord,
  type SafetyReportRecord,
  type SessionMessageRecord,
} from "./repository.js";

/**
 * Deterministic in-memory Core store for offline tests and local runs
 * without PostgreSQL (mirrors the model gateway's mock default). Maps
 * are public so tests can seed thread participation (a later phase's
 * records) and inspect append-only audit entries; production wiring
 * always uses the Drizzle store. Semantics mirror the relational
 * constraints: unique subject/email/account-agent and conditional
 * session rotation.
 */
export class InMemoryCoreStore implements CoreStore {
  readonly accounts = new Map<string, AccountRecord>();
  readonly personalAgents = new Map<string, PersonalAgentRecord>();
  readonly friendships = new Map<string, FriendshipRecord>();
  readonly friendGroups = new Map<string, FriendGroupRecord>();
  readonly friendGroupMembers = new Map<string, FriendGroupMemberRecord>();
  readonly safetyReports = new Map<string, SafetyReportRecord>();
  readonly actionLogEntries = new Map<string, ActionLogRecord>();
  readonly authSessions = new Map<string, AuthSessionRecord>();
  readonly friendThreads = new Map<string, { id: string }>();
  readonly threadMessages = new Map<
    string,
    { id: string; friendThreadId: string }
  >();
  readonly threadParticipants: { friendThreadId: string; accountId: string }[] =
    [];
  readonly ownerSessions = new Map<string, OwnerSessionRecord>();
  readonly sessionMessages = new Map<string, SessionMessageRecord>();
  readonly policyRules = new Map<string, PolicyRuleRecord>();
  readonly responseDesigns = new Map<string, ResponseDesignRecord>();
  readonly confirmedMemories = new Map<string, ConfirmedMemoryRecord>();
  readonly approvalRequests = new Map<string, ApprovalRequestRecord>();

  /** Test seed: registers a thread and its participants (later-phase data). */
  seedThread(friendThreadId: string, accountIds: string[]): void {
    this.friendThreads.set(friendThreadId, { id: friendThreadId });
    for (const accountId of accountIds) {
      this.threadParticipants.push({ friendThreadId, accountId });
    }
  }

  seedThreadMessage(id: string, friendThreadId: string): void {
    this.threadMessages.set(id, { id, friendThreadId });
  }

  private byCreated<T extends { createdAt: Date; id: string }>(
    rows: T[],
  ): T[] {
    return rows.sort((a, b) => {
      const byTime = a.createdAt.getTime() - b.createdAt.getTime();
      return byTime !== 0 ? byTime : a.id.localeCompare(b.id);
    });
  }

  async findAccountById(accountId: string) {
    return this.accounts.get(accountId) ?? null;
  }

  async findAccountByEmail(email: string) {
    for (const account of this.accounts.values()) {
      if (account.email === email) return account;
    }
    return null;
  }

  async upsertAccountForSignIn(record: AccountRecord) {
    for (const account of this.accounts.values()) {
      if (account.externalSubjectId === record.externalSubjectId) {
        return { account, created: false };
      }
    }
    const byEmail = await this.findAccountByEmail(record.email);
    if (byEmail) throw new EmailSubjectMismatchError();
    this.accounts.set(record.id, record);
    return { account: record, created: true };
  }

  async updateAccountProfile(
    accountId: string,
    patch: Parameters<CoreStore["updateAccountProfile"]>[1],
  ) {
    const account = this.accounts.get(accountId);
    if (!account) return null;
    const next: AccountRecord = {
      ...account,
      ...(patch.displayName !== undefined
        ? { displayName: patch.displayName }
        : {}),
      ...(patch.locale !== undefined ? { locale: patch.locale } : {}),
      ...(patch.spendLimitMinor !== undefined
        ? { spendLimitMinor: patch.spendLimitMinor }
        : {}),
      ...(patch.spendCurrency !== undefined
        ? { spendCurrency: patch.spendCurrency }
        : {}),
      ...(patch.updatedAt !== undefined ? { updatedAt: patch.updatedAt } : {}),
    };
    this.accounts.set(accountId, next);
    return next;
  }

  async findPersonalAgentByAccountId(accountId: string) {
    for (const agent of this.personalAgents.values()) {
      if (agent.accountId === accountId) return agent;
    }
    return null;
  }

  async findPersonalAgentById(id: string) {
    return this.personalAgents.get(id) ?? null;
  }

  async ensurePersonalAgent(record: PersonalAgentRecord) {
    const existing = await this.findPersonalAgentByAccountId(record.accountId);
    if (existing) return { agent: existing, created: false };
    this.personalAgents.set(record.id, record);
    return { agent: record, created: true };
  }

  async listFriendshipsForAccount(accountId: string) {
    return this.byCreated(
      [...this.friendships.values()].filter(
        (row) => row.accountAId === accountId || row.accountBId === accountId,
      ),
    );
  }

  async findFriendshipByIdForParty(friendshipId: string, accountId: string) {
    const row = this.friendships.get(friendshipId);
    if (!row) return null;
    return row.accountAId === accountId || row.accountBId === accountId
      ? row
      : null;
  }

  async findFriendshipsBetween(accountAId: string, accountBId: string) {
    return this.byCreated(
      [...this.friendships.values()].filter(
        (row) =>
          (row.accountAId === accountAId && row.accountBId === accountBId) ||
          (row.accountAId === accountBId && row.accountBId === accountAId),
      ),
    );
  }

  async insertFriendship(record: FriendshipRecord) {
    this.friendships.set(record.id, record);
    return record;
  }

  async updateFriendshipForParty(
    friendshipId: string,
    accountId: string,
    patch: Parameters<CoreStore["updateFriendshipForParty"]>[2],
  ) {
    const row = await this.findFriendshipByIdForParty(friendshipId, accountId);
    if (!row) return null;
    const next: FriendshipRecord = {
      ...row,
      ...(patch.accountAConsentStatus !== undefined
        ? { accountAConsentStatus: patch.accountAConsentStatus }
        : {}),
      ...(patch.accountBConsentStatus !== undefined
        ? { accountBConsentStatus: patch.accountBConsentStatus }
        : {}),
      ...(patch.blockedByAccountId !== undefined
        ? { blockedByAccountId: patch.blockedByAccountId }
        : {}),
      status: patch.status,
      updatedAt: patch.updatedAt,
    };
    this.friendships.set(friendshipId, next);
    return next;
  }

  async listFriendGroupsForOwner(ownerAccountId: string) {
    return this.byCreated(
      [...this.friendGroups.values()].filter(
        (row) => row.ownerAccountId === ownerAccountId,
      ),
    );
  }

  async findFriendGroupByIdForOwner(
    friendGroupId: string,
    ownerAccountId: string,
  ) {
    const row = this.friendGroups.get(friendGroupId);
    return row && row.ownerAccountId === ownerAccountId ? row : null;
  }

  async listFriendGroupMembers(friendGroupId: string) {
    return this.byCreated(
      [...this.friendGroupMembers.values()].filter(
        (row) => row.friendGroupId === friendGroupId,
      ),
    );
  }

  async insertFriendGroupWithMembers(
    group: FriendGroupRecord,
    members: FriendGroupMemberRecord[],
  ) {
    this.friendGroups.set(group.id, group);
    for (const member of members) this.friendGroupMembers.set(member.id, member);
    return group;
  }

  async updateFriendGroupForOwner(
    friendGroupId: string,
    ownerAccountId: string,
    patch: Parameters<CoreStore["updateFriendGroupForOwner"]>[2],
  ) {
    const group = await this.findFriendGroupByIdForOwner(
      friendGroupId,
      ownerAccountId,
    );
    if (!group) return null;
    const next: FriendGroupRecord = {
      ...group,
      ...(patch.name !== undefined ? { name: patch.name } : {}),
      updatedAt: patch.updatedAt,
    };
    this.friendGroups.set(friendGroupId, next);
    if (patch.members !== undefined) {
      for (const [id, member] of this.friendGroupMembers) {
        if (member.friendGroupId === friendGroupId) {
          this.friendGroupMembers.delete(id);
        }
      }
      for (const member of patch.members) {
        this.friendGroupMembers.set(member.id, member);
      }
    }
    return next;
  }

  async findFriendThreadById(friendThreadId: string) {
    return this.friendThreads.get(friendThreadId) ?? null;
  }

  async findThreadMessageById(threadMessageId: string) {
    return this.threadMessages.get(threadMessageId) ?? null;
  }

  async isThreadParticipant(friendThreadId: string, accountId: string) {
    return this.threadParticipants.some(
      (row) =>
        row.friendThreadId === friendThreadId && row.accountId === accountId,
    );
  }

  async insertSafetyReportWithAudit(
    report: SafetyReportRecord,
    audit: ActionLogRecord,
  ) {
    this.safetyReports.set(report.id, report);
    this.actionLogEntries.set(audit.id, audit);
    return report;
  }

  async appendActionLogEntry(entry: ActionLogRecord) {
    this.actionLogEntries.set(entry.id, entry);
    return entry;
  }

  async insertAuthSession(record: AuthSessionRecord) {
    this.authSessions.set(record.id, record);
    return record;
  }

  async findAuthSessionByAccessTokenHash(hash: string) {
    for (const session of this.authSessions.values()) {
      if (session.accessTokenHash === hash) return session;
    }
    return null;
  }

  async findAuthSessionByRefreshTokenHash(hash: string) {
    for (const session of this.authSessions.values()) {
      if (session.refreshTokenHash === hash) return session;
    }
    return null;
  }

  async rotateAuthSession(
    previousSessionId: string,
    next: AuthSessionRecord,
    revokedAt: Date,
  ) {
    const previous = this.authSessions.get(previousSessionId);
    if (!previous) return { kind: "not-found" } as const;
    if (previous.revokedAt !== null) {
      return { kind: "already-revoked" } as const;
    }
    this.authSessions.set(previousSessionId, {
      ...previous,
      revokedAt,
      replacedBySessionId: next.id,
    });
    this.authSessions.set(next.id, next);
    return { kind: "rotated", session: next } as const;
  }

  async revokeAuthSessionFamily(familyId: string, revokedAt: Date) {
    for (const [id, session] of this.authSessions) {
      if (session.familyId === familyId && session.revokedAt === null) {
        this.authSessions.set(id, { ...session, revokedAt });
      }
    }
  }

  async insertOwnerSession(record: OwnerSessionRecord) {
    this.ownerSessions.set(record.id, record);
    return record;
  }

  async listOwnerSessionsForAccount(accountId: string) {
    return [...this.ownerSessions.values()]
      .filter((row) => row.accountId === accountId)
      .sort((a, b) => {
        const byActivity = b.updatedAt.getTime() - a.updatedAt.getTime();
        return byActivity !== 0 ? byActivity : b.id.localeCompare(a.id);
      });
  }

  async findOwnerSessionByIdForAccount(
    ownerSessionId: string,
    accountId: string,
  ) {
    const row = this.ownerSessions.get(ownerSessionId);
    return row && row.accountId === accountId ? row : null;
  }

  async touchOwnerSessionForAccount(
    ownerSessionId: string,
    accountId: string,
    updatedAt: Date,
  ) {
    const row = await this.findOwnerSessionByIdForAccount(
      ownerSessionId,
      accountId,
    );
    if (row) this.ownerSessions.set(ownerSessionId, { ...row, updatedAt });
  }

  async insertSessionMessage(record: SessionMessageRecord) {
    this.sessionMessages.set(record.id, record);
    return record;
  }

  async findSessionMessageById(sessionMessageId: string) {
    return this.sessionMessages.get(sessionMessageId) ?? null;
  }

  async listSessionMessagesForSession(
    ownerSessionId: string,
    accountId: string,
  ) {
    const session = await this.findOwnerSessionByIdForAccount(
      ownerSessionId,
      accountId,
    );
    if (!session) return [];
    return this.byCreated(
      [...this.sessionMessages.values()].filter(
        (row) => row.ownerSessionId === ownerSessionId,
      ),
    );
  }

  async searchSessionMessages(
    ownerSessionId: string,
    accountId: string,
    query: string,
  ) {
    const messages = await this.listSessionMessagesForSession(
      ownerSessionId,
      accountId,
    );
    const needle = query.toLowerCase();
    return messages.filter((row) => row.body.toLowerCase().includes(needle));
  }

  async listPolicyRulesForAccount(accountId: string) {
    return this.byCreated(
      [...this.policyRules.values()].filter(
        (row) => row.accountId === accountId,
      ),
    );
  }

  async findPolicyRuleByIdForAccount(policyRuleId: string, accountId: string) {
    const row = this.policyRules.get(policyRuleId);
    return row && row.accountId === accountId ? row : null;
  }

  async insertPolicyRule(record: PolicyRuleRecord) {
    this.policyRules.set(record.id, record);
    return record;
  }

  async updatePolicyRuleForAccount(
    policyRuleId: string,
    accountId: string,
    patch: Parameters<CoreStore["updatePolicyRuleForAccount"]>[2],
  ) {
    const row = await this.findPolicyRuleByIdForAccount(policyRuleId, accountId);
    if (!row) return null;
    const next: PolicyRuleRecord = {
      ...row,
      ...(patch.actionCategory !== undefined
        ? { actionCategory: patch.actionCategory }
        : {}),
      ...(patch.scopeType !== undefined ? { scopeType: patch.scopeType } : {}),
      ...(patch.scopeAccountId !== undefined
        ? { scopeAccountId: patch.scopeAccountId }
        : {}),
      ...(patch.scopeFriendGroupId !== undefined
        ? { scopeFriendGroupId: patch.scopeFriendGroupId }
        : {}),
      ...(patch.effect !== undefined ? { effect: patch.effect } : {}),
      updatedAt: patch.updatedAt,
    };
    this.policyRules.set(policyRuleId, next);
    return next;
  }

  async listFriendGroupsContainingMember(
    ownerAccountId: string,
    memberAccountId: string,
  ) {
    const groupIds = new Set<string>();
    for (const member of this.friendGroupMembers.values()) {
      if (member.memberAccountId === memberAccountId) {
        groupIds.add(member.friendGroupId);
      }
    }
    return this.byCreated(
      [...this.friendGroups.values()].filter(
        (row) => row.ownerAccountId === ownerAccountId && groupIds.has(row.id),
      ),
    );
  }

  async findResponseDesignByAccountId(accountId: string) {
    for (const row of this.responseDesigns.values()) {
      if (row.accountId === accountId) return row;
    }
    return null;
  }

  async upsertResponseDesign(record: ResponseDesignRecord) {
    for (const [id, row] of this.responseDesigns) {
      if (row.personalAgentId === record.personalAgentId) {
        const next = { ...row, instructionText: record.instructionText, updatedAt: record.updatedAt };
        this.responseDesigns.set(id, next);
        return next;
      }
    }
    this.responseDesigns.set(record.id, record);
    return record;
  }

  async listActiveConfirmedMemories(accountId: string) {
    return [...this.confirmedMemories.values()]
      .filter((row) => row.accountId === accountId && row.status === "active")
      .sort((a, b) => {
        const byTime = a.confirmedAt.getTime() - b.confirmedAt.getTime();
        return byTime !== 0 ? byTime : a.id.localeCompare(b.id);
      });
  }

  async findConfirmedMemoryByIdForAccount(
    confirmedMemoryId: string,
    accountId: string,
  ) {
    const row = this.confirmedMemories.get(confirmedMemoryId);
    return row && row.accountId === accountId ? row : null;
  }

  async insertConfirmedMemory(record: ConfirmedMemoryRecord) {
    this.confirmedMemories.set(record.id, record);
    return record;
  }

  async updateConfirmedMemoryForAccount(
    confirmedMemoryId: string,
    accountId: string,
    patch: Parameters<CoreStore["updateConfirmedMemoryForAccount"]>[2],
  ) {
    const row = await this.findConfirmedMemoryByIdForAccount(
      confirmedMemoryId,
      accountId,
    );
    if (!row) return null;
    const next: ConfirmedMemoryRecord = {
      ...row,
      ...(patch.label !== undefined ? { label: patch.label } : {}),
      ...(patch.detailText !== undefined ? { detailText: patch.detailText } : {}),
      ...(patch.status !== undefined ? { status: patch.status } : {}),
      ...(patch.deletedAt !== undefined ? { deletedAt: patch.deletedAt } : {}),
      updatedAt: patch.updatedAt,
    };
    this.confirmedMemories.set(confirmedMemoryId, next);
    return next;
  }

  async listApprovalRequestsForAccount(
    accountId: string,
    status?: Parameters<CoreStore["listApprovalRequestsForAccount"]>[1],
  ) {
    return this.byCreated(
      [...this.approvalRequests.values()].filter(
        (row) =>
          row.accountId === accountId &&
          (status === undefined || row.status === status),
      ),
    );
  }

  async findApprovalRequestByIdForAccount(
    approvalRequestId: string,
    accountId: string,
  ) {
    const row = this.approvalRequests.get(approvalRequestId);
    return row && row.accountId === accountId ? row : null;
  }

  async insertApprovalRequest(record: ApprovalRequestRecord) {
    this.approvalRequests.set(record.id, record);
    return record;
  }

  async recordApprovalDecisionForAccount(
    approvalRequestId: string,
    accountId: string,
    decision: { status: "approved" | "denied"; decidedAt: Date },
    audit: ActionLogRecord,
  ) {
    const row = await this.findApprovalRequestByIdForAccount(
      approvalRequestId,
      accountId,
    );
    if (!row) return { kind: "not-found" } as const;
    if (row.status !== "pending") return { kind: "already-decided" } as const;
    const next: ApprovalRequestRecord = {
      ...row,
      status: decision.status,
      decidedAt: decision.decidedAt,
    };
    this.approvalRequests.set(approvalRequestId, next);
    this.actionLogEntries.set(audit.id, audit);
    return { kind: "recorded", request: next } as const;
  }
}
