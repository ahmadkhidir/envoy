import {
  and,
  asc,
  desc,
  eq,
  gt,
  ilike,
  inArray,
  isNull,
  or,
} from "drizzle-orm";
import type { Database } from "./client.js";
import {
  accounts,
  actionLogEntries,
  approvalRequests,
  authSessions,
  confirmedMemories,
  connectedAccounts,
  connectedActions,
  friendGroupMembers,
  friendGroups,
  friendships,
  ownerSessions,
  personalAgents,
  policyRules,
  responseDesigns,
  safetyReports,
  sessionMessages,
  threadMessages,
  threadParticipants,
  friendThreads,
} from "./schema.js";
import {
  EmailSubjectMismatchError,
  type ActionLogRecord,
  type ConnectedAccountRecord,
  type ConnectedActionRecord,
  type CoreStore,
  type FriendshipPatch,
  type RotateSessionResult,
} from "../modules/core/repository.js";
import type {
  ThreadMessageRecord,
  ThreadParticipantRecord,
} from "../modules/core/repository.js";

/**
 * Relational Store implementation of the Core seam. Owner scoping lives
 * in each query's own predicate (see repository.ts). Multi-record writes
 * that must land together — group plus members, safety report plus its
 * audit entry, session rotation — run in one transaction.
 */
