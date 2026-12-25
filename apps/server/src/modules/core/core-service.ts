import type { Logger } from "../../shared/logger.js";
import type { TelemetryLogger } from "../../shared/telemetry.js";
import { createProviderRegistryFromEnv } from "../tools/providers/registry.js";
import type {
  ProviderRegistry,
  TransportFetch,
} from "../tools/providers/types.js";
import { createConnectedAccountService } from "../tools/connected-account-service.js";
import {
  createConnectedActionService,
  type ConnectedActionStep,
} from "../tools/connected-action-service.js";
import {
  createSecretsStoreFromEnv,
  getDefaultSecretsStore,
  type SecretsStore,
} from "../tools/secrets-store.js";
import { createRetrieval, type Retrieval } from "../retrieval/retrieval.js";
import { createAccountService } from "./account-service.js";
import { createActionLogService } from "./action-log-service.js";
import { createApprovalService } from "./approval-service.js";
import {
  createAuthService,
  type ProviderTokenVerifier,
} from "./auth-service.js";
import { createConfirmedMemoryService } from "./confirmed-memory-service.js";
import { createFriendGroupService } from "./friend-group-service.js";
import {
  createFriendThreadService,
  type FriendThreadNegotiationSubmitter,
} from "./friend-thread-service.js";
import { createFriendshipService } from "./friendship-service.js";
import {
  createOwnerSessionService,
  type SessionTurnSubmitter,
} from "./owner-session-service.js";
import { createPolicyControlsService } from "./policy-controls-service.js";
import type {
  ApprovalRequestRecord,
  ConnectedActionType,
  CoreStore,
} from "./repository.js";
import { createSafetyService } from "./safety-service.js";
import type { CoreDeps } from "./service-context.js";

/**
 * Core Service composition (architecture.md, Core Service): accounts,
 * authentication, mutual-friendship consent, friend groups, owner
 * sessions (FEAT-003), owner controls (FEAT-006), confirmed memory
 * (FEAT-010), approvals (FEAT-007), safety controls, connected accounts
 * and actions (FEAT-008), and the action log with undo (FEAT-009) over
 * one persistence seam. HTTP routes delegate here; no route touches the
 * store directly. Owner-session turns are submitted to the queued
 * orchestrator through `submitSessionTurn` — production wires the
 * Postgres queue, tests wire the processor directly.
 */
export interface CoreService {
  auth: ReturnType<typeof createAuthService>;
  accounts: ReturnType<typeof createAccountService>;
  friendships: ReturnType<typeof createFriendshipService>;
  friendGroups: ReturnType<typeof createFriendGroupService>;
  friendThreads: ReturnType<typeof createFriendThreadService>;
  safety: ReturnType<typeof createSafetyService>;
  ownerSessions: ReturnType<typeof createOwnerSessionService>;
  policyControls: ReturnType<typeof createPolicyControlsService>;
  confirmedMemory: ReturnType<typeof createConfirmedMemoryService>;
  approvals: ReturnType<typeof createApprovalService>;
  connectedAccounts: ReturnType<typeof createConnectedAccountService>;
  connectedActions: ReturnType<typeof createConnectedActionService>;
  /** Alias exposing the Tool and Integration Layer actions service. */
  tools: ReturnType<typeof createConnectedActionService>;
  actionLog: ReturnType<typeof createActionLogService>;
}

export interface CreateCoreServiceOptions {
  store: CoreStore;
  providerVerifier: ProviderTokenVerifier;
  /** Structured logger: telemetry dispatch sink and failure notes. */
  logger: Logger | TelemetryLogger;
  now?: () => Date;
  createId?: () => string;
  /** Queued owner-session turn submission (C-021 async path). */
  submitSessionTurn?: SessionTurnSubmitter;
  /** Queued friend-thread negotiation step submission (FEAT-005). */
  submitFriendThreadNegotiation?: FriendThreadNegotiationSubmitter;
  /** Session-scoped retrieval; defaults to the store-backed retrieval. */
  retrieval?: Retrieval;
  /** Secrets Store abstraction (NFR-015/NFR-034); in-memory by default. */
  secretsStore?: SecretsStore;
  /** Provider adapters; built from root env with global fetch by default. */
  providers?: ProviderRegistry;
  /** Environment snapshot for provider config (defaults to process.env). */
  env?: Record<string, string | undefined>;
  /** Transport boundary override for offline provider tests. */
  providerFetch?: TransportFetch;
}

function isoNextHour(at: Date): { start: string; end: string } {
  const start = new Date(at.getTime() + 60 * 60_000);
  start.setUTCMinutes(0, 0, 0);
  const end = new Date(start.getTime() + 60 * 60_000);
  return { start: start.toISOString(), end: end.toISOString() };
}

