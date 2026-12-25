import {
  ModelGatewayError,
  type ModelGateway,
} from "../../model-gateway/model-gateway.js";
import type { Logger } from "../../shared/logger.js";
import type { TelemetryLogger } from "../../shared/telemetry.js";
import {
  createProviderRegistryFromEnv,
} from "../tools/providers/registry.js";
import type {
  ProviderRegistry,
  TransportFetch,
} from "../tools/providers/types.js";
import {
  createConnectedActionService,
  type ConnectedActionService,
} from "../tools/connected-action-service.js";
import {
  createSecretsStoreFromEnv,
  getDefaultSecretsStore,
  type SecretsStore,
} from "../tools/secrets-store.js";
import type { CoreDeps } from "../core/service-context.js";
import { emitTelemetry } from "../core/service-context.js";
import type {
  AccountRecord,
  ActionCategory,
  ActionLogOutcome,
  ActionLogRecord,
  ApprovalActionType,
  ConfirmedMemoryRecord,
  CoreStore,
  NegotiationStatus,
  PolicyRuleRecord,
  ResponseDesignRecord,
  ThreadParticipantRecord,
} from "../core/repository.js";
import { isActiveFriendship } from "../core/repository.js";
import {
  personalAgentHeader,
  stampPersonalAgentMessage,
} from "../core/thread-disclosure.js";
import { addParticipantInvitationAuditId } from "../core/thread-participant-invitation.js";
import {
  approvalReasonForGate,
  classifySessionIntent,
  evaluatePolicy,
  type PolicyDecision,
} from "../policy/policy-engine.js";
import {
  buildFriendThreadMessages,
  type FriendThreadPromptOwner,
} from "./prompts/friend-thread.js";

/**
 * Agent-to-agent friend-thread negotiation (FEAT-005, NFR-003,
 * NFR-021): one queued, idempotent orchestrator step. The pinned model
 * is reached only through the Model Gateway (FEAT-005, ADR-002);
 * refusal, timeout, malformed output, and policy conflicts never mark
 * a plan confirmed. Every action is gated by the Policy and Approval
 * Engine before the model call and before any confirmed state: a
 * missing permission is a deny, narrower scope wins, and confirmation
 * requires every confirmed participant's policy to allow the plan
 * category. Conflicting owner instructions pause the affected side;
 * withdrawn consent stops that participant's agent; owner takeover
 * pauses only that owner's agent until control returns. Threads with
 * the same participants stay isolated because every query is keyed by
 * one friendThreadId and each acting owner sees only messages created
 * after its own joining confirmation.
 */

export interface FriendThreadNegotiationJob {
  friendThreadId: string;
  idempotencyKey: string;
  trigger: "join" | "addParticipant" | "resume" | "manual";
}

export interface FriendThreadNegotiationProcessor {
  processFriendThreadNegotiation(
    job: FriendThreadNegotiationJob,
  ): Promise<{ outcome: string }>;
}

export interface FriendThreadNegotiationDeps {
  store: CoreStore;
  gateway: ModelGateway;
  telemetryLogger: TelemetryLogger;
  logError?: (eventId: "EVT-015") => void;
  logger?: Logger;
  now?: () => Date;
  createId?: () => string;
  actionExecutor?: ConnectedActionService;
  secretsStore?: SecretsStore;
  providers?: ProviderRegistry;
  providerFetch?: TransportFetch;
  env?: Record<string, string | undefined>;
}

export interface ParsedFriendThreadNegotiation {
  state: NegotiationStatus;
  messages: string[];
  actionCategory?: ActionCategory;
  actionType?: ApprovalActionType;
  actionSummary?: string;
  actionParameters?: Record<string, unknown>;
  blockingConstraint?: string;
  conflict: boolean;
  amountMinor?: number;
  amountCurrency?: string;
  approvalAccountIds?: string[];
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function normalizeNegotiationState(raw: unknown): NegotiationStatus | null {
  if (typeof raw !== "string") return null;
  const key = raw.toLowerCase().replace(/[^a-z]/g, "");
  if (
    key === "proposed" ||
    key === "proposal" ||
    key === "pending" ||
    key === "open" ||
    key === "suggested"
  ) {
    return "proposed";
  }
  if (
    key === "confirmed" ||
    key === "confirm" ||
    key === "settled" ||
    key === "agreed"
  ) {
    return "confirmed";
  }
  if (
    key === "needsapproval" ||
    key === "needsownerapproval" ||
    key === "approvalrequired" ||
    key === "requiresapproval"
  ) {
    return "needsApproval";
  }
  if (
    key === "blocked" ||
    key === "block" ||
    key === "paused" ||
    key === "conflict"
  ) {
    return "blocked";
  }
  return null;
}

function normalizeCategory(raw: unknown): ActionCategory | null | undefined {
  if (raw === undefined || raw === null) return undefined;
  if (typeof raw !== "string") return null;
  const key = raw.toLowerCase().replace(/[^a-z]/g, "");
  if (key === "messaging") return "messaging";
  if (key === "scheduling") return "scheduling";
  if (key === "datasharing") return "dataSharing";
  if (key === "purchases" || key === "purchase") return "purchases";
  return null;
}

function normalizeActionType(
  raw: unknown,
): ApprovalActionType | null | undefined {
  if (raw === undefined || raw === null) return undefined;
  if (typeof raw !== "string") return null;
  const key = raw.toLowerCase().replace(/[^a-z]/g, "");
  if (key === "email") return "email";
  if (key === "calendar") return "calendar";
  if (key === "purchase") return "purchase";
  if (key === "contract") return "contract";
  if (key === "other") return "other";
  return null;
}

function collectMessages(raw: unknown): string[] | null {
  const list: string[] = [];
  const pushText = (value: unknown): boolean => {
    if (typeof value !== "string") return false;
    const text = value.trim();
    if (text === "") return true;
    if (text.length > 10000) return false;
    list.push(text);
    return true;
  };
  if (raw === undefined || raw === null) return list;
  if (typeof raw === "string") {
    if (!pushText(raw)) return null;
    return list;
  }
  if (Array.isArray(raw)) {
    for (const item of raw) {
      if (typeof item === "string") {
        if (!pushText(item)) return null;
      } else if (isRecord(item)) {
        const candidate =
          item["body"] ?? item["message"] ?? item["text"] ?? item["content"];
        if (!pushText(candidate)) return null;
      } else {
        return null;
      }
    }
    if (list.length > 20) return null;
    return list;
  }
  return null;
}

/**
 * Parses and validates one model output against the FEAT-005 output
 * contract. Unusable or unknown fields return null so the caller lands
 * the needs-approval fallback instead of ever confirming a plan.
 */
export function parseFriendThreadNegotiationOutput(
  text: string,
): ParsedFriendThreadNegotiation | null {
  let raw = text.trim();
  if (raw === "") return null;
  const fenced = /^```(?:json)?\s*([\s\S]*?)\s*```$/i.exec(raw);
  if (fenced) raw = (fenced[1] as string).trim();
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    const first = raw.indexOf("{");
    const last = raw.lastIndexOf("}");
    if (first < 0 || last <= first) return null;
    try {
      parsed = JSON.parse(raw.slice(first, last + 1));
    } catch {
      return null;
    }
  }
  if (!isRecord(parsed)) return null;