export function createDrizzleCoreStore(database: Database): CoreStore {
  const db = database.db;

  return {
    async findAccountById(accountId) {
      const [row] = await db
        .select()
        .from(accounts)
        .where(eq(accounts.id, accountId))
        .limit(1);
      return row ?? null;
    },

    async findAccountByEmail(email) {
      const [row] = await db
        .select()
        .from(accounts)
        .where(eq(accounts.email, email))
        .limit(1);
      return row ?? null;
    },

    async upsertAccountForSignIn(record) {
      const inserted = await db
        .insert(accounts)
        .values(record)
        .onConflictDoNothing()
        .returning();
      if (inserted[0]) return { account: inserted[0], created: true };
      const [bySubject] = await db
        .select()
        .from(accounts)
        .where(eq(accounts.externalSubjectId, record.externalSubjectId))
        .limit(1);
      if (bySubject) return { account: bySubject, created: false };
      const [byEmail] = await db
        .select()
        .from(accounts)
        .where(eq(accounts.email, record.email))
        .limit(1);
      if (byEmail) throw new EmailSubjectMismatchError();
      throw new Error("account sign-in upsert lost a concurrent insert");
    },

    async updateAccountProfile(accountId, patch) {
      const [row] = await db
        .update(accounts)
        .set({ ...patch })
        .where(eq(accounts.id, accountId))
        .returning();
      return row ?? null;
    },

    async findPersonalAgentByAccountId(accountId) {
      const [row] = await db
        .select()
        .from(personalAgents)
        .where(eq(personalAgents.accountId, accountId))
        .limit(1);
      return row ?? null;
    },

    async findPersonalAgentById(id) {
      const [row] = await db
        .select()
        .from(personalAgents)
        .where(eq(personalAgents.id, id))
        .limit(1);
      return row ?? null;
    },

    async findPersonalAgentOwnerDisplayName(personalAgentId, ownerAccountId) {
      const [row] = await db
        .select({ displayName: accounts.displayName })
        .from(personalAgents)
        .innerJoin(accounts, eq(accounts.id, personalAgents.accountId))
        .where(
          and(
            eq(personalAgents.id, personalAgentId),
            eq(accounts.id, ownerAccountId),
          ),
        )
        .limit(1);
      return row?.displayName ?? null;
    },

    async ensurePersonalAgent(record) {
      const inserted = await db
        .insert(personalAgents)
        .values(record)
        .onConflictDoNothing({ target: personalAgents.accountId })
        .returning();
      if (inserted[0]) return { agent: inserted[0], created: true };
      const existing = await db
        .select()
        .from(personalAgents)
        .where(eq(personalAgents.accountId, record.accountId))
        .limit(1);
      if (!existing[0]) {
        throw new Error("personal-agent provisioning lost a concurrent insert");
      }
      return { agent: existing[0], created: false };
    },

    async listFriendshipsForAccount(accountId) {
      return db
        .select()
        .from(friendships)
        .where(
          or(
            eq(friendships.accountAId, accountId),
            eq(friendships.accountBId, accountId),
          ),
        )
        .orderBy(asc(friendships.createdAt), asc(friendships.id));
    },

    async findFriendshipByIdForParty(friendshipId, accountId) {
      const [row] = await db
        .select()
        .from(friendships)
        .where(
          and(
            eq(friendships.id, friendshipId),
            or(
              eq(friendships.accountAId, accountId),
              eq(friendships.accountBId, accountId),
            ),
          ),
        )
        .limit(1);
      return row ?? null;
    },

    async findFriendshipsBetween(accountAId, accountBId) {
      return db
        .select()
        .from(friendships)
        .where(
          or(
            and(
              eq(friendships.accountAId, accountAId),
              eq(friendships.accountBId, accountBId),
            ),
            and(
              eq(friendships.accountAId, accountBId),
              eq(friendships.accountBId, accountAId),
            ),
          ),
        )
        .orderBy(asc(friendships.createdAt), asc(friendships.id));
    },

    async insertFriendship(record) {
      const [row] = await db.insert(friendships).values(record).returning();
      return row as typeof record;
    },

    async updateFriendshipForParty(friendshipId, accountId, patch) {
      const party = or(
        eq(friendships.accountAId, accountId),
        eq(friendships.accountBId, accountId),
      );
      const [row] = await db
        .update(friendships)
        .set({ ...patch } satisfies FriendshipPatch)
        .where(and(eq(friendships.id, friendshipId), party))
        .returning();
      return row ?? null;
    },

    async listFriendGroupsForOwner(ownerAccountId) {
      return db
        .select()
        .from(friendGroups)
        .where(eq(friendGroups.ownerAccountId, ownerAccountId))
        .orderBy(asc(friendGroups.createdAt), asc(friendGroups.id));
    },

    async findFriendGroupByIdForOwner(friendGroupId, ownerAccountId) {
      const [row] = await db
        .select()
        .from(friendGroups)
        .where(
          and(
            eq(friendGroups.id, friendGroupId),
            eq(friendGroups.ownerAccountId, ownerAccountId),
          ),
        )
        .limit(1);
      return row ?? null;
    },

    async listFriendGroupMembers(friendGroupId) {
      return db
        .select()
        .from(friendGroupMembers)
        .where(eq(friendGroupMembers.friendGroupId, friendGroupId))
        .orderBy(asc(friendGroupMembers.createdAt), asc(friendGroupMembers.id));
    },

    async insertFriendGroupWithMembers(group, members) {
      return db.transaction(async (tx) => {
        await tx.insert(friendGroups).values(group);
        if (members.length > 0) {
          await tx.insert(friendGroupMembers).values(members);
        }
        return group;
      });
    },

    async updateFriendGroupForOwner(friendGroupId, ownerAccountId, patch) {
      return db.transaction(async (tx) => {
        const [group] = await tx
          .select()
          .from(friendGroups)
          .where(
            and(
              eq(friendGroups.id, friendGroupId),
              eq(friendGroups.ownerAccountId, ownerAccountId),
            ),
          )
          .limit(1);
        if (!group) return null;
        const nextName = patch.name ?? group.name;
        await tx
          .update(friendGroups)
          .set({ name: nextName, updatedAt: patch.updatedAt })
          .where(eq(friendGroups.id, friendGroupId));
        if (patch.members !== undefined) {
          await tx
            .delete(friendGroupMembers)
            .where(eq(friendGroupMembers.friendGroupId, friendGroupId));
          if (patch.members.length > 0) {
            await tx.insert(friendGroupMembers).values(patch.members);
          }
        }
        return { ...group, name: nextName, updatedAt: patch.updatedAt };
      });
    },

    async findFriendThreadById(friendThreadId) {
      const [row] = await db
        .select()
        .from(friendThreads)
        .where(eq(friendThreads.id, friendThreadId))
        .limit(1);
      return row ?? null;
    },

    async findThreadMessageById(threadMessageId) {
      const [row] = await db
        .select()
        .from(threadMessages)
        .where(eq(threadMessages.id, threadMessageId))
        .limit(1);
      return row ?? null;
    },

    async isThreadParticipant(friendThreadId, accountId) {
      const [row] = await db
        .select({ id: threadParticipants.id })
        .from(threadParticipants)
        .where(
          and(
            eq(threadParticipants.friendThreadId, friendThreadId),
            eq(threadParticipants.accountId, accountId),
          ),
        )
        .limit(1);
      return row !== undefined;
    },

    async insertFriendThreadWithParticipants(thread, participants, audit) {
      return db.transaction(async (tx) => {
        await tx.insert(friendThreads).values(thread);
        if (participants.length > 0) {
          await tx.insert(threadParticipants).values(participants);
        }
        if (audit) await tx.insert(actionLogEntries).values(audit);
        return thread;
      });
    },

    async updateFriendThread(friendThreadId, patch) {
      const [row] = await db
        .update(friendThreads)
        .set({
          ...(patch.status !== undefined ? { status: patch.status } : {}),
          ...(patch.negotiationStatus !== undefined
            ? { negotiationStatus: patch.negotiationStatus }
            : {}),
          updatedAt: patch.updatedAt,
        })
        .where(eq(friendThreads.id, friendThreadId))
        .returning();
      return row ?? null;
    },

    async updateFriendThreadForParticipant(
      friendThreadId,
      accountId,
      patch,
    ) {
      return db.transaction(async (tx) => {
        const [participant] = await tx
          .select({ id: threadParticipants.id })
          .from(threadParticipants)
          .where(
            and(
              eq(threadParticipants.friendThreadId, friendThreadId),
              eq(threadParticipants.accountId, accountId),
            ),
          )
          .limit(1);
        if (!participant) return null;
        const [row] = await tx
          .update(friendThreads)
          .set({
            ...(patch.status !== undefined ? { status: patch.status } : {}),
            ...(patch.negotiationStatus !== undefined
              ? { negotiationStatus: patch.negotiationStatus }
              : {}),
            updatedAt: patch.updatedAt,
          })
          .where(eq(friendThreads.id, friendThreadId))
          .returning();
        return row ?? null;
      });
    },

    async listFriendThreadsForAccount(accountId) {
      const rows = await db
        .select()
        .from(friendThreads)
        .innerJoin(
          threadParticipants,
          and(
            eq(threadParticipants.friendThreadId, friendThreads.id),
            eq(threadParticipants.accountId, accountId),
            inArray(threadParticipants.joiningStatus, [
              "invited",
              "confirmed",
            ]),
          ),
        )
        .orderBy(asc(friendThreads.createdAt), asc(friendThreads.id));
      return rows.map((row) => row.friend_threads);
    },

    async findFriendThreadForAccount(friendThreadId, accountId) {
      const [row] = await db
        .select()
        .from(friendThreads)
        .innerJoin(
          threadParticipants,
          and(
            eq(threadParticipants.friendThreadId, friendThreads.id),
            eq(threadParticipants.accountId, accountId),
          ),
        )
        .where(eq(friendThreads.id, friendThreadId))
        .limit(1);
      return row?.friend_threads ?? null;
    },

    async listThreadParticipants(friendThreadId) {
      return db
        .select()
        .from(threadParticipants)
        .where(eq(threadParticipants.friendThreadId, friendThreadId))
        .orderBy(
          asc(threadParticipants.createdAt),
          asc(threadParticipants.id),
        );
    },

    async listThreadParticipantsForAccount(friendThreadId, accountId) {
      const [actor] = await db
        .select({ id: threadParticipants.id })
        .from(threadParticipants)
        .where(
          and(
            eq(threadParticipants.friendThreadId, friendThreadId),
            eq(threadParticipants.accountId, accountId),
          ),
        )
        .limit(1);
      if (!actor) return null;
      return db
        .select()
        .from(threadParticipants)
        .where(eq(threadParticipants.friendThreadId, friendThreadId))
        .orderBy(
          asc(threadParticipants.createdAt),
          asc(threadParticipants.id),
        );
    },

    async findThreadParticipantForAccount(friendThreadId, accountId) {
      const [row] = await db
        .select()
        .from(threadParticipants)
        .where(
          and(
            eq(threadParticipants.friendThreadId, friendThreadId),
            eq(threadParticipants.accountId, accountId),
          ),
        )
        .limit(1);
      return row ?? null;
    },

    async insertThreadParticipant(record) {
      const [row] = await db
        .insert(threadParticipants)
        .values(record)
        .returning();
      return row as ThreadParticipantRecord;
    },

    async insertThreadParticipantWithAudit(record, audit, threadPatch) {
      return db.transaction(async (tx) => {
        await tx.insert(threadParticipants).values(record);
        if (threadPatch) {
          await tx
            .update(friendThreads)
            .set({
              ...(threadPatch.status !== undefined
                ? { status: threadPatch.status }
                : {}),
              ...(threadPatch.negotiationStatus !== undefined
                ? { negotiationStatus: threadPatch.negotiationStatus }
                : {}),
              updatedAt: threadPatch.updatedAt,
            })
            .where(eq(friendThreads.id, record.friendThreadId));
        }
        await tx.insert(actionLogEntries).values(audit);
        return record;
      });
    },

    async updateThreadParticipantForAccount(
      friendThreadId,
      accountId,
      patch,
    ) {
      const [row] = await db
        .update(threadParticipants)
        .set({
          ...(patch.joiningStatus !== undefined
            ? { joiningStatus: patch.joiningStatus }
            : {}),
          ...(patch.controlMode !== undefined
            ? { controlMode: patch.controlMode }
            : {}),
          ...(patch.confirmedAt !== undefined
            ? { confirmedAt: patch.confirmedAt }
            : {}),
          updatedAt: patch.updatedAt,
        })
        .where(
          and(
            eq(threadParticipants.friendThreadId, friendThreadId),
            eq(threadParticipants.accountId, accountId),
          ),
        )
        .returning();
      return row ?? null;
    },

    async updateThreadParticipantForAccountWithAudit(
      friendThreadId,
      accountId,
      patch,
      audit,
      threadPatch,
    ) {
      return db.transaction(async (tx) => {
        const [row] = await tx
          .update(threadParticipants)
          .set({
            ...(patch.joiningStatus !== undefined
              ? { joiningStatus: patch.joiningStatus }
              : {}),
            ...(patch.controlMode !== undefined
              ? { controlMode: patch.controlMode }
              : {}),
            ...(patch.confirmedAt !== undefined
              ? { confirmedAt: patch.confirmedAt }
              : {}),
            updatedAt: patch.updatedAt,
          })
          .where(
            and(
              eq(threadParticipants.friendThreadId, friendThreadId),
              eq(threadParticipants.accountId, accountId),
            ),
          )
          .returning();
        if (!row) return null;
        if (threadPatch) {
          await tx
            .update(friendThreads)
            .set({
              ...(threadPatch.status !== undefined
                ? { status: threadPatch.status }
                : {}),
              ...(threadPatch.negotiationStatus !== undefined
                ? { negotiationStatus: threadPatch.negotiationStatus }
                : {}),
              updatedAt: threadPatch.updatedAt,
            })
            .where(eq(friendThreads.id, friendThreadId));
        }
        if (audit) await tx.insert(actionLogEntries).values(audit);
        return row as ThreadParticipantRecord;
      });
    },

    async listThreadMessages(friendThreadId) {
      return db
        .select()
        .from(threadMessages)
        .where(eq(threadMessages.friendThreadId, friendThreadId))
        .orderBy(asc(threadMessages.createdAt), asc(threadMessages.id));
    },

    async listThreadMessagesForAccount(friendThreadId, accountId) {
      const [actor] = await db
        .select()
        .from(threadParticipants)
        .where(
          and(
            eq(threadParticipants.friendThreadId, friendThreadId),
            eq(threadParticipants.accountId, accountId),
          ),
        )
        .limit(1);
      if (!actor) return null;
      if (actor.confirmedAt === null) return [];
      return db
        .select()
        .from(threadMessages)
        .where(
          and(
            eq(threadMessages.friendThreadId, friendThreadId),
            gt(threadMessages.createdAt, actor.confirmedAt),
          ),
        )
        .orderBy(asc(threadMessages.createdAt), asc(threadMessages.id));
    },

    async insertThreadMessage(record) {
      const [row] = await db
        .insert(threadMessages)
        .values(record)
        .returning();
      return row as ThreadMessageRecord;
    },

    async findApprovalRequestById(approvalRequestId) {
      const [row] = await db
        .select()
        .from(approvalRequests)
        .where(eq(approvalRequests.id, approvalRequestId))
        .limit(1);
      return row ?? null;
    },

    async insertSafetyReportWithAudit(report, audit) {
      return db.transaction(async (tx) => {
        await tx.insert(safetyReports).values(report);
        await tx.insert(actionLogEntries).values(audit);
        return report;
      });
    },

    async appendActionLogEntry(entry) {
      const [row] = await db
        .insert(actionLogEntries)
        .values(entry)
        .returning();
      return row as typeof entry;
    },

    async findActionLogEntryById(entryId) {
      const [row] = await db
        .select()
        .from(actionLogEntries)
        .where(eq(actionLogEntries.id, entryId))
        .limit(1);
      return row ?? null;
    },

    async insertAuthSession(record) {
      const [row] = await db.insert(authSessions).values(record).returning();
      return row as typeof record;
    },

    async findAuthSessionByAccessTokenHash(hash) {
      const [row] = await db
        .select()
        .from(authSessions)
        .where(eq(authSessions.accessTokenHash, hash))
        .limit(1);
      return row ?? null;
    },

    async findAuthSessionByRefreshTokenHash(hash) {
      const [row] = await db
        .select()
        .from(authSessions)
        .where(eq(authSessions.refreshTokenHash, hash))
        .limit(1);
      return row ?? null;
    },

    async rotateAuthSession(previousSessionId, next, revokedAt) {
      return db.transaction(async (tx) => {
        const [previous] = await tx
          .select()
          .from(authSessions)
          .where(eq(authSessions.id, previousSessionId))
          .limit(1);
        if (!previous) return { kind: "not-found" } satisfies RotateSessionResult;
        const revoked = await tx
          .update(authSessions)
          .set({ revokedAt, replacedBySessionId: next.id })
          .where(
            and(
              eq(authSessions.id, previousSessionId),
              isNull(authSessions.revokedAt),
            ),
          )
          .returning({ id: authSessions.id });
        if (revoked.length === 0) {
          return { kind: "already-revoked" } satisfies RotateSessionResult;
        }
        await tx.insert(authSessions).values(next);
        return { kind: "rotated", session: next } satisfies RotateSessionResult;
      });
    },

    async revokeAuthSessionFamily(familyId, revokedAt) {
      await db
        .update(authSessions)
        .set({ revokedAt })
        .where(
          and(
            eq(authSessions.familyId, familyId),
            isNull(authSessions.revokedAt),
          ),
        );
    },

    async insertOwnerSession(record) {
      const [row] = await db.insert(ownerSessions).values(record).returning();
      return row as typeof record;
    },

    async listOwnerSessionsForAccount(accountId) {
      return db
        .select()
        .from(ownerSessions)
        .where(eq(ownerSessions.accountId, accountId))
        .orderBy(desc(ownerSessions.updatedAt), desc(ownerSessions.id));
    },

    async findOwnerSessionByIdForAccount(ownerSessionId, accountId) {
      const [row] = await db
        .select()
        .from(ownerSessions)
        .where(
          and(
            eq(ownerSessions.id, ownerSessionId),
            eq(ownerSessions.accountId, accountId),
          ),
        )
        .limit(1);
      return row ?? null;
    },

    async touchOwnerSessionForAccount(ownerSessionId, accountId, updatedAt) {
      await db
        .update(ownerSessions)
        .set({ updatedAt })
        .where(
          and(
            eq(ownerSessions.id, ownerSessionId),
            eq(ownerSessions.accountId, accountId),
          ),
        );
    },

    async insertSessionMessage(record) {
      const [row] = await db
        .insert(sessionMessages)
        .values(record)
        .returning();
      return row as typeof record;
    },

    async findSessionMessageById(sessionMessageId) {
      const [row] = await db
        .select()
        .from(sessionMessages)
        .where(eq(sessionMessages.id, sessionMessageId))
        .limit(1);
      return row ?? null;
    },

    async listSessionMessagesForSession(ownerSessionId, accountId) {
      const rows = await db
        .select()
        .from(sessionMessages)
        .innerJoin(
          ownerSessions,
          and(
            eq(ownerSessions.id, sessionMessages.ownerSessionId),
            eq(ownerSessions.accountId, accountId),
          ),
        )
        .where(eq(sessionMessages.ownerSessionId, ownerSessionId))
        .orderBy(asc(sessionMessages.createdAt), asc(sessionMessages.id));
      return rows.map((row) => row.session_messages);
    },

    async searchSessionMessages(ownerSessionId, accountId, query) {
      const escaped = query.replace(/\\/g, "\\\\").replace(/%/g, "\\%").replace(/_/g, "\\_");
      const rows = await db
        .select()
        .from(sessionMessages)
        .innerJoin(
          ownerSessions,
          and(
            eq(ownerSessions.id, sessionMessages.ownerSessionId),
            eq(ownerSessions.accountId, accountId),
          ),
        )
        .where(
          and(
            eq(sessionMessages.ownerSessionId, ownerSessionId),
            ilike(sessionMessages.body, `%${escaped}%`),
          ),
        )
        .orderBy(asc(sessionMessages.createdAt), asc(sessionMessages.id));
      return rows.map((row) => row.session_messages);
    },

    async listPolicyRulesForAccount(accountId) {
      return db
        .select()
        .from(policyRules)
        .where(eq(policyRules.accountId, accountId))
        .orderBy(asc(policyRules.createdAt), asc(policyRules.id));
    },

    async findPolicyRuleByIdForAccount(policyRuleId, accountId) {
      const [row] = await db
        .select()
        .from(policyRules)
        .where(
          and(eq(policyRules.id, policyRuleId), eq(policyRules.accountId, accountId)),
        )
        .limit(1);
      return row ?? null;
    },

    async insertPolicyRule(record) {
      const [row] = await db.insert(policyRules).values(record).returning();
      return row as typeof record;
    },

    async updatePolicyRuleForAccount(policyRuleId, accountId, patch) {
      const [row] = await db
        .update(policyRules)
        .set({ ...patch })
        .where(
          and(eq(policyRules.id, policyRuleId), eq(policyRules.accountId, accountId)),
        )
        .returning();
      return row ?? null;
    },

    async listFriendGroupsContainingMember(ownerAccountId, memberAccountId) {
      const rows = await db
        .select()
        .from(friendGroups)
        .innerJoin(
          friendGroupMembers,
          and(
            eq(friendGroupMembers.friendGroupId, friendGroups.id),
            eq(friendGroupMembers.memberAccountId, memberAccountId),
          ),
        )
        .where(eq(friendGroups.ownerAccountId, ownerAccountId))
        .orderBy(asc(friendGroups.createdAt), asc(friendGroups.id));
      return rows.map((row) => row.friend_groups);
    },

    async findResponseDesignByAccountId(accountId) {
      const [row] = await db
        .select()
        .from(responseDesigns)
        .where(eq(responseDesigns.accountId, accountId))
        .limit(1);
      return row ?? null;
    },

    async upsertResponseDesign(record) {
      const [row] = await db
        .insert(responseDesigns)
        .values(record)
        .onConflictDoUpdate({
          target: responseDesigns.personalAgentId,
          set: {
            instructionText: record.instructionText,
            updatedAt: record.updatedAt,
          },
        })
        .returning();
      return row as typeof record;
    },

    async listActiveConfirmedMemories(accountId) {
      return db
        .select()
        .from(confirmedMemories)
        .where(
          and(
            eq(confirmedMemories.accountId, accountId),
            eq(confirmedMemories.status, "active"),
          ),
        )
        .orderBy(asc(confirmedMemories.confirmedAt), asc(confirmedMemories.id));
    },

    async findConfirmedMemoryByIdForAccount(confirmedMemoryId, accountId) {
      const [row] = await db
        .select()
        .from(confirmedMemories)
        .where(
          and(
            eq(confirmedMemories.id, confirmedMemoryId),
            eq(confirmedMemories.accountId, accountId),
          ),
        )
        .limit(1);
      return row ?? null;
    },

    async insertConfirmedMemory(record) {
      const [row] = await db
        .insert(confirmedMemories)
        .values(record)
        .returning();
      return row as typeof record;
    },

    async updateConfirmedMemoryForAccount(confirmedMemoryId, accountId, patch) {
      const [row] = await db
        .update(confirmedMemories)
        .set({ ...patch })
        .where(
          and(
            eq(confirmedMemories.id, confirmedMemoryId),
            eq(confirmedMemories.accountId, accountId),
          ),
        )
        .returning();
      return row ?? null;
    },

    async listApprovalRequestsForAccount(accountId, status) {
      return db
        .select()
        .from(approvalRequests)
        .where(
          status === undefined
            ? eq(approvalRequests.accountId, accountId)
            : and(
                eq(approvalRequests.accountId, accountId),
                eq(approvalRequests.status, status),
              ),
        )
        .orderBy(asc(approvalRequests.createdAt), asc(approvalRequests.id));
    },

    async findApprovalRequestByIdForAccount(approvalRequestId, accountId) {
      const [row] = await db
        .select()
        .from(approvalRequests)
        .where(
          and(
            eq(approvalRequests.id, approvalRequestId),
            eq(approvalRequests.accountId, accountId),
          ),
        )
        .limit(1);
      return row ?? null;
    },

    async insertApprovalRequest(record) {
      const [row] = await db
        .insert(approvalRequests)
        .values(record)
        .returning();
      return row as typeof record;
    },

    async recordApprovalDecisionForAccount(
      approvalRequestId,
      accountId,
      decision,
      audit,
    ) {
      return db.transaction(async (tx) => {
        const [row] = await tx
          .update(approvalRequests)
          .set({ status: decision.status, decidedAt: decision.decidedAt })
          .where(
            and(
              eq(approvalRequests.id, approvalRequestId),
              eq(approvalRequests.accountId, accountId),
              eq(approvalRequests.status, "pending"),
            ),
          )
          .returning();
        if (!row) {
          const [existing] = await tx
            .select({ id: approvalRequests.id })
            .from(approvalRequests)
            .where(
              and(
                eq(approvalRequests.id, approvalRequestId),
                eq(approvalRequests.accountId, accountId),
              ),
            )
            .limit(1);
          return existing
            ? ({ kind: "already-decided" } as const)
            : ({ kind: "not-found" } as const);
        }
        await tx.insert(actionLogEntries).values(audit);
        return { kind: "recorded", request: row } as const;
      });
    },

    async listConnectedAccountsForAccount(accountId) {
      return db
        .select()
        .from(connectedAccounts)
        .where(eq(connectedAccounts.accountId, accountId))
        .orderBy(
          asc(connectedAccounts.connectedAt),
          asc(connectedAccounts.id),
        ) as Promise<ConnectedAccountRecord[]>;
    },

    async findConnectedAccountByIdForAccount(connectedAccountId, accountId) {
      const [row] = await db
        .select()
        .from(connectedAccounts)
        .where(
          and(
            eq(connectedAccounts.id, connectedAccountId),
            eq(connectedAccounts.accountId, accountId),
          ),
        )
        .limit(1);
      return (row as ConnectedAccountRecord | undefined) ?? null;
    },

    async insertConnectedAccount(record) {
      const [row] = await db
        .insert(connectedAccounts)
        .values(record)
        .returning();
      return row as ConnectedAccountRecord;
    },

    async updateConnectedAccountForAccount(connectedAccountId, accountId, patch) {
      const [row] = await db
        .update(connectedAccounts)
        .set({ ...patch })
        .where(
          and(
            eq(connectedAccounts.id, connectedAccountId),
            eq(connectedAccounts.accountId, accountId),
          ),
        )
        .returning();
      return (row as ConnectedAccountRecord | undefined) ?? null;
    },

    async listConnectedActionsForAccount(accountId) {
      const rows = await db
        .select({ action: connectedActions })
        .from(connectedActions)
        .innerJoin(
          connectedAccounts,
          eq(connectedAccounts.id, connectedActions.connectedAccountId),
        )
        .where(eq(connectedAccounts.accountId, accountId))
        .orderBy(
          asc(connectedActions.createdAt),
          asc(connectedActions.id),
        );
      return rows.map((row) => row.action as ConnectedActionRecord);
    },

    async findConnectedActionByIdForAccount(connectedActionId, accountId) {
      const [row] = await db
        .select({ action: connectedActions })
        .from(connectedActions)
        .innerJoin(
          connectedAccounts,
          eq(connectedAccounts.id, connectedActions.connectedAccountId),
        )
        .where(
          and(
            eq(connectedActions.id, connectedActionId),
            eq(connectedAccounts.accountId, accountId),
          ),
        )
        .limit(1);
      return (row?.action as ConnectedActionRecord | undefined) ?? null;
    },

    async findConnectedActionById(connectedActionId) {
      const [row] = await db
        .select()
        .from(connectedActions)
        .where(eq(connectedActions.id, connectedActionId))
        .limit(1);
      return (row as ConnectedActionRecord | undefined) ?? null;
    },

    async findConnectedActionByIdempotencyKey(idempotencyKey) {
      const [row] = await db
        .select()
        .from(connectedActions)
        .where(eq(connectedActions.idempotencyKey, idempotencyKey))
        .limit(1);
      return (row as ConnectedActionRecord | undefined) ?? null;
    },

    async insertConnectedActionIfAbsent(record) {
      const inserted = await db
        .insert(connectedActions)
        .values(record)
        .onConflictDoNothing({ target: connectedActions.idempotencyKey })
        .returning();
      if (inserted[0]) {
        return {
          action: inserted[0] as ConnectedActionRecord,
          created: true,
        };
      }
      const [existing] = await db
        .select()
        .from(connectedActions)
        .where(eq(connectedActions.idempotencyKey, record.idempotencyKey))
        .limit(1);
      if (!existing) {
        throw new Error("connected action idempotency insert lost a race");
      }
      return { action: existing as ConnectedActionRecord, created: false };
    },

    async updateConnectedActionForAccount(connectedActionId, accountId, patch) {
      return db.transaction(async (tx) => {
        const [owned] = await tx
          .select({ id: connectedActions.id })
          .from(connectedActions)
          .innerJoin(
            connectedAccounts,
            eq(connectedAccounts.id, connectedActions.connectedAccountId),
          )
          .where(
            and(
              eq(connectedActions.id, connectedActionId),
              eq(connectedAccounts.accountId, accountId),
            ),
          )
          .limit(1);
        if (!owned) return null;
        const [row] = await tx
          .update(connectedActions)
          .set({ ...patch })
          .where(eq(connectedActions.id, connectedActionId))
          .returning();
        return (row as ConnectedActionRecord | undefined) ?? null;
      });
    },

    async listActionLogEntriesForAccount(accountId) {
      const rows = await db
        .select()
        .from(actionLogEntries)
        .where(eq(actionLogEntries.accountId, accountId))
        .orderBy(desc(actionLogEntries.createdAt), desc(actionLogEntries.id));
      return rows as unknown as ActionLogRecord[];
    },

    async findActionLogEntryByIdForAccount(entryId, accountId) {
      const [row] = await db
        .select()
        .from(actionLogEntries)
        .where(
          and(
            eq(actionLogEntries.id, entryId),
            eq(actionLogEntries.accountId, accountId),
          ),
        )
        .limit(1);
      return (row as unknown as ActionLogRecord | undefined) ?? null;
    },
  };
}