function calendarWindowFromText(
  text: string,
  at: Date,
): { start: string; end: string } {
  const iso = text.match(
    /\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2}(?:\.\d{3})?)?(?:Z|[+-]\d{2}:\d{2})/g,
  );
  if (iso && iso.length >= 2) {
    const first = Date.parse(iso[0] as string);
    const second = Date.parse(iso[1] as string);
    if (!Number.isNaN(first) && !Number.isNaN(second)) {
      return {
        start: new Date(first).toISOString(),
        end: new Date(second).toISOString(),
      };
    }
  }
  if (iso && iso.length === 1) {
    const first = Date.parse(iso[0] as string);
    if (!Number.isNaN(first)) {
      return {
        start: new Date(first).toISOString(),
        end: new Date(first + 60 * 60_000).toISOString(),
      };
    }
  }
  // Date/time wording from the exact approved summary ("tomorrow at 3pm").
  const lower = text.toLowerCase();
  let base = new Date(at.getTime());
  if (/\btomorrow\b/.test(lower)) {
    base = new Date(at.getTime() + 24 * 60 * 60_000);
  }
  const clock = /\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b/.exec(lower);
  if (clock) {
    let hour = Number(clock[1]);
    const minute = clock[2] ? Number(clock[2]) : 0;
    if (clock[3] === "pm" && hour < 12) hour += 12;
    if (clock[3] === "am" && hour === 12) hour = 0;
    base.setUTCHours(hour, minute, 0, 0);
  } else {
    return isoNextHour(base);
  }
  const end = new Date(base.getTime() + 60 * 60_000);
  return { start: base.toISOString(), end: end.toISOString() };
}

function stepForApprovedRequest(
  request: ApprovalRequestRecord,
  at: Date,
): ConnectedActionStep {
  const actionType: ConnectedActionType =
    request.actionType === "email"
      ? "emailSend"
      : request.actionType === "calendar"
        ? "calendarCreate"
        : request.actionType === "purchase"
          ? "purchase"
          : "other";
  const parameters: Record<string, unknown> = {};
  if (actionType === "purchase") {
    if (request.amountMinor !== null) parameters["amountMinor"] = request.amountMinor;
    if (request.amountCurrency !== null) {
      parameters["amountCurrency"] = request.amountCurrency;
    }
    parameters["description"] = request.actionSummary.slice(0, 500);
  } else if (actionType === "calendarCreate") {
    const window = calendarWindowFromText(request.actionSummary, at);
    parameters["summary"] = request.actionSummary.slice(0, 500);
    parameters["description"] = request.actionSummary.slice(0, 5000);
    parameters["start"] = window.start;
    parameters["end"] = window.end;
  } else if (actionType === "emailSend") {
    const emails = `${request.actionSummary} ${request.counterpartyLabel}`.match(
      /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g,
    );
    if (emails && emails[0]) parameters["to"] = emails[0];
    parameters["subject"] = "Follow-up";
    parameters["body"] = request.actionSummary.slice(0, 10_000);
  }
  return {
    actionType,
    targetSummary: request.actionSummary,
    parameters,
    actionCategory: request.actionCategory,
    counterpartyLabel: request.counterpartyLabel,
    isContract: request.actionType === "contract",
    amountMinor: request.actionType === "purchase" ? request.amountMinor : null,
    amountCurrency:
      request.actionType === "purchase" ? request.amountCurrency : null,
    approvalRequestId: request.id,
    ownerSessionId: request.ownerSessionId,
    friendThreadId: request.friendThreadId,
    personalAgentId: request.personalAgentId,
    idempotencyKey: `approval:${request.id}`,
  };
}

function safeLog(
  logger: Logger | TelemetryLogger,
  level: "error" | "warn",
  payload: Record<string, unknown>,
  message: string,
): void {
  if (level in logger) {
    const fn = (logger as unknown as Record<string, unknown>)[level];
    if (typeof fn === "function") {
      (fn as (payload: Record<string, unknown>, message: string) => void).call(
        logger,
        payload,
        message,
      );
    }
  }
}