  let state = normalizeNegotiationState(
    parsed["negotiationStatus"] ??
      parsed["state"] ??
      parsed["status"] ??
      parsed["planStatus"],
  );
  if (state === null && typeof parsed["confirmed"] === "boolean") {
    state = parsed["confirmed"] ? "confirmed" : "proposed";
  }
  if (state === null) return null;

  const messages = collectMessages(
    parsed["messages"] ??
      parsed["message"] ??
      parsed["body"] ??
      parsed["text"],
  );
  if (messages === null) return null;

  const actionCategory = normalizeCategory(
    parsed["actionCategory"] ??
      parsed["action_category"] ??
      parsed["category"],
  );
  if (actionCategory === null) return null;
  const actionType = normalizeActionType(
    parsed["actionType"] ?? parsed["action_type"] ?? parsed["type"],
  );
  if (actionType === null) return null;

  let amountMinor: number | undefined;
  let amountCurrency: string | undefined;
  const rawAmount = parsed["amountMinor"] ?? parsed["amount_minor"];
  const rawCurrency = parsed["amountCurrency"] ?? parsed["amount_currency"];
  if (rawAmount !== undefined && rawAmount !== null) {
    if (
      typeof rawAmount !== "number" ||
      !Number.isFinite(rawAmount) ||
      !Number.isInteger(rawAmount) ||
      rawAmount < 0
    ) {
      return null;
    }
    amountMinor = rawAmount;
  }
  if (rawCurrency !== undefined && rawCurrency !== null) {
    if (
      typeof rawCurrency !== "string" ||
      !/^[A-Z]{3}$/.test(rawCurrency.toUpperCase())
    ) {
      return null;
    }
    amountCurrency = rawCurrency.toUpperCase();
  }
  if ((amountMinor === undefined) !== (amountCurrency === undefined)) {
    return null;
  }

  const rawSummary = parsed["actionSummary"] ?? parsed["action_summary"];
  let actionSummary: string | undefined;
  if (rawSummary !== undefined && rawSummary !== null) {
    if (typeof rawSummary !== "string") return null;
    const summary = rawSummary.trim();
    if (summary.length > 1000) return null;
    if (summary !== "") actionSummary = summary;
  }

  const rawConstraint =
    parsed["blockingConstraint"] ??
    parsed["blocking_constraint"] ??
    parsed["constraint"] ??
    parsed["reason"];
  let blockingConstraint: string | undefined;
  if (rawConstraint !== undefined && rawConstraint !== null) {
    if (typeof rawConstraint !== "string") return null;
    const constraint = rawConstraint.trim();
    if (constraint !== "") blockingConstraint = constraint.slice(0, 1000);
  }

  const conflict =
    parsed["conflict"] === true ||
    parsed["conflictingOwnerInstruction"] === true ||
    parsed["conflicting_owner_instruction"] === true;

  let approvalAccountIds: string[] | undefined;
  const rawApprovalAccounts =
    parsed["approvalAccountIds"] ?? parsed["approval_account_ids"];
  if (rawApprovalAccounts !== undefined && rawApprovalAccounts !== null) {
    if (
      !Array.isArray(rawApprovalAccounts) ||
      rawApprovalAccounts.some(
        (item) => typeof item !== "string" || item.trim() === "",
      )
    ) {
      return null;
    }
    approvalAccountIds = rawApprovalAccounts.map((item) =>
      (item as string).trim(),
    );
  }

  let actionParameters: Record<string, unknown> | undefined;
  const rawParameters = parsed["actionParameters"] ?? parsed["parameters"];
  if (rawParameters !== undefined && rawParameters !== null) {
    if (!isRecord(rawParameters)) return null;
    actionParameters = rawParameters;
  }

  return {
    state,
    messages,
    ...(actionCategory !== undefined ? { actionCategory } : {}),
    ...(actionType !== undefined ? { actionType } : {}),
    ...(actionSummary !== undefined ? { actionSummary } : {}),
    ...(actionParameters !== undefined ? { actionParameters } : {}),
    ...(blockingConstraint !== undefined ? { blockingConstraint } : {}),
    conflict,
    ...(amountMinor !== undefined
      ? { amountMinor, amountCurrency: amountCurrency as string }
      : {}),
    ...(approvalAccountIds !== undefined ? { approvalAccountIds } : {}),
  };
}

