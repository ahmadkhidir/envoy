import {
  index,
  integer,
  pgEnum,
  pgTable,
  text,
  timestamp,
  unique,
  varchar,
  type AnyPgColumn,
} from "drizzle-orm/pg-core";

/**
 * Drizzle schema mirroring the 19 entities in docs/Envoy/schema.md and
 * .contracts/schemas/: column names, nullability (required vs optional),
 * enum value sets, and length caps come from those schemas; nothing here
 * renames or adds an owner-scoped field. Credential values never appear:
 * ConnectedAccount holds only secretReference (Secrets Store, NFR-015).
 * Uniqueness is applied only where an entity declares an exactly-one or
 * one-membership rule, an identity lookup (Account), or an idempotency key
 * (ConnectedAction). The one addition beyond the 19 entities is the
 * transport-only auth_sessions table below: rotating, revocable Envoy
 * sessions (NFR-017) are wire state, not a product entity, so no contract
 * projects it and only token hashes are stored.
 */

const createdAt = () =>
  timestamp("created_at", { withTimezone: true }).notNull().defaultNow();
const updatedAt = () =>
  timestamp("updated_at", { withTimezone: true }).notNull().defaultNow();

export const accountStatusEnum = pgEnum("account_status", [
  "active",
  "deactivated",
  "deleted",
]);
export const personalAgentStatusEnum = pgEnum("personal_agent_status", [
  "active",
  "paused",
  "suspended",
]);
export const consentStatusEnum = pgEnum("consent_status", [
  "pending",
  "consented",
  "declined",
  "withdrawn",
]);
export const friendshipStatusEnum = pgEnum("friendship_status", [
  "pending",
  "active",
  "blocked",
  "withdrawn",
]);
export const ownerSessionStatusEnum = pgEnum("owner_session_status", [
  "active",
  "closed",
]);
export const senderKindEnum = pgEnum("sender_kind", ["owner", "personalAgent"]);
export const friendThreadStatusEnum = pgEnum("friend_thread_status", [
  "pending",
  "active",
  "closed",
]);
export const negotiationStatusEnum = pgEnum("negotiation_status", [
  "proposed",
  "confirmed",
  "needsApproval",
  "blocked",
]);
export const joiningStatusEnum = pgEnum("joining_status", [
  "invited",
  "confirmed",
  "declined",
  "left",
  "blocked",
]);
export const controlModeEnum = pgEnum("control_mode", [
  "agentActive",
  "ownerTakeover",
]);
export const actionCategoryEnum = pgEnum("action_category", [
  "messaging",
  "scheduling",
  "dataSharing",
  "purchases",
]);
export const scopeTypeEnum = pgEnum("scope_type", [
  "friend",
  "friendGroup",
  "allFriends",
]);
export const policyEffectEnum = pgEnum("policy_effect", [
  "allow",
  "deny",
  "approvalRequired",
]);
export const approvalActionTypeEnum = pgEnum("approval_action_type", [
  "email",
  "calendar",
  "purchase",
  "contract",
  "other",
]);
export const approvalStatusEnum = pgEnum("approval_status", [
  "pending",
  "approved",
  "denied",
]);
export const approvalReasonEnum = pgEnum("approval_reason", [
  "highRisk",
  "overSpendLimit",
  "contract",
]);
export const connectedProviderEnum = pgEnum("connected_provider", [
  "google",
  "microsoft",
]);
export const connectedAccountStatusEnum = pgEnum("connected_account_status", [
  "connected",
  "revoked",
  "expired",
]);
export const connectedActionTypeEnum = pgEnum("connected_action_type", [
  "emailSend",
  "calendarCreate",
  "calendarUpdate",
  "purchase",
  "other",
]);
export const connectedActionStatusEnum = pgEnum("connected_action_status", [
  "proposed",
  "executed",
  "failed",
  "denied",
  "unknown",
]);
export const actorKindEnum = pgEnum("actor_kind", [
  "personalAgent",
  "owner",
  "system",
  "support",
]);
export const actionLogOutcomeEnum = pgEnum("action_log_outcome", [
  "completed",
  "denied",
  "failed",
  "approvalRequired",
  "undone",
  "undoUnavailable",
  "recorded",
]);
export const undoStatusEnum = pgEnum("undo_status", [
  "notApplicable",
  "available",
  "undone",
  "unavailable",
  "failed",
]);
export const confirmedMemoryStatusEnum = pgEnum("confirmed_memory_status", [
  "active",
  "deleted",
]);
export const safetyReasonCodeEnum = pgEnum("safety_reason_code", [
  "impersonation",
  "unwantedContact",
  "harmfulContent",
  "spam",
  "other",
]);
export const safetyReportStatusEnum = pgEnum("safety_report_status", [
  "open",
  "actioned",
  "dismissed",
]);