export function createCoreService(
  options: CreateCoreServiceOptions,
): CoreService {
  const logger = options.logger;
  const deps: CoreDeps = {
    store: options.store,
    telemetryLogger: logger as TelemetryLogger,
    logError: (eventId) => {
      if ("error" in logger && typeof logger.error === "function") {
        logger.error({ eventId }, "telemetry dispatch failed");
      }
    },
    now: options.now ?? (() => new Date()),
    createId: options.createId ?? (() => crypto.randomUUID()),
  };
  const retrieval = options.retrieval ?? createRetrieval(options.store);
  const env = options.env ?? process.env;
  const secretsStore =
    options.secretsStore ??
    (env["SECRETS_STORE_PATH"]?.trim()
      ? createSecretsStoreFromEnv(env)
      : getDefaultSecretsStore(options.store));
  const providers =
    options.providers ??
    createProviderRegistryFromEnv(env, {
      fetch: options.providerFetch,
    });

  const connectedActionService = createConnectedActionService({
    store: options.store,
    secretsStore,
    providers,
    telemetryLogger: deps.telemetryLogger,
    logError: (eventId) => deps.logError(eventId),
    logger: {
      error: (...args: unknown[]) => {
        const [payload, message] = args;
        safeLog(
          logger,
          "error",
          (payload ?? {}) as Record<string, unknown>,
          typeof message === "string" ? message : "",
        );
      },
    } as unknown as Logger,
    now: deps.now,
    createId: deps.createId,
  });
  const connectedAccountService = createConnectedAccountService({
    store: options.store,
    secretsStore,
    providers,
    now: deps.now,
    createId: deps.createId,
    logger: {
      warn: (...args: unknown[]) => {
        const [payload, message] = args;
        safeLog(
          logger,
          "warn",
          (payload ?? {}) as Record<string, unknown>,
          typeof message === "string" ? message : "",
        );
      },
      error: (...args: unknown[]) => {
        const [payload, message] = args;
        safeLog(
          logger,
          "error",
          (payload ?? {}) as Record<string, unknown>,
          typeof message === "string" ? message : "",
        );
      },
    } as unknown as Logger,
  });
  const actionLogService = createActionLogService(deps, {
    undoHandler: connectedActionService,
  });

  const approvals = createApprovalService(deps, {
    onDecisionRecorded: async (request, actor, decision) => {
      if (decision === "denied") {
        const actions = await options.store.listConnectedActionsForAccount(
          actor.account.id,
        );
        const matching = actions.filter(
          (row) =>
            row.approvalRequestId === request.id && row.status === "proposed",
        );
        for (const pending of matching) {
          const at = deps.now();
          const updated =
            await options.store.updateConnectedActionForAccount(
              pending.id,
              actor.account.id,
              {
                status: "denied",
                resultSummary: "You denied this action, so it was not taken.",
                completedAt: at,
              },
            );
          await options.store.appendActionLogEntry({
            id: deps.createId(),
            accountId: actor.account.id,
            personalAgentId: request.personalAgentId,
            actorKind: "personalAgent",
            ownerSessionId: request.ownerSessionId,
            friendThreadId: request.friendThreadId,
            approvalRequestId: request.id,
            connectedActionId: updated?.id ?? pending.id,
            summary: "You denied this action, so your personal agent did not take it.",
            outcome: "denied",
            undoStatus: "notApplicable",
            relatedEntryId: null,
            createdAt: at,
          });
        }
        return;
      }
      const step = stepForApprovedRequest(request, deps.now());
      const existingActions =
        await options.store.listConnectedActionsForAccount(actor.account.id);
      const proposedForApproval = existingActions
        .filter(
          (row) =>
            row.approvalRequestId === request.id && row.status === "proposed",
        )
        .at(-1);
      if (proposedForApproval) {
        // Continue the persisted step so approval completes the same
        // connected action instead of creating a second row.
        step.idempotencyKey = proposedForApproval.idempotencyKey;
      }
      await connectedActionService.executeAction({
        accountId: actor.account.id,
        personalAgentId: request.personalAgentId,
        ownerSessionId: request.ownerSessionId,
        friendThreadId: request.friendThreadId,
        ...step,
      });
    },
  });

  return {
    auth: createAuthService(deps, {
      providerVerifier: options.providerVerifier,
    }),
    accounts: createAccountService(deps),
    friendships: createFriendshipService(deps),
    friendGroups: createFriendGroupService(deps),
    friendThreads: createFriendThreadService(deps, {
      submitNegotiation: options.submitFriendThreadNegotiation,
    }),
    safety: createSafetyService(deps),
    ownerSessions: createOwnerSessionService(deps, {
      submitSessionTurn: options.submitSessionTurn,
      retrieval,
    }),
    policyControls: createPolicyControlsService(deps),
    confirmedMemory: createConfirmedMemoryService(deps),
    approvals,
    connectedAccounts: connectedAccountService,
    connectedActions: connectedActionService,
    tools: connectedActionService,
    actionLog: actionLogService,
  };
}