function inferActionCategory(text: string): ActionCategory {
  const intent = classifySessionIntent(text);
  if (intent) return intent.actionCategory;
  const lower = text.toLowerCase();
  if (/\b(share|send|give|pass on)\b.*\b(details?|passport|address|phone|contact|document|file|information)\b/.test(lower)) {
    return "dataSharing";
  }
  if (/\b(buy|purchase|order|pay|book|ticket|price|\$|€|£|budget|cost)\b/.test(lower)) {
    return "purchases";
  }
  if (
    /\b(saturday|sunday|monday|tuesday|wednesday|thursday|friday|weekend|noon|morning|evening|tomorrow|today|dinner|lunch|picnic|party|meeting|pickup|move|moving|trip|flight|class)\b/.test(
      lower,
    ) ||
    /\b\d{1,2}(:\d{2})?\s*(am|pm)\b/.test(lower)
  ) {
    return "scheduling";
  }
  return "messaging";
}

/** Default action type for an inferred action category. */
function defaultActionType(category: ActionCategory): ApprovalActionType {
  if (category === "scheduling") return "calendar";
  if (category === "purchases") return "purchase";
  return "other";
}

function auditOutcomeForState(state: NegotiationStatus): ActionLogOutcome {
  if (state === "confirmed" || state === "proposed") return "completed";
  if (state === "needsApproval") return "approvalRequired";
  return "denied";
}

interface OwnerContext {
  participant: ThreadParticipantRecord;
  account: AccountRecord;
  rules: PolicyRuleRecord[];
  confirmedMemories: ConfirmedMemoryRecord[];
  responseDesign: ResponseDesignRecord | null;
}

interface PolicyFailure {
  accountId: string;
  personalAgentId: string;
  decision: PolicyDecision;
  category: ActionCategory;
}

interface EscalationInfo {
  category: ActionCategory;
  actionType: ApprovalActionType;
  actionSummary: string;
  blockingConstraint: string;
  amountMinor: number | null;
  amountCurrency: string | null;
  approvalAccountIds?: string[];
}

