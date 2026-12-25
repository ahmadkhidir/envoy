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
  type ConnectedActionStep,
} from "../tools/connected-action-service.js";
import {
  createSecretsStoreFromEnv,
  getDefaultSecretsStore,
  type SecretsStore,
} from "../tools/secrets-store.js";
import type { CoreStore, ConnectedActionType } from "../core/repository.js";
import { emitTelemetry, type CoreDeps } from "../core/service-context.js";
import {
  ACTION_CATEGORY_PHRASES,
  approvalReasonForGate,
  classifySessionIntent,
  evaluatePolicy,
  parseSessionAmount,
  type SessionIntent,
} from "../policy/policy-engine.js";
import type { Retrieval, SessionContext } from "../retrieval/retrieval.js";
import { buildConnectedActionMessages } from "./prompts/connected-action.js";
import { buildOwnerSessionMessages } from "./prompts/owner-session.js";

/**
 * Agent Orchestrator owner-session step (FEAT-003, architecture.md):
 * one queued turn — policy gate, session-scoped retrieval, one pinned
 * -model gateway call, one persisted agent reply. Duplicate deliveries
 * are idempotent: the agent reply id derives deterministically from
 * the owner message id, so a redelivery returns the recorded outcome
 * without a second model call or a second message. Refusal, timeout,
 * unusable output, and provider failure land as a plain-language
 * SessionMessage (the FEAT-003 error state the client renders) with
 * no invented memory and no thread proposal; a missing API key is a
 * named `config` gateway error at construction, never a fake answer.
 */
export interface SessionTurnJob {
  ownerSessionId: string;
  ownerMessageId: string;
  accountId: string;
  personalAgentId: string;
  /** Idempotency key persisted with the job (the owner message id). */
  idempotencyKey: string;
}

export type SessionTurnOutcome =
  | "answered"
  | "declined"
  | "approval-created"
  | "action-executed"
  | "action-failed"
  | "model-failed"
  | "duplicate"
  | "missing";

export interface SessionTurnProcessor {
  processOwnerSessionTurn(
    job: SessionTurnJob,
  ): Promise<{ outcome: SessionTurnOutcome }>;
}

export interface SessionTurnProcessorDeps {
  store: CoreStore;
  retrieval: Retrieval;
  gateway: ModelGateway;
  telemetryLogger: TelemetryLogger;
  logError?: (eventId: "EVT-013" | "EVT-015") => void;
  logger?: Logger;
  now?: () => Date;
  createId?: () => string;
  /** Tool execution seam; defaults to the Tool and Integration Layer. */
  actionExecutor?: ConnectedActionService;
  secretsStore?: SecretsStore;
  providers?: ProviderRegistry;
  providerFetch?: TransportFetch;
  env?: Record<string, string | undefined>;
}

const MODEL_UNAVAILABLE_REPLY =
  "I couldn't answer that just now. Please try rephrasing or clarifying, and I'll try again.";

export function agentReplyIdForOwnerMessage(ownerMessageId: string): string {
  return `agent-for-${ownerMessageId}`;
}

export function approvalIdForOwnerMessage(ownerMessageId: string): string {
  return `approval-for-${ownerMessageId}`;
}

interface ResolvedCounterparty {
  accountId: string | null;
  label: string | null;
  groupIds: string[];
  groupLabel: string | null;
}