/** Account — one owner account; creates exactly one PersonalAgent (FEAT-001). */
export const accounts = pgTable(
  "accounts",
  {
    id: text("id").primaryKey(),
    externalSubjectId: text("external_subject_id").notNull().unique(),
    email: text("email").notNull().unique(),
    displayName: varchar("display_name", { length: 100 }).notNull(),
    status: accountStatusEnum("status").notNull(),
    locale: varchar("locale", { length: 20 }).notNull(),
    spendLimitMinor: integer("spend_limit_minor"),
    spendCurrency: varchar("spend_currency", { length: 3 }),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
);

/** PersonalAgent — exactly one per account. */
export const personalAgents = pgTable(
  "personal_agents",
  {
    id: text("id").primaryKey(),
    accountId: text("account_id")
      .notNull()
      .references(() => accounts.id),
    status: personalAgentStatusEnum("status").notNull(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (table) => [unique("personal_agents_account_id_unique").on(table.accountId)],
);

/** Friendship — mutual-friend relationship with per-side consent (FEAT-002). */
export const friendships = pgTable("friendships", {
  id: text("id").primaryKey(),
  accountAId: text("account_a_id")
    .notNull()
    .references(() => accounts.id),
  accountBId: text("account_b_id")
    .notNull()
    .references(() => accounts.id),
  accountAConsentStatus: consentStatusEnum("account_a_consent_status").notNull(),
  accountBConsentStatus: consentStatusEnum("account_b_consent_status").notNull(),
  blockedByAccountId: text("blocked_by_account_id").references(() => accounts.id),
  status: friendshipStatusEnum("status").notNull(),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

/** FriendGroup — owner-defined group scoping PolicyRule records. */
export const friendGroups = pgTable("friend_groups", {
  id: text("id").primaryKey(),
  ownerAccountId: text("owner_account_id")
    .notNull()
    .references(() => accounts.id),
  name: varchar("name", { length: 50 }).notNull(),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

/** FriendGroupMember — one membership of an account in one FriendGroup. */
export const friendGroupMembers = pgTable(
  "friend_group_members",
  {
    id: text("id").primaryKey(),
    friendGroupId: text("friend_group_id")
      .notNull()
      .references(() => friendGroups.id),
    memberAccountId: text("member_account_id")
      .notNull()
      .references(() => accounts.id),
    createdAt: createdAt(),
  },
  (table) => [
    unique("friend_group_members_group_member_unique").on(
      table.friendGroupId,
      table.memberAccountId,
    ),
  ],
);

/** OwnerSession — one fresh session per chat (FEAT-003). */
export const ownerSessions = pgTable("owner_sessions", {
  id: text("id").primaryKey(),
  accountId: text("account_id")
    .notNull()
    .references(() => accounts.id),
  personalAgentId: text("personal_agent_id")
    .notNull()
    .references(() => personalAgents.id),
  status: ownerSessionStatusEnum("status").notNull(),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

/** SessionMessage — searchable only within its OwnerSession. */
export const sessionMessages = pgTable("session_messages", {
  id: text("id").primaryKey(),
  ownerSessionId: text("owner_session_id")
    .notNull()
    .references(() => ownerSessions.id),
  senderKind: senderKindEnum("sender_kind").notNull(),
  senderAccountId: text("sender_account_id")
    .notNull()
    .references(() => accounts.id),
  senderPersonalAgentId: text("sender_personal_agent_id").references(
    () => personalAgents.id,
  ),
  body: varchar("body", { length: 10000 }).notNull(),
  createdAt: createdAt(),
});

/** FriendThread — purpose-bound shared agent conversation context. */
export const friendThreads = pgTable("friend_threads", {
  id: text("id").primaryKey(),
  purpose: varchar("purpose", { length: 500 }).notNull(),
  status: friendThreadStatusEnum("status").notNull(),
  negotiationStatus: negotiationStatusEnum("negotiation_status").notNull(),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

/** ThreadParticipant — one personal agent's membership in one FriendThread (FEAT-004). */
export const threadParticipants = pgTable(
  "thread_participants",
  {
    id: text("id").primaryKey(),
    friendThreadId: text("friend_thread_id")
      .notNull()
      .references(() => friendThreads.id),
    accountId: text("account_id")
      .notNull()
      .references(() => accounts.id),
    personalAgentId: text("personal_agent_id")
      .notNull()
      .references(() => personalAgents.id),
    joiningStatus: joiningStatusEnum("joining_status").notNull(),
    controlMode: controlModeEnum("control_mode").notNull(),
    confirmedAt: timestamp("confirmed_at", { withTimezone: true }),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (table) => [
    unique("thread_participants_thread_agent_unique").on(
      table.friendThreadId,
      table.personalAgentId,
    ),
  ],
);

/** ThreadMessage — one message in a FriendThread. */
export const threadMessages = pgTable("thread_messages", {
  id: text("id").primaryKey(),
  friendThreadId: text("friend_thread_id")
    .notNull()
    .references(() => friendThreads.id),
  senderKind: senderKindEnum("sender_kind").notNull(),
  senderAccountId: text("sender_account_id")
    .notNull()
    .references(() => accounts.id),
  senderPersonalAgentId: text("sender_personal_agent_id").references(
    () => personalAgents.id,
  ),
  body: varchar("body", { length: 10000 }).notNull(),
  createdAt: createdAt(),
});

/** PolicyRule — one owner permission rule (Policy and Approval Engine). */
export const policyRules = pgTable("policy_rules", {
  id: text("id").primaryKey(),
  accountId: text("account_id")
    .notNull()
    .references(() => accounts.id),
  personalAgentId: text("personal_agent_id")
    .notNull()
    .references(() => personalAgents.id),
  actionCategory: actionCategoryEnum("action_category").notNull(),
  scopeType: scopeTypeEnum("scope_type").notNull(),
  scopeAccountId: text("scope_account_id").references(() => accounts.id),
  scopeFriendGroupId: text("scope_friend_group_id").references(
    () => friendGroups.id,
  ),
  effect: policyEffectEnum("effect").notNull(),
  createdAt: createdAt(),
  updatedAt: updatedAt(),
});

/** ResponseDesign — exactly one per personal agent. */
export const responseDesigns = pgTable(
  "response_designs",
  {
    id: text("id").primaryKey(),
    accountId: text("account_id")
      .notNull()
      .references(() => accounts.id),
    personalAgentId: text("personal_agent_id")
      .notNull()
      .references(() => personalAgents.id),
    instructionText: varchar("instruction_text", { length: 2000 }).notNull(),
    createdAt: createdAt(),
    updatedAt: updatedAt(),
  },
  (table) => [
    unique("response_designs_personal_agent_id_unique").on(
      table.personalAgentId,
    ),
  ],
);

/** ApprovalRequest — one exact gated action awaiting the owner's decision (FEAT-007). */
export const approvalRequests = pgTable("approval_requests", {
  id: text("id").primaryKey(),
  accountId: text("account_id")
    .notNull()
    .references(() => accounts.id),
  personalAgentId: text("personal_agent_id")
    .notNull()
    .references(() => personalAgents.id),
  ownerSessionId: text("owner_session_id").references(() => ownerSessions.id),
  friendThreadId: text("friend_thread_id").references(() => friendThreads.id),
  actionCategory: actionCategoryEnum("action_category").notNull(),
  actionType: approvalActionTypeEnum("action_type").notNull(),
  actionSummary: varchar("action_summary", { length: 1000 }).notNull(),
  counterpartyLabel: varchar("counterparty_label", { length: 200 }).notNull(),
  amountMinor: integer("amount_minor"),
  amountCurrency: varchar("amount_currency", { length: 3 }),
  approvalReason: approvalReasonEnum("approval_reason"),
  status: approvalStatusEnum("status").notNull(),
  decidedAt: timestamp("decided_at", { withTimezone: true }),
  createdAt: createdAt(),
});

/** ConnectedAccount — credential values live only in the Secrets Store. */
export const connectedAccounts = pgTable("connected_accounts", {
  id: text("id").primaryKey(),
  accountId: text("account_id")
    .notNull()
    .references(() => accounts.id),
  provider: connectedProviderEnum("provider").notNull(),
  providerAccountLabel: varchar("provider_account_label", {
    length: 200,
  }).notNull(),
  externalAccountId: text("external_account_id").notNull(),
  secretReference: text("secret_reference").notNull(),
  status: connectedAccountStatusEnum("status").notNull(),
  connectedAt: timestamp("connected_at", { withTimezone: true })
    .notNull()
    .defaultNow(),
  revokedAt: timestamp("revoked_at", { withTimezone: true }),
  updatedAt: updatedAt(),
});

/** ConnectedAction — idempotencyKey is unique; unknown purchases never retry (NFR-022). */
export const connectedActions = pgTable("connected_actions", {
  id: text("id").primaryKey(),
  connectedAccountId: text("connected_account_id")
    .notNull()
    .references(() => connectedAccounts.id),
  approvalRequestId: text("approval_request_id").references(
    () => approvalRequests.id,
  ),
  personalAgentId: text("personal_agent_id")
    .notNull()
    .references(() => personalAgents.id),
  actionType: connectedActionTypeEnum("action_type").notNull(),
  targetSummary: varchar("target_summary", { length: 1000 }).notNull(),
  amountMinor: integer("amount_minor"),
  amountCurrency: varchar("amount_currency", { length: 3 }),
  idempotencyKey: varchar("idempotency_key", { length: 128 })
    .notNull()
    .unique(),
  status: connectedActionStatusEnum("status").notNull(),
  resultSummary: varchar("result_summary", { length: 2000 }),
  createdAt: createdAt(),
  completedAt: timestamp("completed_at", { withTimezone: true }),
});

/** ActionLogEntry — append-only audit record (NFR-019); no update/delete path exists. */
export const actionLogEntries = pgTable("action_log_entries", {
  id: text("id").primaryKey(),
  accountId: text("account_id")
    .notNull()
    .references(() => accounts.id),
  personalAgentId: text("personal_agent_id").references(
    () => personalAgents.id,
  ),
  actorKind: actorKindEnum("actor_kind").notNull(),
  ownerSessionId: text("owner_session_id").references(() => ownerSessions.id),
  friendThreadId: text("friend_thread_id").references(() => friendThreads.id),
  approvalRequestId: text("approval_request_id").references(
    () => approvalRequests.id,
  ),
  connectedActionId: text("connected_action_id").references(
    () => connectedActions.id,
  ),
  summary: varchar("summary", { length: 2000 }).notNull(),
  outcome: actionLogOutcomeEnum("outcome").notNull(),
  undoStatus: undoStatusEnum("undo_status").notNull(),
  relatedEntryId: text("related_entry_id").references(
    (): AnyPgColumn => actionLogEntries.id,
  ),
  createdAt: createdAt(),
});

/** ConfirmedMemory — owner-confirmed detail carried across sessions. */
export const confirmedMemories = pgTable("confirmed_memories", {
  id: text("id").primaryKey(),
  accountId: text("account_id")
    .notNull()
    .references(() => accounts.id),
  personalAgentId: text("personal_agent_id")
    .notNull()
    .references(() => personalAgents.id),
  sourceOwnerSessionId: text("source_owner_session_id").references(
    () => ownerSessions.id,
  ),
  label: varchar("label", { length: 100 }).notNull(),
  detailText: varchar("detail_text", { length: 5000 }).notNull(),
  status: confirmedMemoryStatusEnum("status").notNull(),
  confirmedAt: timestamp("confirmed_at", { withTimezone: true })
    .notNull()
    .defaultNow(),
  deletedAt: timestamp("deleted_at", { withTimezone: true }),
  updatedAt: updatedAt(),
});

/** SafetyReport — one owner report handled under FEAT-011. */
export const safetyReports = pgTable("safety_reports", {
  id: text("id").primaryKey(),
  reporterAccountId: text("reporter_account_id")
    .notNull()
    .references(() => accounts.id),
  reportedAccountId: text("reported_account_id").references(() => accounts.id),
  reportedPersonalAgentId: text("reported_personal_agent_id").references(
    () => personalAgents.id,
  ),
  reportedFriendThreadId: text("reported_friend_thread_id").references(
    () => friendThreads.id,
  ),
  reportedThreadMessageId: text("reported_thread_message_id").references(
    () => threadMessages.id,
  ),
  reasonCode: safetyReasonCodeEnum("reason_code"),
  descriptionText: varchar("description_text", { length: 2000 }),
  status: safetyReportStatusEnum("status").notNull(),
  createdAt: createdAt(),
  closedAt: timestamp("closed_at", { withTimezone: true }),
});

/**
 * AuthSession — one issued Envoy bearer/refresh pair (transport-only,
 * NFR-015/NFR-017). Only SHA-256 hashes of the opaque tokens are stored.
 * Rotation revokes the predecessor row and links it to its successor;
 * rows sharing familyId descend from one sign-in, so sign-out and
 * refresh-token reuse detection revoke the whole family.
 */
export const authSessions = pgTable(
  "auth_sessions",
  {
    id: text("id").primaryKey(),
    accountId: text("account_id")
      .notNull()
      .references(() => accounts.id),
    familyId: text("family_id").notNull(),
    accessTokenHash: text("access_token_hash").notNull().unique(),
    refreshTokenHash: text("refresh_token_hash").notNull().unique(),
    accessExpiresAt: timestamp("access_expires_at", {
      withTimezone: true,
    }).notNull(),
    refreshExpiresAt: timestamp("refresh_expires_at", {
      withTimezone: true,
    }).notNull(),
    revokedAt: timestamp("revoked_at", { withTimezone: true }),
    replacedBySessionId: text("replaced_by_session_id").references(
      (): AnyPgColumn => authSessions.id,
    ),
    createdAt: createdAt(),
  },
  (table) => [index("auth_sessions_family_id_idx").on(table.familyId)],
);

/** ModelUsageRecord — one measured model step against the pinned model (NFR-020..022). */
export const modelUsageRecords = pgTable("model_usage_records", {
  id: text("id").primaryKey(),
  featureId: varchar("feature_id", { length: 8 }).notNull(),
  accountId: text("account_id").references(() => accounts.id),
  personalAgentId: text("personal_agent_id").references(
    () => personalAgents.id,
  ),
  ownerSessionId: text("owner_session_id").references(() => ownerSessions.id),
  friendThreadId: text("friend_thread_id").references(() => friendThreads.id),
  provider: varchar("provider", { length: 100 }).notNull(),
  modelVersion: varchar("model_version", { length: 100 }).notNull(),
  inputTokens: integer("input_tokens").notNull(),
  outputTokens: integer("output_tokens").notNull(),
  costMinor: integer("cost_minor").notNull(),
  costCurrency: varchar("cost_currency", { length: 3 }).notNull(),
  createdAt: createdAt(),
});
