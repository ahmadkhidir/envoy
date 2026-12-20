import {
  ModelGatewayError,
  type ModelGateway,
} from "../../model-gateway/model-gateway.js";
import type { Logger } from "../../shared/logger.js";
import type { TelemetryLogger } from "../../shared/telemetry.js";
import type { CoreStore } from "../core/repository.js";
import { emitTelemetry, type CoreDeps } from "../core/service-context.js";
import {
  ACTION_CATEGORY_PHRASES,
  classifySessionIntent,
  evaluatePolicy,
  parseSessionAmount,
  type SessionIntent,
} from "../policy/policy-engine.js";
import type { Retrieval, SessionContext } from "../retrieval/retrieval.js";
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
  logError?: (eventId: "EVT-015") => void;
  logger?: Logger;
  now?: () => Date;
  createId?: () => string;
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
    },
    now,
    createId,
  };

  async function audit(
    context: SessionContext,
    summary: string,
    outcome: "failed" | "denied" | "approvalRequired",
    approvalRequestId: string | null,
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
        undoStatus: "notApplicable",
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

      const intent = classifySessionIntent(ownerMessage.body);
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
              status: "pending",
              decidedAt: null,
              createdAt: now(),
            });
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