async function resolveCounterparty(
  store: CoreStore,
  accountId: string,
  body: string,
): Promise<ResolvedCounterparty> {
  const lower = body.toLowerCase();
  const friendships = await store.listFriendshipsForAccount(accountId);
  let best: { accountId: string; label: string; score: number } | null = null;
  for (const friendship of friendships) {
    const otherId =
      friendship.accountAId === accountId
        ? friendship.accountBId
        : friendship.accountAId;
    const other = await store.findAccountById(otherId);
    if (!other) continue;
    const names = [other.displayName, other.displayName.split(/\s+/)[0] ?? ""];
    for (const name of names) {
      const needle = name.trim().toLowerCase();
      if (needle.length >= 2 && lower.includes(needle)) {
        if (!best || needle.length > best.score) {
          best = { accountId: otherId, label: other.displayName, score: needle.length };
        }
      }
    }
  }
  const groups = await store.listFriendGroupsForOwner(accountId);
  let groupLabel: string | null = null;
  for (const group of groups) {
    if (lower.includes(group.name.toLowerCase())) groupLabel = group.name;
  }
  const groupIds =
    best === null
      ? []
      : (
          await store.listFriendGroupsContainingMember(accountId, best.accountId)
        ).map((group) => group.id);
  return {
    accountId: best?.accountId ?? null,
    label: best?.label ?? null,
    groupIds,
    groupLabel,
  };
}

function declineReply(
  intent: SessionIntent,
  reason: "denied-by-rule" | "no-permission",
): string {
  const phrase = ACTION_CATEGORY_PHRASES[intent.actionCategory];
  return reason === "denied-by-rule"
    ? `I can't ${phrase} — that conflicts with a policy rule you set. Change the rule in Agent Controls if you want me to do that.`
    : `I don't have a policy rule that lets me ${phrase}, so I won't. Add one in Agent Controls if you want me to.`;
}

const EXPLICIT_EMAIL_RE = /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/;

/**
 * Explicit "email someone@example.com" is an emailSend connected action
 * candidate; plain "message Jonas" keeps the FEAT-003 answer path.
 */
function explicitEmailIntent(body: string): SessionIntent | null {
  if (!EXPLICIT_EMAIL_RE.test(body)) return null;
  if (!/\b(send|write|email|e-mail|reply)\b/i.test(body)) return null;
  return { actionCategory: "messaging", actionType: "email", isContract: false };
}

function connectedActionTypeForIntent(
  intent: SessionIntent,
): ConnectedActionType | null {
  if (intent.isContract) return null;
  if (intent.actionCategory === "scheduling") return "calendarCreate";
  if (intent.actionCategory === "purchases") return "purchase";
  if (intent.actionCategory === "messaging" && intent.actionType === "email") {
    return "emailSend";
  }
  return null;
}

interface ParsedConnectedProposal {
  actionType: ConnectedActionType;
  targetSummary: string;
  parameters: Record<string, unknown>;
  highRisk: boolean;
}

const CONNECTED_ACTION_TYPES = new Set<ConnectedActionType>([
  "emailSend",
  "calendarCreate",
  "calendarUpdate",
  "purchase",
  "other",
]);

function parseConnectedActionText(text: string): ParsedConnectedProposal | null {
  const trimmed = text.trim().replace(/^```(?:json)?/i, "").replace(/```$/i, "").trim();
  let parsed: unknown;
  try {
    parsed = JSON.parse(trimmed);
  } catch {
    return null;
  }
  if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
    return null;
  }
  const record = parsed as Record<string, unknown>;
  const actionType = record["actionType"];
  if (
    typeof actionType !== "string" ||
    !CONNECTED_ACTION_TYPES.has(actionType as ConnectedActionType)
  ) {
    return null;
  }
  const targetSummary = record["targetSummary"];
  if (typeof targetSummary !== "string" || targetSummary.trim() === "") {
    return null;
  }
  const parameters = record["parameters"];
  if (
    parameters !== undefined &&
    (typeof parameters !== "object" ||
      parameters === null ||
      Array.isArray(parameters))
  ) {
    return null;
  }
  const highRisk =
    record["requiresApproval"] === true || record["highRisk"] === true;
  return {
    actionType: actionType as ConnectedActionType,
    targetSummary: targetSummary.trim().slice(0, 1000),
    parameters:
      (parameters as Record<string, unknown> | undefined) ?? {},
    highRisk,
  };
}