export function createFriendThreadNegotiationProcessor(
  deps: FriendThreadNegotiationDeps,
): FriendThreadNegotiationProcessor {
  const now = deps.now ?? (() => new Date());
  const createId = deps.createId ?? (() => crypto.randomUUID());
  const telemetryDeps: CoreDeps = {
    store: deps.store,
    telemetryLogger: deps.telemetryLogger,
    logError: (eventId) => {
      if (eventId === "EVT-015") deps.logError?.(eventId);
    },
    now,
    createId,
  };
  const env = deps.env ?? process.env;
  const secretsStore =
    deps.secretsStore ??
    (env["SECRETS_STORE_PATH"]?.trim()
      ? createSecretsStoreFromEnv(env)
      : getDefaultSecretsStore(deps.store));
  const providers =
    deps.providers ??
    createProviderRegistryFromEnv(env, { fetch: deps.providerFetch });
  const actionExecutor =
    deps.actionExecutor ??
    createConnectedActionService({
      store: deps.store,
      secretsStore,
      providers,
      telemetryLogger: deps.telemetryLogger,
      logError: (eventId) => {
        if (eventId === "EVT-013") deps.logError?.("EVT-015");
      },
      logger: deps.logger,
      now,
      createId,
    });

  async function appendAuditOnce(entry: ActionLogRecord): Promise<void> {
    const existing = await deps.store.findActionLogEntryById(entry.id);
    if (existing) return;
    await deps.store.appendActionLogEntry(entry);
  }

  function makeAudit(
    id: string,
    fields: Omit<ActionLogRecord, "id" | "createdAt">,
    createdAt: Date,
  ): ActionLogRecord {
    return { id, ...fields, createdAt };
  }

  return {
    async processFriendThreadNegotiation(job) {
      const base = `neg:${job.friendThreadId}:${job.idempotencyKey}`;
      const doneId = `${base}:done`;
      if (await deps.store.findActionLogEntryById(doneId)) {
        return { outcome: "duplicate" };
      }

      const thread = await deps.store.findFriendThreadById(
        job.friendThreadId,
      );
      if (!thread) return { outcome: "missing" };
      if (thread.status !== "active") {
        await appendAuditOnce(
          makeAudit(
            doneId,
            {
              accountId: (await deps.store.listThreadParticipants(thread.id))[0]
                ?.accountId ?? "system",
              personalAgentId: null,
              actorKind: "system",
              ownerSessionId: null,
              friendThreadId: thread.id,
              approvalRequestId: null,
              connectedActionId: null,
              summary: "Friend-thread negotiation skipped; thread is not active.",
              outcome: "denied",
              undoStatus: "notApplicable",
              relatedEntryId: null,
            },
            now(),
          ),
        );
        return { outcome: "not-active" };
      }

      const allParticipants = await deps.store.listThreadParticipants(
        thread.id,
      );
      const initiator = [...allParticipants].sort((a, b) => {
        const byTime = a.createdAt.getTime() - b.createdAt.getTime();
        return byTime !== 0 ? byTime : a.id.localeCompare(b.id);
      })[0];

      const activeParticipants: ThreadParticipantRecord[] = [];
      const ownerContexts = new Map<string, OwnerContext>();
      const accountCache = new Map<string, AccountRecord | null>();

      const getAccount = async (
        accountId: string,
      ): Promise<AccountRecord | null> => {
        if (!accountCache.has(accountId)) {
          accountCache.set(
            accountId,
            await deps.store.findAccountById(accountId),
          );
        }
        return accountCache.get(accountId) ?? null;
      };

      const hasActiveFriendship = async (
        accountAId: string,
        accountBId: string,
      ): Promise<boolean> =>
        (
          await deps.store.findFriendshipsBetween(accountAId, accountBId)
        ).some(isActiveFriendship);

      for (const participant of allParticipants) {
        if (participant.joiningStatus !== "confirmed") continue;
        const account = await getAccount(participant.accountId);
        if (!account || account.status !== "active") continue;
        const agent = await deps.store.findPersonalAgentById(
          participant.personalAgentId,
        );
        if (!agent || agent.status !== "active") continue;
        // Consent eligibility runs between the inviting owner and the
        // invitee (FEAT-004/FEAT-005): initial invitees are checked
        // against the initiator, while a participant added to an active
        // thread is checked against its inviting owner recorded on the
        // C-031 invitation audit (possibly a non-initiator).
        let consentActive = true;
        if (
          initiator !== undefined &&
          participant.accountId !== initiator.accountId
        ) {
          const isInitialParticipant =
            participant.createdAt.getTime() <= thread.createdAt.getTime();
          if (isInitialParticipant) {
            consentActive = await hasActiveFriendship(
              initiator.accountId,
              participant.accountId,
            );
          } else {
            const otherConfirmed = allParticipants.filter(
              (other) =>
                other.accountId !== participant.accountId &&
                other.joiningStatus === "confirmed",
            );
            let inviter: ThreadParticipantRecord | undefined;
            for (const other of otherConfirmed) {
              const invitationAudit = await deps.store.findActionLogEntryById(
                addParticipantInvitationAuditId(
                  thread.id,
                  other.accountId,
                  participant.id,
                ),
              );
              if (
                invitationAudit &&
                invitationAudit.accountId === other.accountId &&
                invitationAudit.friendThreadId === thread.id
              ) {
                inviter = other;
                break;
              }
            }
            if (inviter !== undefined) {
              consentActive = await hasActiveFriendship(
                participant.accountId,
                inviter.accountId,
              );
            } else {
              // Fallback for rows seeded without a C-031 audit entry.
              consentActive = false;
              for (const other of otherConfirmed) {
                if (
                  await hasActiveFriendship(
                    participant.accountId,
                    other.accountId,
                  )
                ) {
                  consentActive = true;
                  break;
                }
              }
            }
          }
        }
        if (!consentActive) continue; // withdrawn consent stops this agent
        activeParticipants.push(participant);
        ownerContexts.set(participant.accountId, {
          participant,
          account,
          rules: await deps.store.listPolicyRulesForAccount(
            participant.accountId,
          ),
          confirmedMemories: await deps.store.listActiveConfirmedMemories(
            participant.accountId,
          ),
          responseDesign: await deps.store.findResponseDesignByAccountId(
            participant.accountId,
          ),
        });
      }

      if (activeParticipants.length < 2) {
        await appendAuditOnce(
          makeAudit(
            doneId,
            {
              accountId:
                activeParticipants[0]?.accountId ??
                initiator?.accountId ??
                "system",
              personalAgentId: null,
              actorKind: "system",
              ownerSessionId: null,
              friendThreadId: thread.id,
              approvalRequestId: null,
              connectedActionId: null,
              summary:
                "Friend-thread negotiation has no quorum of two confirmed agents.",
              outcome: "denied",
              undoStatus: "notApplicable",
              relatedEntryId: null,
            },
            now(),
          ),
        );
        return { outcome: "no-quorum" };
      }

      const sortedActive = [...activeParticipants].sort((a, b) => {
        const byTime = a.createdAt.getTime() - b.createdAt.getTime();
        return byTime !== 0 ? byTime : a.id.localeCompare(b.id);
      });

      const groupCache = new Map<string, string[]>();
      const groupsFor = async (
        ownerAccountId: string,
        memberAccountId: string,
      ): Promise<string[]> => {
        const key = `${ownerAccountId}:${memberAccountId}`;
        const cached = groupCache.get(key);
        if (cached) return cached;
        const groups = await deps.store.listFriendGroupsContainingMember(
          ownerAccountId,
          memberAccountId,
        );
        const ids = groups.map((group) => group.id);
        groupCache.set(key, ids);
        return ids;
      };

      const evaluateAgainstParticipants = async (
        context: OwnerContext,
        counterpartyAccountIds: string[],
        category: ActionCategory,
        opts: {
          amountMinor?: number | null;
          amountCurrency?: string | null;
          isContract?: boolean;
        } = {},
      ): Promise<PolicyDecision> => {
        if (counterpartyAccountIds.length === 0) {
          return evaluatePolicy(context.rules, {
            actionCategory: category,
            amountMinor: opts.amountMinor ?? null,
            amountCurrency: opts.amountCurrency ?? null,
            spendLimitMinor: context.account.spendLimitMinor,
            spendCurrency: context.account.spendCurrency,
            isContract: opts.isContract ?? false,
          });
        }
        let worst: PolicyDecision = { decision: "allow", reason: "allowed" };
        for (const counterpartyAccountId of counterpartyAccountIds) {
          const decision = evaluatePolicy(context.rules, {
            actionCategory: category,
            counterpartyAccountId,
            counterpartyGroupIds: await groupsFor(
              context.account.id,
              counterpartyAccountId,
            ),
            amountMinor: opts.amountMinor ?? null,
            amountCurrency: opts.amountCurrency ?? null,
            spendLimitMinor: context.account.spendLimitMinor,
            spendCurrency: context.account.spendCurrency,
            isContract: opts.isContract ?? false,
          });
          if (decision.decision === "deny") return decision;
          if (decision.decision === "approvalRequired") {
            worst = decision;
          }
        }
        return worst;
      };

      const latestMessageTime = async (): Promise<Date | null> => {
        const existing = await deps.store.listThreadMessages(thread.id);
        let latest: Date | null = null;
        for (const message of existing) {
          if (!latest || message.createdAt.getTime() > latest.getTime()) {
            latest = message.createdAt;
          }
        }
        return latest;
      };

      const persistAgentMessages = async (
        participant: ThreadParticipantRecord,
        account: AccountRecord,
        bodies: string[],
        messageCounter: { value: number },
      ): Promise<void> => {
        const header = `${personalAgentHeader(account.displayName)}: `;
        const capacity = Math.max(1, 10000 - header.length);
        // New messages must be strictly after every joined participant's
        // confirmedAt so each participant's C-027 view includes them even
        // when operations land in the same millisecond.
        const joinedAt = (await deps.store.listThreadParticipants(thread.id))
          .map((row) => row.confirmedAt?.getTime() ?? 0)
          .reduce((max, value) => Math.max(max, value), 0);
        for (const rawBody of bodies) {
          const text = rawBody.trim();
          if (text === "") continue;
          const body = stampPersonalAgentMessage(
            account.displayName,
            text.slice(0, capacity),
          );
          const latest = await latestMessageTime();
          let floorTime = Math.max(now().getTime(), joinedAt + 1);
          if (participant.confirmedAt) {
            floorTime = Math.max(
              floorTime,
              participant.confirmedAt.getTime() + 1,
            );
          }
          if (latest) {
            floorTime = Math.max(floorTime, latest.getTime() + 1);
          }
          const createdAt = new Date(floorTime);
          const id = `${base}:msg:${participant.id}:${messageCounter.value}`;
          messageCounter.value += 1;
          const existing = await deps.store.findThreadMessageById(id);
          if (existing) continue;
          await deps.store.insertThreadMessage({
            id,
            friendThreadId: thread.id,
            senderKind: "personalAgent",
            senderAccountId: participant.accountId,
            senderPersonalAgentId: participant.personalAgentId,
            body,
            createdAt,
          });
          emitTelemetry(telemetryDeps, {
            eventId: "EVT-008",
            userId: participant.accountId,
            sessionId: thread.id,
            locale: account.locale,
            properties: {
              friendThreadId: thread.id,
              threadMessageId: id,
              personalAgentId: participant.personalAgentId,
            },
          });
        }
      };

      const messageCounter = { value: 0 };
      const participantOutcomes = new Map<string, NegotiationStatus>();
      const policyFailures: PolicyFailure[] = [];
      let escalationState: "needsApproval" | "blocked" | null = null;
      let escalationInfo: EscalationInfo | null = null;
      let pausedCount = 0;
      let confirmedPlan: {
        category: ActionCategory;
        actionType: ApprovalActionType;
        summary: string;
        parameters?: Record<string, unknown>;
        amountMinor: number | null;
        amountCurrency: string | null;
      } | null = null;

      for (const participant of sortedActive) {
        const context = ownerContexts.get(participant.accountId);
        if (!context) continue;
        if (participant.controlMode === "ownerTakeover") {
          pausedCount += 1;
          continue;
        }

        const stepMarkerId = `${base}:audit:${participant.id}`;
        if (await deps.store.findActionLogEntryById(stepMarkerId)) {
          continue;
        }

        const otherActiveIds = sortedActive
          .filter((row) => row.accountId !== participant.accountId)
          .map((row) => row.accountId);

        // Policy gate before any model call: a missing permission is deny.
        const messagingDecision = await evaluateAgainstParticipants(
          context,
          otherActiveIds,
          "messaging",
        );
        if (messagingDecision.decision !== "allow") {
          escalationState = "needsApproval";
          policyFailures.push({
            accountId: participant.accountId,
            personalAgentId: participant.personalAgentId,
            decision: messagingDecision,
            category: "messaging",
          });
          escalationInfo = {
            category: "messaging",
            actionType: "other",
            actionSummary: `Message in friend thread: ${thread.purpose}`.slice(
              0,
              1000,
            ),
            blockingConstraint:
              "Messaging in this thread is not permitted by the current owner policy.",
            amountMinor: null,
            amountCurrency: null,
          };
          await appendAuditOnce(
            makeAudit(
              stepMarkerId,
              {
                accountId: participant.accountId,
                personalAgentId: participant.personalAgentId,
                actorKind: "personalAgent",
                ownerSessionId: null,
                friendThreadId: thread.id,
                approvalRequestId: null,
                connectedActionId: null,
                summary:
                  "Personal agent negotiation withheld because owner policy does not permit thread messaging.",
                outcome:
                  messagingDecision.decision === "approvalRequired"
                    ? "approvalRequired"
                    : "denied",
                undoStatus: "notApplicable",
                relatedEntryId: null,
              },
              now(),
            ),
          );
          participantOutcomes.set(participant.accountId, "needsApproval");
          break;
        }

        const allMessages = await deps.store.listThreadMessages(thread.id);
        const visibleMessages = allMessages.filter(
          (message) =>
            participant.confirmedAt !== null &&
            message.createdAt.getTime() > participant.confirmedAt.getTime(),
        );
        const ownersPrompt: FriendThreadPromptOwner[] = [];
        for (const other of sortedActive) {
          const otherContext = ownerContexts.get(other.accountId);
          if (!otherContext) continue;
          const isActingOwner = other.accountId === participant.accountId;
          // Another owner's confirmed memory enters this acting agent's
          // context only when that owner's policy permits data sharing
          // toward the acting owner (FEAT-005, FEAT-006).
          let sharedMemories = otherContext.confirmedMemories;
          if (!isActingOwner && sharedMemories.length > 0) {
            const sharing = evaluatePolicy(otherContext.rules, {
              actionCategory: "dataSharing",
              counterpartyAccountId: participant.accountId,
              counterpartyGroupIds: await groupsFor(
                other.accountId,
                participant.accountId,
              ),
            });
            if (sharing.decision !== "allow") sharedMemories = [];
          }
          ownersPrompt.push({
            accountId: other.accountId,
            displayName: otherContext.account.displayName,
            locale: otherContext.account.locale,
            isActingOwner,
            policyLines: otherContext.rules.map((rule) => ({
              actionCategory: rule.actionCategory,
              effect: rule.effect,
              scopeType: rule.scopeType,
            })),
            confirmedMemories: sharedMemories.map((memory) => ({
              label: memory.label,
              detailText: memory.detailText,
            })),
            responseDesign: otherContext.responseDesign?.instructionText ?? null,
          });
        }
        const promptMessages = [];
        for (const message of visibleMessages) {
          const sender = await getAccount(message.senderAccountId);
          const senderLabel =
            message.senderKind === "owner"
              ? `${sender?.displayName ?? "Owner"} (owner)`
              : `${sender?.displayName ?? "Owner"}'s personal agent`;
          promptMessages.push({
            senderLabel,
            fromActingOwner: message.senderAccountId === participant.accountId,
            body: message.body,
          });
        }
        const gatewayMessages = buildFriendThreadMessages({
          purpose: thread.purpose,
          actingOwnerAccountId: participant.accountId,
          owners: ownersPrompt,
          messages: promptMessages,
        });

        const startedAt = Date.now();
        let modelText: string;
        let usageRecordId: string;
        try {
          const result = await deps.gateway.generate({
            featureId: "FEAT-005",
            messages: gatewayMessages,
            accountId: participant.accountId,
            personalAgentId: participant.personalAgentId,
            friendThreadId: thread.id,
            sessionId: thread.id,
          });
          modelText = result.text;
          usageRecordId = result.usage.id;
          emitTelemetry(telemetryDeps, {
            eventId: "EVT-015",
            userId: participant.accountId,
            sessionId: thread.id,
            locale: context.account.locale,
            properties: {
              featureId: "FEAT-005",
              modelUsageRecordId: usageRecordId,
              correlation_id: thread.id,
              latency_ms: Math.max(0, Date.now() - startedAt),
            },
          });
        } catch (error) {
          const kind =
            error instanceof ModelGatewayError
              ? error.kind
              : "provider-unavailable";
          deps.logger?.error(
            { kind, friendThreadId: thread.id },
            "friend-thread negotiation model step failed; landing fallback",
          );
          const fallbackState: NegotiationStatus =
            kind === "refusal" ? "blocked" : "needsApproval";
          escalationState =
            fallbackState === "blocked" ? "blocked" : "needsApproval";
          escalationInfo = {
            category: inferActionCategory(thread.purpose),
            actionType: defaultActionType(inferActionCategory(thread.purpose)),
            actionSummary: `Resolve the friend-thread plan: ${thread.purpose}`.slice(
              0,
              1000,
            ),
            blockingConstraint:
              kind === "refusal"
                ? "A personal agent declined to continue this negotiation."
                : "A personal agent could not complete this negotiation step.",
            amountMinor: null,
            amountCurrency: null,
          };
          const fallbackText =
            kind === "refusal"
              ? "I can't continue this plan as stated, so this side of the thread is paused for owner review."
              : "I couldn't settle a plan just now; this thread needs your approval before anything proceeds.";
          await persistAgentMessages(
            participant,
            context.account,
            [fallbackText],
            messageCounter,
          );
          await appendAuditOnce(
            makeAudit(
              stepMarkerId,
              {
                accountId: participant.accountId,
                personalAgentId: participant.personalAgentId,
                actorKind: "personalAgent",
                ownerSessionId: null,
                friendThreadId: thread.id,
                approvalRequestId: null,
                connectedActionId: null,
                summary:
                  "Personal agent negotiation step failed; no plan was confirmed.",
                outcome: "failed",
                undoStatus: "notApplicable",
                relatedEntryId: null,
              },
              now(),
            ),
          );
          participantOutcomes.set(participant.accountId, fallbackState);
          break;
        }

        const parsed = parseFriendThreadNegotiationOutput(modelText);
        if (!parsed) {
          escalationState = "needsApproval";
          escalationInfo = {
            category: inferActionCategory(thread.purpose),
            actionType: defaultActionType(inferActionCategory(thread.purpose)),
            actionSummary: `Resolve the friend-thread plan: ${thread.purpose}`.slice(
              0,
              1000,
            ),
            blockingConstraint:
              "A personal agent returned unusable negotiation output.",
            amountMinor: null,
            amountCurrency: null,
          };
          await persistAgentMessages(
            participant,
            context.account,
            [
              "I couldn't produce a usable plan just now; this thread needs your approval before anything proceeds.",
            ],
            messageCounter,
          );
          await appendAuditOnce(
            makeAudit(
              stepMarkerId,
              {
                accountId: participant.accountId,
                personalAgentId: participant.personalAgentId,
                actorKind: "personalAgent",
                ownerSessionId: null,
                friendThreadId: thread.id,
                approvalRequestId: null,
                connectedActionId: null,
                summary:
                  "Personal agent returned unusable negotiation output; no plan was confirmed.",
                outcome: "failed",
                undoStatus: "notApplicable",
                relatedEntryId: null,
              },
              now(),
            ),
          );
          participantOutcomes.set(participant.accountId, "needsApproval");
          break;
        }

        const planText = [
          thread.purpose,
          ...parsed.messages,
          parsed.actionSummary ?? "",
          parsed.blockingConstraint ?? "",
        ].join(" ");
        const category = parsed.actionCategory ?? inferActionCategory(planText);
        const actionType =
          parsed.actionType ?? defaultActionType(category);
        const summaryBase =
          parsed.actionSummary ??
          parsed.messages[0] ??
          `Resolve the friend-thread plan: ${thread.purpose}`;
        const constraint =
          parsed.blockingConstraint ??
          (parsed.conflict
            ? "Owner instructions conflict, so this side is paused until the owner resolves them."
            : "This plan needs owner review before it can be confirmed.");

        if (parsed.conflict) {
          escalationState = "blocked";
          escalationInfo = {
            category,
            actionType,
            actionSummary: summaryBase.slice(0, 1000),
            blockingConstraint: constraint,
            amountMinor: parsed.amountMinor ?? null,
            amountCurrency: parsed.amountCurrency ?? null,
          };
          await persistAgentMessages(
            participant,
            context.account,
            [constraint],
            messageCounter,
          );
          await appendAuditOnce(
            makeAudit(
              stepMarkerId,
              {
                accountId: participant.accountId,
                personalAgentId: participant.personalAgentId,
                actorKind: "personalAgent",
                ownerSessionId: null,
                friendThreadId: thread.id,
                approvalRequestId: null,
                connectedActionId: null,
                summary:
                  "Personal agent paused its side after conflicting owner instructions.",
                outcome: "denied",
                undoStatus: "notApplicable",
                relatedEntryId: null,
              },
              now(),
            ),
          );
          participantOutcomes.set(participant.accountId, "blocked");
          break;
        }

        // A structured plan (confirmed or explicit category) must fit every
        // confirmed participant's policy; a missing permission is a deny.
        const policyRelevant =
          parsed.state === "confirmed" ||
          parsed.actionCategory !== undefined ||
          parsed.actionType !== undefined;
        let stepPolicyFailed = false;
        if (policyRelevant) {
          for (const other of sortedActive) {
            const otherContext = ownerContexts.get(other.accountId);
            if (!otherContext) continue;
            const otherCounterparties = sortedActive
              .filter((row) => row.accountId !== other.accountId)
              .map((row) => row.accountId);
            const decision = await evaluateAgainstParticipants(
              otherContext,
              otherCounterparties,
              category,
              {
                amountMinor: parsed.amountMinor ?? null,
                amountCurrency: parsed.amountCurrency ?? null,
                isContract: actionType === "contract",
              },
            );
            if (decision.decision !== "allow") {
              stepPolicyFailed = true;
              policyFailures.push({
                accountId: other.accountId,
                personalAgentId: other.personalAgentId,
                decision,
                category,
              });
            }
          }
        }

        let effectiveState: NegotiationStatus = parsed.state;
        let bodies = parsed.messages;
        if (stepPolicyFailed) {
          effectiveState = "needsApproval";
          bodies = [
            `I can't settle this ${category} plan within the current policy; it needs your approval before anything proceeds.`,
          ];
        } else if (parsed.state === "confirmed" || parsed.state === "proposed") {
          if (bodies.length === 0) {
            bodies = [
              parsed.state === "confirmed"
                ? "I've confirmed this plan within our policies."
                : "I've shared my availability and preferences for this plan.",
            ];
          }
        } else {
          if (parsed.blockingConstraint !== undefined) {
            const hasConstraint = bodies.some((body) =>
              body.includes(parsed.blockingConstraint as string),
            );
            if (!hasConstraint) bodies = [...bodies, parsed.blockingConstraint];
          }
          if (bodies.length === 0) {
            bodies = [constraint];
          }
        }

        await persistAgentMessages(
          participant,
          context.account,
          bodies,
          messageCounter,
        );
        await appendAuditOnce(
          makeAudit(
            stepMarkerId,
            {
              accountId: participant.accountId,
              personalAgentId: participant.personalAgentId,
              actorKind: "personalAgent",
              ownerSessionId: null,
              friendThreadId: thread.id,
              approvalRequestId: null,
              connectedActionId: null,
              summary: `Personal agent negotiated a friend-thread step (state: ${effectiveState}).`,
              outcome: auditOutcomeForState(effectiveState),
              undoStatus: "notApplicable",
              relatedEntryId: null,
            },
            now(),
          ),
        );
        participantOutcomes.set(participant.accountId, effectiveState);

        if (effectiveState === "confirmed") {
          confirmedPlan = {
            category,
            actionType,
            summary: summaryBase.slice(0, 1000),
            ...(parsed.actionParameters !== undefined
              ? { parameters: parsed.actionParameters }
              : {}),
            amountMinor: parsed.amountMinor ?? null,
            amountCurrency: parsed.amountCurrency ?? null,
          };
        }

        if (
          effectiveState === "needsApproval" ||
          effectiveState === "blocked"
        ) {
          escalationState = effectiveState;
          escalationInfo = {
            category,
            actionType,
            actionSummary: summaryBase.slice(0, 1000),
            blockingConstraint: stepPolicyFailed
              ? `The ${category} plan does not fit the current owner policy.`
              : constraint,
            amountMinor: parsed.amountMinor ?? null,
            amountCurrency: parsed.amountCurrency ?? null,
            ...(parsed.approvalAccountIds
              ? { approvalAccountIds: parsed.approvalAccountIds }
              : {}),
          };
          break;
        }
      }

      let finalStatus: NegotiationStatus;
      if (escalationState !== null) {
        finalStatus = escalationState;
      } else if (pausedCount > 0) {
        finalStatus = thread.negotiationStatus === "confirmed" ? "confirmed" : "proposed";
      } else if (
        sortedActive.length >= 2 &&
        sortedActive.every(
          (participant) => participantOutcomes.get(participant.accountId) === "confirmed",
        )
      ) {
        finalStatus = "confirmed";
      } else {
        finalStatus = "proposed";
      }

      const finishedAt = now();
      await deps.store.updateFriendThread(thread.id, {
        negotiationStatus: finalStatus,
        updatedAt: finishedAt,
      });

      const eventOwner =
        sortedActive[0] ??
        allParticipants.find((row) => row.joiningStatus === "confirmed") ??
        allParticipants[0];
      const eventAccount = eventOwner
        ? await getAccount(eventOwner.accountId)
        : null;

      // Record approval requests originating from a thread escalation
      // under the FEAT-007 approval endpoints.
      if (finalStatus === "needsApproval") {
        const explicitTargets =
          escalationInfo?.approvalAccountIds?.filter((accountId) =>
            sortedActive.some((row) => row.accountId === accountId),
          ) ?? [];
        const failureTargets = [
          ...new Set(policyFailures.map((failure) => failure.accountId)),
        ];
        const targetAccountIds =
          explicitTargets.length > 0
            ? explicitTargets
            : failureTargets.length > 0
              ? failureTargets
              : sortedActive.map((row) => row.accountId);
        const info: EscalationInfo = escalationInfo ?? {
          category: inferActionCategory(thread.purpose),
          actionType: defaultActionType(inferActionCategory(thread.purpose)),
          actionSummary: `Resolve the friend-thread plan: ${thread.purpose}`.slice(
            0,
            1000,
          ),
          blockingConstraint:
            "The friend-thread plan needs owner approval before it can proceed.",
          amountMinor: null,
          amountCurrency: null,
        };
        for (const accountId of targetAccountIds) {
          const context = ownerContexts.get(accountId);
          const participant =
            context?.participant ??
            sortedActive.find((row) => row.accountId === accountId);
          if (!participant) continue;
          const pending = await deps.store.listApprovalRequestsForAccount(
            accountId,
            "pending",
          );
          if (pending.some((row) => row.friendThreadId === thread.id)) {
            continue;
          }
          const approvalId = `${base}:approval:${accountId}`;
          if (await deps.store.findApprovalRequestById(approvalId)) continue;
          const others = sortedActive
            .filter((row) => row.accountId !== accountId)
            .map((row) => ownerContexts.get(row.accountId)?.account.displayName)
            .filter((name): name is string => typeof name === "string");
          const failure = policyFailures.find(
            (row) => row.accountId === accountId,
          );
          const approvalReason = approvalReasonForGate({
            ...(failure ? { decision: failure.decision } : {}),
            isContract: info.actionType === "contract",
            amountMinor: info.amountMinor,
            amountCurrency: info.amountCurrency,
            spendLimitMinor: context?.account.spendLimitMinor ?? null,
            spendCurrency: context?.account.spendCurrency ?? null,
          });
          await deps.store.insertApprovalRequest({
            id: approvalId,
            accountId,
            personalAgentId: participant.personalAgentId,
            ownerSessionId: null,
            friendThreadId: thread.id,
            actionCategory: info.category,
            actionType: info.actionType,
            actionSummary: info.actionSummary.slice(0, 1000),
            counterpartyLabel: (
              others.join(", ") || "Friend thread participants"
            ).slice(0, 200),
            amountMinor: info.amountMinor,
            amountCurrency: info.amountCurrency,
            approvalReason,
            status: "pending",
            decidedAt: null,
            createdAt: finishedAt,
          });
        }
      }

      if (
        finalStatus === "confirmed" &&
        thread.negotiationStatus !== "confirmed" &&
        eventAccount &&
        eventOwner
      ) {
        emitTelemetry(telemetryDeps, {
          eventId: "EVT-009",
          userId: eventOwner.accountId,
          sessionId: thread.id,
          locale: eventAccount.locale,
          properties: { friendThreadId: thread.id },
        });
      }
      if (
        (finalStatus === "needsApproval" || finalStatus === "blocked") &&
        thread.negotiationStatus !== finalStatus &&
        eventAccount &&
        eventOwner
      ) {
        emitTelemetry(telemetryDeps, {
          eventId: "EVT-010",
          userId: eventOwner.accountId,
          sessionId: thread.id,
          locale: eventAccount.locale,
          properties: { friendThreadId: thread.id },
        });
      }

      // A confirmed scheduling/purchases plan executes real connected
      // actions for participants who have a connected account, with
      // results reported back to this thread (FEAT-008). No account ->
      // nothing to execute; existing conversation-only threads stay
      // unchanged.
      if (
        finalStatus === "confirmed" &&
        confirmedPlan &&
        (confirmedPlan.category === "scheduling" ||
          confirmedPlan.category === "purchases")
      ) {
        const planAt = now();
        const start = new Date(planAt.getTime() + 60 * 60_000);
        start.setUTCMinutes(0, 0, 0);
        const end = new Date(start.getTime() + 60 * 60_000);
        const isPurchase = confirmedPlan.category === "purchases";
        const connectedActionType = isPurchase
          ? ("purchase" as const)
          : ("calendarCreate" as const);
        const parameters: Record<string, unknown> = isPurchase
          ? {
              ...(confirmedPlan.amountMinor !== null
                ? { amountMinor: confirmedPlan.amountMinor }
                : {}),
              ...(confirmedPlan.amountCurrency !== null
                ? { amountCurrency: confirmedPlan.amountCurrency }
                : {}),
              description: confirmedPlan.summary,
              ...(confirmedPlan.parameters ?? {}),
            }
          : {
              summary: confirmedPlan.summary,
              description: thread.purpose,
              start: start.toISOString(),
              end: end.toISOString(),
              ...(confirmedPlan.parameters ?? {}),
            };
        for (const participant of sortedActive) {
          const context = ownerContexts.get(participant.accountId);
          if (!context) continue;
          const accounts = await deps.store.listConnectedAccountsForAccount(
            participant.accountId,
          );
          const connectedAccount = accounts.find(
            (account) =>
              account.status === "connected" &&
              (isPurchase ||
                account.provider === "google" ||
                account.provider === "microsoft"),
          );
          if (!connectedAccount) continue;
          const others = sortedActive
            .filter((row) => row.accountId !== participant.accountId)
            .map((row) => ownerContexts.get(row.accountId)?.account.displayName)
            .filter((name): name is string => typeof name === "string");
          const counterparty = sortedActive.find(
            (row) => row.accountId !== participant.accountId,
          );
          await actionExecutor.executeAction({
            accountId: participant.accountId,
            personalAgentId: participant.personalAgentId,
            ownerSessionId: null,
            friendThreadId: thread.id,
            idempotencyKey: `thread-plan:${thread.id}:${job.idempotencyKey}:${participant.accountId}`,
            actionType: connectedActionType,
            targetSummary: confirmedPlan.summary,
            parameters,
            actionCategory: confirmedPlan.category,
            counterpartyAccountId: counterparty?.accountId ?? null,
            counterpartyLabel:
              others.join(", ") || "Friend thread participants",
            connectedAccountId: connectedAccount.id,
            isContract: false,
            amountMinor: confirmedPlan.amountMinor,
            amountCurrency: confirmedPlan.amountCurrency,
          });
        }
      }

      await appendAuditOnce(
        makeAudit(
          doneId,
          {
            accountId: eventOwner?.accountId ?? "system",
            personalAgentId: null,
            actorKind: "system",
            ownerSessionId: null,
            friendThreadId: thread.id,
            approvalRequestId: null,
            connectedActionId: null,
            summary: `Friend-thread negotiation step completed (state: ${finalStatus}).`,
            outcome: "recorded",
            undoStatus: "notApplicable",
            relatedEntryId: null,
          },
          finishedAt,
        ),
      );
      return { outcome: finalStatus };
    },
  };
}