function fallbackActionParameters(
  intent: SessionIntent,
  body: string,
  at: Date,
): Record<string, unknown> {
  if (intent.actionCategory === "scheduling") {
    const start = new Date(at.getTime() + 60 * 60_000);
    start.setUTCMinutes(0, 0, 0);
    const end = new Date(start.getTime() + 60 * 60_000);
    return {
      summary: body.trim().slice(0, 200) || "Calendar event",
      description: body.trim().slice(0, 1000),
      start: start.toISOString(),
      end: end.toISOString(),
    };
  }
  if (intent.actionCategory === "purchases") {
    const amount = parseSessionAmount(body);
    return {
      ...(amount
        ? {
            amountMinor: amount.amountMinor,
            amountCurrency: amount.amountCurrency,
          }
        : {}),
      description: body.trim().slice(0, 500),
    };
  }
  if (intent.actionCategory === "messaging" && intent.actionType === "email") {
    const recipient = EXPLICIT_EMAIL_RE.exec(body)?.[0] ?? "";
    return {
      to: recipient,
      subject: "Message from your personal agent",
      body: body.trim().slice(0, 10_000),
    };
  }
  return {};
}

export function createSessionTurnProcessor(
  deps: SessionTurnProcessorDeps,
): SessionTurnProcessor {
  const now = deps.now ?? (() => new Date());
  const createId = deps.createId ?? (() => crypto.randomUUID());
  const telemetryDeps: CoreDeps = {
    store: deps.store,
    telemetryLogger: deps.telemetryLogger,
    logError: (eventId) => {
      if (eventId === "EVT-015") deps.logError?.(eventId);
      if (eventId === "EVT-013") deps.logError?.(eventId);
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
      logError: (eventId) => deps.logError?.(eventId),
      logger: deps.logger,
      now,
      createId,
    });

  async function audit(
    context: SessionContext,
    summary: string,
    outcome: "failed" | "denied" | "approvalRequired" | "completed",
    approvalRequestId: string | null,
    undoStatus: "notApplicable" | "unavailable" = "notApplicable",
  ): Promise<void> {
    try {
      await deps.store.appendActionLogEntry({
        id: createId(),
        accountId: context.account.id,
        personalAgentId: context.session.personalAgentId,
        actorKind: "personalAgent",
        ownerSessionId: context.session.id,
        friendThreadId: null,
        approvalRequestId,
        connectedActionId: null,
        summary,
        outcome,
        undoStatus,
        relatedEntryId: null,
        createdAt: now(),
      });
    } catch {
      // The persisted session reply still stands; the audit gap is the
      // recorded signal, never a reason to lose the owner's answer.
    }
  }

  async function persistAgentReply(
    context: SessionContext,
    ownerMessage: { id: string; createdAt: Date },
    body: string,
  ): Promise<void> {
    const tick = now();
    // A reply can never precede the message it answers, even when both
    // land in the same millisecond (creation-order reads rely on it).
    const at =
      tick.getTime() <= ownerMessage.createdAt.getTime()
        ? new Date(ownerMessage.createdAt.getTime() + 1)
        : tick;
    const ownerMessageId = ownerMessage.id;
    await deps.store.insertSessionMessage({
      id: agentReplyIdForOwnerMessage(ownerMessageId),
      ownerSessionId: context.session.id,
      senderKind: "personalAgent",
      senderAccountId: context.account.id,
      senderPersonalAgentId: context.session.personalAgentId,
      body,
      createdAt: at,
    });
    await deps.store.touchOwnerSessionForAccount(
      context.session.id,
      context.account.id,
      at,
    );
  }

  return {
    async processOwnerSessionTurn(job) {
      const existing = await deps.store.findSessionMessageById(
        agentReplyIdForOwnerMessage(job.ownerMessageId),
      );
      if (existing) return { outcome: "duplicate" };

      const ownerMessage = await deps.store.findSessionMessageById(
        job.ownerMessageId,
      );
      if (!ownerMessage || ownerMessage.senderKind !== "owner") {
        deps.logger?.error(
          { ownerMessageId: job.ownerMessageId },
          "owner-session turn references a missing owner message",
        );
        return { outcome: "missing" };
      }

      const context = await deps.retrieval.buildSessionContext({
        accountId: job.accountId,
        ownerSessionId: job.ownerSessionId,
      });
      if (!context) return { outcome: "missing" };

      const intent =
        explicitEmailIntent(ownerMessage.body) ??
        classifySessionIntent(ownerMessage.body);
      if (intent) {
        const counterparty = await resolveCounterparty(
          deps.store,
          job.accountId,
          ownerMessage.body,
        );
        const amount = parseSessionAmount(ownerMessage.body);
        const decision = evaluatePolicy(context.policyRules, {
          actionCategory: intent.actionCategory,
          counterpartyAccountId: counterparty.accountId,
          counterpartyGroupIds: counterparty.groupIds,
          amountMinor: amount?.amountMinor ?? null,
          amountCurrency: amount?.amountCurrency ?? null,
          spendLimitMinor: context.account.spendLimitMinor,
          spendCurrency: context.account.spendCurrency,
          isContract: intent.isContract,
        });

        if (decision.decision === "deny") {
          const reason =
            decision.reason === "denied-by-rule"
              ? "denied-by-rule"
              : "no-permission";
          await persistAgentReply(
            context,
            ownerMessage,
            declineReply(intent, reason),
          );
          await audit(
            context,
            "Your personal agent declined an owner-session request that conflicts with your policy.",
            "denied",
            null,
          );
          return { outcome: "declined" };
        }

        if (decision.decision === "approvalRequired") {
          const approvalId = approvalIdForOwnerMessage(job.ownerMessageId);
          let approval =
            await deps.store.findApprovalRequestByIdForAccount(
              approvalId,
              job.accountId,
            );
          if (!approval) {
            const approvalReason = approvalReasonForGate({
              decision,
              isContract: intent.isContract,
              amountMinor: amount?.amountMinor ?? null,
              amountCurrency: amount?.amountCurrency ?? null,
              spendLimitMinor: context.account.spendLimitMinor,
              spendCurrency: context.account.spendCurrency,
            });
            approval = await deps.store.insertApprovalRequest({
              id: approvalId,
              accountId: job.accountId,
              personalAgentId: context.session.personalAgentId,
              ownerSessionId: job.ownerSessionId,
              friendThreadId: null,
              actionCategory: intent.actionCategory,
              actionType: intent.actionType,
              actionSummary: ownerMessage.body.slice(0, 1000),
              counterpartyLabel:
                counterparty.label ??
                counterparty.groupLabel ??
                (intent.actionCategory === "purchases"
                  ? "A seller"
                  : "A friend"),
              amountMinor: amount?.amountMinor ?? null,
              amountCurrency: amount?.amountCurrency ?? null,
              approvalReason,
              status: "pending",
              decidedAt: null,
              createdAt: now(),
            });
          }
          const ownerAccounts =
            await deps.store.listConnectedAccountsForAccount(job.accountId);
          const connectedType = connectedActionTypeForIntent(intent);
          const hasConnectedAccount = ownerAccounts.some(
            (account) =>
              account.status === "connected" &&
              (connectedType === "purchase" ||
                account.provider === "google" ||
                account.provider === "microsoft"),
          );
          if (connectedType && hasConnectedAccount) {
            // Track the pending proposal as a proposed connected action so
            // approval completes that same row and denial records it.
            const connectedForType = ownerAccounts.find(
              (account) =>
                account.status === "connected" &&
                (connectedType === "purchase" ||
                  account.provider === "google" ||
                  account.provider === "microsoft"),
            );
            await actionExecutor.executeAction({
              accountId: job.accountId,
              personalAgentId: context.session.personalAgentId,
              ownerSessionId: job.ownerSessionId,
              friendThreadId: null,
              idempotencyKey: `session-approval:${job.ownerMessageId}`,
              actionType: connectedType,
              targetSummary: ownerMessage.body.slice(0, 1000),
              parameters: fallbackActionParameters(
                intent,
                ownerMessage.body,
                now(),
              ),
              actionCategory: intent.actionCategory,
              counterpartyAccountId: counterparty.accountId,
              counterpartyLabel:
                counterparty.label ??
                counterparty.groupLabel ??
                (intent.actionCategory === "purchases"
                  ? "A seller"
                  : "A friend"),
              isContract: intent.isContract,
              amountMinor: amount?.amountMinor ?? null,
              amountCurrency: amount?.amountCurrency ?? null,
              connectedAccountId: connectedForType?.id ?? null,
              approvalRequestId: approval.id,
            });
            return { outcome: "approval-created" };
          }
          await persistAgentReply(
            context,
            ownerMessage,
            "I've created an approval request for that and won't proceed until you decide. You can review it in Approvals.",
          );
          await audit(
            context,
            "Your personal agent created an approval request before taking a gated action.",
            "approvalRequired",
            approval.id,
          );
          return { outcome: "approval-created" };
        }

        // Policy allowed this action; connected email/calendar/purchase
        // steps go through the Tool and Integration Layer (FEAT-008).
        const connectedActionType = connectedActionTypeForIntent(intent);
        if (connectedActionType) {
          const actionKey = `owner-session:${job.ownerMessageId}`;
          const existingAction =
            await deps.store.findConnectedActionByIdempotencyKey(actionKey);
          if (existingAction) return { outcome: "duplicate" };

          const ownerAccounts =
            await deps.store.listConnectedAccountsForAccount(job.accountId);
          let step: ConnectedActionStep;
          if (ownerAccounts.length === 0) {
            // No connected account: the Tools fallback reports the manual
            // path without fabricating success or calling a provider.
            step = {
              idempotencyKey: actionKey,
              actionType: connectedActionType,
              targetSummary: ownerMessage.body.trim().slice(0, 1000),
              parameters: fallbackActionParameters(
                intent,
                ownerMessage.body,
                now(),
              ),
              counterpartyAccountId: counterparty.accountId,
              counterpartyLabel:
                counterparty.label ??
                counterparty.groupLabel ??
                (intent.actionCategory === "purchases"
                  ? "A seller"
                  : "A friend"),
              isContract: intent.isContract,
              amountMinor: amount?.amountMinor ?? null,
              amountCurrency: amount?.amountCurrency ?? null,
              ownerSessionId: job.ownerSessionId,
              personalAgentId: context.session.personalAgentId,
            };
          } else {
            const modelStartedAt = Date.now();
            let modelText: string;
            let usageId: string;
            try {
              const result = await deps.gateway.generate({
                featureId: "FEAT-008",
                messages: buildConnectedActionMessages({
                  instruction: ownerMessage.body,
                  ownerDisplayName: context.account.displayName,
                  intendedActionType: connectedActionType,
                  connectedProviders: [
                    ...new Set(ownerAccounts.map((row) => row.provider)),
                  ],
                  nowIso: now().toISOString(),
                }),
                accountId: job.accountId,
                personalAgentId: context.session.personalAgentId,
                ownerSessionId: job.ownerSessionId,
                sessionId: job.ownerSessionId,
              });
              modelText = result.text;
              usageId = result.usage.id;
            } catch (error) {
              const kind =
                error instanceof ModelGatewayError
                  ? error.kind
                  : "provider-unavailable";
              deps.logger?.error(
                { kind, ownerSessionId: job.ownerSessionId },
                "connected-action model step failed; no action executed",
              );
              await persistAgentReply(
                context,
                ownerMessage,
                MODEL_UNAVAILABLE_REPLY,
              );
              await audit(
                context,
                "Your personal agent could not prepare that action.",
                "failed",
                null,
              );
              return { outcome: "model-failed" };
            }
            emitTelemetry(telemetryDeps, {
              eventId: "EVT-015",
              userId: job.accountId,
              sessionId: job.ownerSessionId,
              locale: context.account.locale,
              properties: {
                featureId: "FEAT-008",
                modelUsageRecordId: usageId,
                correlation_id: job.ownerSessionId,
                latency_ms: Math.max(0, Date.now() - modelStartedAt),
              },
            });
            const proposal = parseConnectedActionText(modelText);
            if (!proposal) {
              await persistAgentReply(
                context,
                ownerMessage,
                "I couldn't prepare that action just now. Please try rephrasing or clarify what you want done.",
              );
              await audit(
                context,
                "Your personal agent could not prepare a usable action proposal.",
                "failed",
                null,
              );
              return { outcome: "model-failed" };
            }
            step = {
              idempotencyKey: actionKey,
              actionType: proposal.actionType,
              targetSummary: proposal.targetSummary,
              parameters: proposal.parameters,
              highRisk: proposal.highRisk,
              counterpartyAccountId: counterparty.accountId,
              counterpartyLabel:
                counterparty.label ??
                counterparty.groupLabel ??
                (proposal.actionType === "purchase"
                  ? "A seller"
                  : "A friend"),
              isContract: false,
              amountMinor: amount?.amountMinor ?? null,
              amountCurrency: amount?.amountCurrency ?? null,
              ownerSessionId: job.ownerSessionId,
              personalAgentId: context.session.personalAgentId,
            };
          }

          const actionResult = await actionExecutor.executeAction({
            accountId: job.accountId,
            personalAgentId: context.session.personalAgentId,
            ownerSessionId: job.ownerSessionId,
            friendThreadId: null,
            ...step,
          });
          if (actionResult.outcome === "executed") {
            return { outcome: "action-executed" };
          }
          if (actionResult.outcome === "approvalRequired") {
            return { outcome: "approval-created" };
          }
          if (actionResult.outcome === "denied") {
            return { outcome: "declined" };
          }
          // The Tools layer already reported this failed step to the
          // owning session (result status and manual path).
          return { outcome: "action-failed" };
        }
      }

      const startedAt = Date.now();
      let text: string;
      let usageId: string;
      try {
        const result = await deps.gateway.generate({
          featureId: "FEAT-003",
          messages: buildOwnerSessionMessages(context),
          accountId: job.accountId,
          personalAgentId: context.session.personalAgentId,
          ownerSessionId: job.ownerSessionId,
          sessionId: job.ownerSessionId,
        });
        text = result.text;
        usageId = result.usage.id;
      } catch (error) {
        const kind =
          error instanceof ModelGatewayError ? error.kind : "provider-unavailable";
        deps.logger?.error(
          { kind, ownerSessionId: job.ownerSessionId },
          "owner-session model step failed; recording the plain-language fallback",
        );
        await persistAgentReply(
          context,
          ownerMessage,
          MODEL_UNAVAILABLE_REPLY,
        );
        await audit(
          context,
          "Your personal agent could not answer in this session.",
          "failed",
          null,
        );
        return { outcome: "model-failed" };
      }

      await persistAgentReply(context, ownerMessage, text);
      await audit(
        context,
        "Your personal agent answered in this owner session.",
        "completed",
        null,
        "unavailable",
      );
      emitTelemetry(telemetryDeps, {
        eventId: "EVT-015",
        userId: job.accountId,
        sessionId: job.ownerSessionId,
        locale: context.account.locale,
        properties: {
          featureId: "FEAT-003",
          modelUsageRecordId: usageId,
          correlation_id: job.ownerSessionId,
          latency_ms: Math.max(0, Date.now() - startedAt),
        },
      });
      return { outcome: "answered" };
    },
  };
}
