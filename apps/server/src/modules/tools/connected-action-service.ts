import type { Logger } from "../../shared/logger.js";
import { NotFoundError } from "../../shared/errors.js";
import {
  dispatchTelemetryEvent,
  type TelemetryLogger,
} from "../../shared/telemetry.js";
import type { ActorContext } from "../core/auth-service.js";
import {
  toConnectedActionProjection,
  type ConnectedActionProjection,
} from "../core/projections.js";
import type {
  ActionCategory,
  ActionLogOutcome,
  ActionLogRecord,
  ApprovalActionType,
  ApprovalRequestRecord,
  ConnectedAccountRecord,
  ConnectedActionRecord,
  ConnectedActionType,
  CoreStore,
  UndoStatus,
} from "../core/repository.js";
import { personalAgentHeader } from "../core/thread-disclosure.js";
import {
  approvalReasonForGate,
  evaluatePolicy,
  type PolicyDecision,
} from "../policy/policy-engine.js";
import type {
  OAuthProviderAdapter,
  PaymentProviderAdapter,
  ProviderActionInput,
  ProviderRegistry,
  ProviderUndoInput,
} from "./providers/types.js";
import { ProviderError } from "./providers/types.js";
import type {
  SecretsStore,
  StoredProviderTokens,
} from "./secrets-store.js";

/**
 * Connected-action execution (FEAT-008, NFR-004/016/019/022, C-047/C-048).
 *
 * Every step runs the Policy and Approval Engine and the recorded
 * approval/spend-limit check BEFORE any provider call. Denials,
 * approval-required actions, failures, executed actions, and unknown
 * purchase outcomes are each recorded separately with an append-only
 * action-log entry and the owning session/thread is told the result.
 * Steps carry persisted idempotency keys; duplicate delivery returns
 * the recorded outcome without re-executing or charging twice. An
 * unknown purchase outcome is terminal for automation. A revoked
 * account stops the remaining steps and tells the owner which account
 * to reconnect; an unsupported provider action fails only that step.
 */

export interface ConnectedActionStep {
  idempotencyKey?: string;
  actionType: ConnectedActionType;
  targetSummary: string;
  parameters?: Record<string, unknown>;
  actionCategory?: ActionCategory;
  counterpartyAccountId?: string | null;
  counterpartyLabel?: string | null;
  isContract?: boolean;
  highRisk?: boolean;
  amountMinor?: number | null;
  amountCurrency?: string | null;
  connectedAccountId?: string | null;
  approvalRequestId?: string | null;
  ownerSessionId?: string | null;
  friendThreadId?: string | null;
  personalAgentId?: string | null;
}

export interface ExecuteConnectedActionInput extends ConnectedActionStep {
  accountId: string;
  personalAgentId?: string | null;
  ownerSessionId?: string | null;
  friendThreadId?: string | null;
}

export interface ExecuteConnectedActionsInput {
  accountId: string;
  personalAgentId?: string | null;
  ownerSessionId?: string | null;
  friendThreadId?: string | null;
  steps: ConnectedActionStep[];
}

export type ConnectedActionOutcomeKind =
  | "executed"
  | "failed"
  | "denied"
  | "unknown"
  | "approvalRequired"
  | "duplicate"
  | "skipped";

export interface RevokedAccountInfo {
  connectedAccountId: string;
  provider: string;
  providerAccountLabel: string;
}

export interface ConnectedActionStepResult {
  stepIndex: number;
  idempotencyKey: string;
  actionType: ConnectedActionType;
  status: string;
  outcome: ConnectedActionOutcomeKind;
  action: ConnectedActionRecord | null;
  actionId: string | null;
  connectedActionId: string | null;
  approvalRequestId: string | null;
  resultSummary: string;
  providerCalled: boolean;
  duplicate: boolean;
  revokedAccount?: RevokedAccountInfo;
  undoSupported?: boolean;
}

export interface ExecuteConnectedActionsResult {
  results: ConnectedActionStepResult[];
  stopped: boolean;
  stopReason?: "revoked";
}

export interface ConnectedActionServiceDeps {
  store: CoreStore;
  secretsStore: SecretsStore;
  providers: ProviderRegistry;
  telemetryLogger?: TelemetryLogger;
  logError?: (eventId: "EVT-013") => void;
  logger?: Logger;
  now?: () => Date;
  createId?: () => string;
}

interface ValidatedParameters {
  ok: true;
  parameters: Record<string, unknown>;
  amountMinor?: number;
  amountCurrency?: string;
}
interface InvalidParameters {
  ok: false;
  message: string;
}

const PARAMETER_KEYS: Record<ConnectedActionType, Set<string>> = {
  emailSend: new Set(["to", "subject", "body", "cc", "bcc"]),
  calendarCreate: new Set([
    "summary",
    "title",
    "description",
    "start",
    "startTime",
    "end",
    "endTime",
    "location",
    "timeZone",
    "attendees",
  ]),
  calendarUpdate: new Set([
    "eventId",
    "summary",
    "title",
    "description",
    "start",
    "startTime",
    "end",
    "endTime",
    "location",
    "timeZone",
    "attendees",
  ]),
  purchase: new Set([
    "amountMinor",
    "amountCurrency",
    "description",
    "item",
    "merchant",
    "paymentMethodId",
  ]),
  other: new Set(),
};

function isPlainRecord(value: unknown): value is Record<string, unknown> {
  return (
    typeof value === "object" &&
    value !== null &&
    !Array.isArray(value)
  );
}

function hasValidEmailShape(value: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value) && value.length <= 254;
}

function validateEmailRecipients(value: unknown): string[] | null {
  const list = Array.isArray(value) ? value : [value];
  if (list.length === 0) return null;
  const addresses: string[] = [];
  for (const item of list) {
    if (typeof item !== "string") return null;
    const trimmed = item.trim();
    if (trimmed === "" || trimmed.length > 1000) return null;
    for (const part of trimmed.split(",")) {
      const address = part.trim();
      if (!hasValidEmailShape(address)) return null;
      addresses.push(address);
    }
  }
  return addresses;
}

/**
 * Allowlist validation for action parameters (NFR-016): unknown keys,
 * wrong types, and missing required values are rejected before policy
 * or provider calls. Returns canonical parameters plus purchase amounts.
 */
export function validateActionParameters(
  actionType: ConnectedActionType,
  rawParameters: unknown,
  amountHints: {
    amountMinor?: number | null;
    amountCurrency?: string | null;
  } = {},
): ValidatedParameters | InvalidParameters {
  if (rawParameters !== undefined && !isPlainRecord(rawParameters)) {
    return { ok: false, message: "The action parameters are invalid." };
  }
  const raw: Record<string, unknown> = rawParameters
    ? { ...(rawParameters as Record<string, unknown>) }
    : {};
  const allowed = PARAMETER_KEYS[actionType];
  for (const key of Object.keys(raw)) {
    if (!allowed || !allowed.has(key)) {
      return { ok: false, message: "The action includes an unsupported parameter." };
    }
  }
  switch (actionType) {
    case "emailSend": {
      const to = validateEmailRecipients(raw["to"]);
      if (!to) {
        return { ok: false, message: "A valid email recipient is required." };
      }
      if (typeof raw["body"] !== "string" || raw["body"].trim() === "") {
        return { ok: false, message: "An email body is required." };
      }
      if (raw["body"].length > 10_000) {
        return { ok: false, message: "The email body is too long." };
      }
      if (raw["subject"] !== undefined && typeof raw["subject"] !== "string") {
        return { ok: false, message: "The email subject is invalid." };
      }
      const ccList =
        raw["cc"] === undefined ? null : validateEmailRecipients(raw["cc"]);
      if (raw["cc"] !== undefined && !ccList) {
        return { ok: false, message: "A valid email recipient is required." };
      }
      const bccList =
        raw["bcc"] === undefined ? null : validateEmailRecipients(raw["bcc"]);
      if (raw["bcc"] !== undefined && !bccList) {
        return { ok: false, message: "A valid email recipient is required." };
      }
      return {
        ok: true,
        parameters: {
          to: to.join(", "),
          ...(typeof raw["subject"] === "string"
            ? { subject: raw["subject"].slice(0, 500) }
            : {}),
          body: raw["body"],
          ...(ccList ? { cc: ccList.join(", ") } : {}),
          ...(bccList ? { bcc: bccList.join(", ") } : {}),
        },
      };
    }
    case "calendarCreate":
    case "calendarUpdate": {
      const parameters: Record<string, unknown> = {};
      if (actionType === "calendarUpdate") {
        if (
          typeof raw["eventId"] !== "string" ||
          raw["eventId"].trim() === ""
        ) {
          return { ok: false, message: "A calendar event is required." };
        }
        parameters["eventId"] = raw["eventId"].trim();
      }
      const summary = raw["summary"] ?? raw["title"];
      if (summary !== undefined) {
        if (typeof summary !== "string" || summary.trim() === "") {
          return { ok: false, message: "The calendar title is invalid." };
        }
        parameters["summary"] = summary.trim().slice(0, 500);
      } else if (actionType === "calendarCreate") {
        return { ok: false, message: "A calendar event title is required." };
      }
      if (raw["description"] !== undefined) {
        if (typeof raw["description"] !== "string") {
          return { ok: false, message: "The calendar description is invalid." };
        }
        parameters["description"] = raw["description"].slice(0, 5000);
      }
      if (raw["location"] !== undefined) {
        if (typeof raw["location"] !== "string") {
          return { ok: false, message: "The calendar location is invalid." };
        }
        parameters["location"] = raw["location"].slice(0, 500);
      }
      if (raw["timeZone"] !== undefined) {
        if (typeof raw["timeZone"] !== "string") {
          return { ok: false, message: "The calendar time zone is invalid." };
        }
        parameters["timeZone"] = raw["timeZone"].slice(0, 100);
      }
      for (const key of ["start", "end"] as const) {
        const alias = key === "start" ? "startTime" : "endTime";
        const rawTime = raw[key] ?? raw[alias];
        if (rawTime !== undefined) {
          if (
            typeof rawTime !== "string" ||
            Number.isNaN(Date.parse(rawTime))
          ) {
            return {
              ok: false,
              message: "The calendar start and end times are invalid.",
            };
          }
          parameters[key] = rawTime;
        } else if (actionType === "calendarCreate") {
          return {
            ok: false,
            message: "The calendar start and end times are required.",
          };
        }
      }
      if (raw["attendees"] !== undefined) {
        if (
          !Array.isArray(raw["attendees"]) ||
          !raw["attendees"].every(
            (item) => typeof item === "string" && hasValidEmailShape(item),
          )
        ) {
          return { ok: false, message: "The calendar attendees are invalid." };
        }
        parameters["attendees"] = raw["attendees"];
      }
      return { ok: true, parameters };
    }
    case "purchase": {
      const parameters: Record<string, unknown> = {};
      const rawAmount = raw["amountMinor"] ?? amountHints.amountMinor;
      const rawCurrency = raw["amountCurrency"] ?? amountHints.amountCurrency;
      if (
        raw["amountMinor"] !== undefined &&
        amountHints.amountMinor != null &&
        raw["amountMinor"] !== amountHints.amountMinor
      ) {
        return { ok: false, message: "The purchase amount is inconsistent." };
      }
      if (
        raw["amountCurrency"] !== undefined &&
        amountHints.amountCurrency != null &&
        raw["amountCurrency"] !== amountHints.amountCurrency
      ) {
        return { ok: false, message: "The purchase currency is inconsistent." };
      }
      if (
        typeof rawAmount !== "number" ||
        !Number.isInteger(rawAmount) ||
        rawAmount < 0
      ) {
        return { ok: false, message: "A valid purchase amount is required." };
      }
      if (
        typeof rawCurrency !== "string" ||
        !/^[A-Z]{3}$/.test(rawCurrency)
      ) {
        return { ok: false, message: "A valid purchase currency is required." };
      }
      parameters["amountMinor"] = rawAmount;
      parameters["amountCurrency"] = rawCurrency;
      for (const key of ["description", "item", "merchant", "paymentMethodId"] as const) {
        if (raw[key] !== undefined) {
          if (typeof raw[key] !== "string" || raw[key].trim() === "") {
            return { ok: false, message: "The purchase details are invalid." };
          }
          parameters[key] = (raw[key] as string).slice(0, 500);
        }
      }
      return {
        ok: true,
        parameters,
        amountMinor: rawAmount,
        amountCurrency: rawCurrency,
      };
    }
    case "other":
    default:
      return {
        ok: false,
        message: "That action is not supported by the connected provider.",
      };
  }
}

function actionCategoryFor(
  actionType: ConnectedActionType,
): ActionCategory {
  if (actionType === "emailSend") return "messaging";
  if (actionType === "calendarCreate" || actionType === "calendarUpdate")
    return "scheduling";
  if (actionType === "purchase") return "purchases";
  return "dataSharing";
}

function approvalActionTypeFor(
  actionType: ConnectedActionType,
  isContract: boolean,
): ApprovalActionType {
  if (isContract) return "contract";
  if (actionType === "emailSend") return "email";
  if (actionType === "calendarCreate" || actionType === "calendarUpdate")
    return "calendar";
  if (actionType === "purchase") return "purchase";
  return "other";
}

function providerLabel(provider: string): string {
  if (provider === "google") return "Google";
  if (provider === "microsoft") return "Microsoft";
  if (provider === "stripe") return "Stripe";
  return provider;
}

function undoSecretKey(connectedActionId: string): string {
  return `connected-action-undo:${connectedActionId}`;
}

function defaultCounterpartyLabel(actionType: ConnectedActionType): string {
  return actionType === "purchase" ? "A seller" : "A friend";
}

function approvalMatchesStep(
  approval: ApprovalRequestRecord,
  step: ConnectedActionStep,
  actionCategory: ActionCategory,
  actionType: ConnectedActionType,
  amountMinor: number | null,
  amountCurrency: string | null,
): boolean {
  if (
    approval.actionCategory !== actionCategory ||
    approval.actionType !== approvalActionTypeFor(actionType, Boolean(step.isContract))
  ) {
    return false;
  }
  if (approval.actionSummary !== step.targetSummary.slice(0, 1000)) {
    return false;
  }
  if (approval.amountMinor !== amountMinor) return false;
  return approval.amountCurrency === amountCurrency;
}

export function createConnectedActionService(
  deps: ConnectedActionServiceDeps,
) {
  const { store, secretsStore, providers } = deps;
  const now = deps.now ?? (() => new Date());
  const createId = deps.createId ?? (() => crypto.randomUUID());

  function emitEvt013(
    accountId: string,
    connectedActionId: string,
    status: "executed" | "failed",
    sessionId: string,
  ): void {
    if (!deps.telemetryLogger) return;
    try {
      dispatchTelemetryEvent(deps.telemetryLogger, {
        eventId: "EVT-013",
        event_id: createId(),
        occurred_at: now().toISOString(),
        user_id: accountId,
        anonymous_id: accountId,
        session_id: sessionId,
        platform: "server",
        app_version: "server",
        locale: "en",
        properties: { connectedActionId, status },
      });
    } catch {
      deps.logError?.("EVT-013");
    }
  }

  async function appendActionAudit(entry: {
    accountId: string;
    personalAgentId: string | null;
    actorKind: ActionLogRecord["actorKind"];
    ownerSessionId?: string | null;
    friendThreadId?: string | null;
    approvalRequestId?: string | null;
    connectedActionId?: string | null;
    summary: string;
    outcome: ActionLogOutcome;
    undoStatus: UndoStatus;
  }): Promise<void> {
    try {
      await store.appendActionLogEntry({
        id: createId(),
        accountId: entry.accountId,
        personalAgentId: entry.personalAgentId,
        actorKind: entry.actorKind,
        ownerSessionId: entry.ownerSessionId ?? null,
        friendThreadId: entry.friendThreadId ?? null,
        approvalRequestId: entry.approvalRequestId ?? null,
        connectedActionId: entry.connectedActionId ?? null,
        summary: entry.summary.slice(0, 2000),
        outcome: entry.outcome,
        undoStatus: entry.undoStatus,
        relatedEntryId: null,
        createdAt: now(),
      });
    } catch (error) {
      deps.logger?.error(
        { err: error instanceof Error ? error.name : "unknown" },
        "connected-action audit append failed",
      );
    }
  }

  async function reportToOwner(
    account: { id: string; displayName: string },
    personalAgentId: string,
    context: {
      ownerSessionId?: string | null;
      friendThreadId?: string | null;
    },
    actionId: string | null,
    reportKey: string,
    body: string,
  ): Promise<void> {
    const at = now();
    const messageScope =
      actionId ?? `${reportKey}:${body.trim().slice(0, 120)}`;
    if (context.ownerSessionId) {
      const sessionId = context.ownerSessionId;
      const session = await store.findOwnerSessionByIdForAccount(
        sessionId,
        account.id,
      );
      if (session) {
        const messageId = `action-result:${messageScope}:${reportKey}`;
        const existing = await store.findSessionMessageById(messageId);
        if (!existing) {
          // Reply after the triggering owner message even when both land
          // in the same millisecond.
          const reportAt =
            at.getTime() <= session.updatedAt.getTime()
              ? new Date(session.updatedAt.getTime() + 1)
              : at;
          await store.insertSessionMessage({
            id: messageId,
            ownerSessionId: sessionId,
            senderKind: "personalAgent",
            senderAccountId: account.id,
            senderPersonalAgentId: personalAgentId,
            body,
            createdAt: reportAt,
          });
          await store.touchOwnerSessionForAccount(sessionId, account.id, reportAt);
        }
      }
    }
    if (context.friendThreadId) {
      const threadId = context.friendThreadId;
      const thread = await store.findFriendThreadById(threadId);
      if (thread) {
        const messageId = `action-result:${messageScope}:${reportKey}`;
        const existing = await store.findThreadMessageById(messageId);
        if (!existing) {
          await store.insertThreadMessage({
            id: messageId,
            friendThreadId: threadId,
            senderKind: "personalAgent",
            senderAccountId: account.id,
            senderPersonalAgentId: personalAgentId,
            body: `${personalAgentHeader(account.displayName)}: ${body}`,
            createdAt: at,
          });
        }
      }
    }
  }

  async function resolveConnectedAccount(
    accountId: string,
    step: ConnectedActionStep,
    actionType: ConnectedActionType,
  ): Promise<ConnectedAccountRecord | null> {
    if (step.connectedAccountId) {
      return store.findConnectedAccountByIdForAccount(
        step.connectedAccountId,
        accountId,
      );
    }
    const accounts = await store.listConnectedAccountsForAccount(accountId);
    const connected = accounts.filter((row) => row.status === "connected");
    if (actionType === "purchase") {
      return connected[0] ?? accounts.find((row) => row.status !== "connected") ?? null;
    }
    if (actionType === "emailSend" || actionType.startsWith("calendar")) {
      return (
        connected.find(
          (row) => row.provider === "google" || row.provider === "microsoft",
        ) ??
        accounts.find((row) => row.provider === "google" || row.provider === "microsoft") ??
        null
      );
    }
    return connected[0] ?? null;
  }

  function baseResult(
    stepIndex: number,
    idempotencyKey: string,
    step: ConnectedActionStep,
  ): ConnectedActionStepResult {
    return {
      stepIndex,
      idempotencyKey,
      actionType: step.actionType,
      status: "failed",
      outcome: "failed",
      action: null,
      actionId: null,
      connectedActionId: null,
      approvalRequestId: step.approvalRequestId ?? null,
      resultSummary: "",
      providerCalled: false,
      duplicate: false,
    };
  }

  async function executeSingleStep(
    input: ExecuteConnectedActionsInput,
    step: ConnectedActionStep,
    stepIndex: number,
  ): Promise<ConnectedActionStepResult> {
    const context = {
      ownerSessionId: step.ownerSessionId ?? input.ownerSessionId ?? null,
      friendThreadId: step.friendThreadId ?? input.friendThreadId ?? null,
    };
    const derivedKey = step.idempotencyKey ??
      `action:${input.accountId}:${step.actionType}:${step.targetSummary}`;
    const result = baseResult(stepIndex, derivedKey, step);
    result.approvalRequestId = step.approvalRequestId ?? null;

    const account = await store.findAccountById(input.accountId);
    if (!account) {
      result.resultSummary = "Your account is not available.";
      return result;
    }
    const agent =
      (input.personalAgentId
        ? await store.findPersonalAgentById(input.personalAgentId)
        : null) ??
      (step.personalAgentId
        ? await store.findPersonalAgentById(step.personalAgentId)
        : null) ??
      (await store.findPersonalAgentByAccountId(input.accountId));
    if (!agent || agent.accountId !== input.accountId) {
      result.resultSummary = "Your personal agent is not available right now.";
      return result;
    }
    const personalAgentId = agent.id;

    // Idempotency first for completed/failed/denied/unknown rows: a
    // duplicate delivery returns the recorded outcome without policy
    // re-execution, a second provider call, or a second approval.
    const existingByKey = await store.findConnectedActionByIdempotencyKey(
      derivedKey,
    );
    let existingProposed: ConnectedActionRecord | null = null;
    if (existingByKey) {
      const owned = await store.findConnectedActionByIdForAccount(
        existingByKey.id,
        input.accountId,
      );
      if (owned) {
        if (owned.status !== "proposed") {
          result.action = owned;
          result.actionId = owned.id;
          result.connectedActionId = owned.id;
          result.status = owned.status;
          result.outcome =
            owned.status === "executed"
              ? "executed"
              : owned.status === "denied"
                ? "denied"
                : owned.status === "unknown"
                  ? "unknown"
                  : "failed";
          result.resultSummary = owned.resultSummary ?? "";
          result.approvalRequestId = owned.approvalRequestId;
          result.duplicate = true;
          return result;
        }
        if (!owned.approvalRequestId) {
          result.action = owned;
          result.actionId = owned.id;
          result.connectedActionId = owned.id;
          result.status = owned.status;
          result.outcome = "duplicate";
          result.resultSummary =
            owned.resultSummary ??
            "This action step was already started and is not retried automatically.";
          result.duplicate = true;
          return result;
        }
        existingProposed = owned;
      }
    }

    // Parameter validation at the boundary before policy/provider calls
    // (NFR-016): unknown or unpermitted parameters are rejected.
    const rawParameters: Record<string, unknown> = {
      ...(step.parameters ?? {}),
      ...(step.actionType === "purchase"
        ? {
            ...(step.amountMinor != null && step.parameters?.["amountMinor"] === undefined
              ? { amountMinor: step.amountMinor }
              : {}),
            ...(step.amountCurrency != null &&
            step.parameters?.["amountCurrency"] === undefined
              ? { amountCurrency: step.amountCurrency }
              : {}),
          }
        : {}),
    };
    const validated = validateActionParameters(step.actionType, rawParameters, {
      amountMinor: step.amountMinor,
      amountCurrency: step.amountCurrency,
    });

    if (!validated.ok) {
      const connectedAccount = await resolveConnectedAccount(
        input.accountId,
        step,
        step.actionType,
      );
      const failureMessage =
        !connectedAccount && step.actionType !== "other"
          ? step.actionType === "purchase"
            ? "No connected account is available for this purchase. Connect an account in Agent Controls and try again."
            : "No connected account is available. Connect an account in Agent Controls and try again."
          : validated.message;
      let action: ConnectedActionRecord | null = existingProposed;
      if (action) {
        action = await store.updateConnectedActionForAccount(
          action.id,
          input.accountId,
          {
            status: "failed",
            resultSummary: failureMessage.slice(0, 2000),
            completedAt: now(),
          },
        );
      } else if (connectedAccount) {
        const inserted = await store.insertConnectedActionIfAbsent({
          id: createId(),
          connectedAccountId: connectedAccount.id,
          approvalRequestId: step.approvalRequestId ?? null,
          personalAgentId,
          actionType: step.actionType,
          targetSummary: step.targetSummary.slice(0, 1000),
          amountMinor:
            step.actionType === "purchase" ? (step.amountMinor ?? null) : null,
          amountCurrency:
            step.actionType === "purchase"
              ? (step.amountCurrency ?? null)
              : null,
          idempotencyKey: derivedKey,
          status: "failed",
          resultSummary: failureMessage.slice(0, 2000),
          createdAt: now(),
          completedAt: now(),
        });
        action = inserted.action;
      }
      result.action = action;
      result.actionId = action?.id ?? null;
      result.connectedActionId = action?.id ?? null;
      result.status = "failed";
      result.outcome = "failed";
      result.resultSummary = failureMessage;
      if (action) {
        await appendActionAudit({
          accountId: input.accountId,
          personalAgentId,
          actorKind: "personalAgent",
          ...context,
          approvalRequestId: action.approvalRequestId,
          connectedActionId: action.id,
          summary: `Your personal agent did not take that action: ${failureMessage}`,
          outcome: "failed",
          undoStatus: "notApplicable",
        });
        emitEvt013(
          input.accountId,
          action.id,
          "failed",
          context.ownerSessionId ?? context.friendThreadId ?? input.accountId,
        );
      }
      await reportToOwner(
        account,
        personalAgentId,
        context,
        action?.id ?? null,
        "failed",
        `I couldn't take that action: ${failureMessage}`,
      );
      return result;
    }

    const amountMinor =
      step.actionType === "purchase"
        ? (validated.amountMinor ?? null)
        : null;
    const amountCurrency =
      step.actionType === "purchase"
        ? (validated.amountCurrency ?? null)
        : null;

    const actionCategory = step.actionCategory ?? actionCategoryFor(step.actionType);
    const groupIds = step.counterpartyAccountId
      ? (
          await store.listFriendGroupsContainingMember(
            input.accountId,
            step.counterpartyAccountId,
          )
        ).map((group) => group.id)
      : [];
    const rules = await store.listPolicyRulesForAccount(input.accountId);
    let decision: PolicyDecision = evaluatePolicy(rules, {
      actionCategory,
      counterpartyAccountId: step.counterpartyAccountId ?? null,
      counterpartyGroupIds: groupIds,
      amountMinor,
      amountCurrency,
      spendLimitMinor: account.spendLimitMinor,
      spendCurrency: account.spendCurrency,
      isContract: step.isContract,
    });
    if (decision.decision === "allow" && step.highRisk) {
      decision = {
        decision: "approvalRequired",
        reason: "approval-required-by-rule",
      };
    }
    if (
      decision.decision === "allow" &&
      actionCategory === "purchases" &&
      amountCurrency !== null &&
      account.spendLimitMinor !== null &&
      account.spendCurrency !== null &&
      amountCurrency !== account.spendCurrency
    ) {
      // Failing safe: when the spend limit currency cannot compare to
      // the purchase currency, the purchase waits for owner approval.
      decision = { decision: "approvalRequired", reason: "spend-limit" };
    }
    const approvalReason = approvalReasonForGate({
      decision,
      isContract: Boolean(step.isContract),
      amountMinor,
      amountCurrency,
      spendLimitMinor: account.spendLimitMinor,
      spendCurrency: account.spendCurrency,
      highRisk: step.highRisk === true,
    });

    if (decision.decision === "deny") {
      const connectedAccount = await resolveConnectedAccount(
        input.accountId,
        step,
        step.actionType,
      );
      let action: ConnectedActionRecord | null = existingProposed;
      if (action) {
        action = await store.updateConnectedActionForAccount(
          action.id,
          input.accountId,
          {
            status: "denied",
            resultSummary: "Not executed: policy does not permit this action.",
            completedAt: now(),
          },
        );
      } else if (connectedAccount) {
        const inserted = await store.insertConnectedActionIfAbsent({
          id: createId(),
          connectedAccountId: connectedAccount.id,
          approvalRequestId: step.approvalRequestId ?? null,
          personalAgentId,
          actionType: step.actionType,
          targetSummary: step.targetSummary.slice(0, 1000),
          amountMinor,
          amountCurrency,
          idempotencyKey: derivedKey,
          status: "denied",
          resultSummary: "Not executed: policy does not permit this action.",
          createdAt: now(),
          completedAt: now(),
        });
        action = inserted.action;
      }
      const summary =
        decision.reason === "denied-by-rule"
          ? "Your personal agent did not act because a policy rule you set denies that action."
          : "Your personal agent did not act because no policy rule permits that action.";
      await appendActionAudit({
        accountId: input.accountId,
        personalAgentId,
        actorKind: "personalAgent",
        ...context,
        approvalRequestId: step.approvalRequestId ?? null,
        connectedActionId: action?.id ?? null,
        summary,
        outcome: "denied",
        undoStatus: "notApplicable",
      });
      await reportToOwner(
        account,
        personalAgentId,
        context,
        action?.id ?? null,
        "denied",
        summary,
      );
      result.action = action;
      result.actionId = action?.id ?? null;
      result.connectedActionId = action?.id ?? null;
      result.status = "denied";
      result.outcome = "denied";
      result.resultSummary = summary;
      return result;
    }

    let approvalRequest: ApprovalRequestRecord | null = null;
    if (decision.decision === "approvalRequired") {
      if (step.approvalRequestId) {
        const candidate = await store.findApprovalRequestByIdForAccount(
          step.approvalRequestId,
          input.accountId,
        );
        if (candidate) {
          approvalRequest = candidate;
          if (
            candidate.status === "approved" &&
            approvalMatchesStep(
              candidate,
              step,
              actionCategory,
              step.actionType,
              amountMinor,
              amountCurrency,
            )
          ) {
            // Recorded approval covers this exact presented action.
          } else {
            approvalRequest = candidate;
          }
        }
      }
    } else if (existingProposed?.approvalRequestId) {
      // Policy now allows, but an earlier pending request may have been
      // the gate; recorded approval still covers the exact action.
      const candidate = await store.findApprovalRequestByIdForAccount(
        existingProposed.approvalRequestId,
        input.accountId,
      );
      if (candidate) approvalRequest = candidate;
    }

    let approvalCovers = false;
    if (approvalRequest) {
      if (
        approvalRequest.status === "approved" &&
        approvalMatchesStep(
          approvalRequest,
          step,
          actionCategory,
          step.actionType,
          amountMinor,
          amountCurrency,
        )
      ) {
        // One recorded approval covers only the one exact action it was
        // presented for (FEAT-007): an approved request already linked
        // to a different connected action never releases a later one.
        const linked = await store.listConnectedActionsForAccount(
          input.accountId,
        );
        const alreadyConsumed = linked.some(
          (row) =>
            row.approvalRequestId === approvalRequest?.id &&
            row.idempotencyKey !== derivedKey,
        );
        approvalCovers = !alreadyConsumed;
      } else if (approvalRequest.status === "denied") {
        let action: ConnectedActionRecord | null = existingProposed;
        if (action) {
          action = await store.updateConnectedActionForAccount(
            action.id,
            input.accountId,
            {
              status: "denied",
              resultSummary: "You denied this action, so it was not taken.",
              completedAt: now(),
            },
          );
        }
        const summary = "You denied this action, so your personal agent did not take it.";
        await appendActionAudit({
          accountId: input.accountId,
          personalAgentId,
          actorKind: "personalAgent",
          ...context,
          approvalRequestId: approvalRequest.id,
          connectedActionId: action?.id ?? null,
          summary,
          outcome: "denied",
          undoStatus: "notApplicable",
        });
        await reportToOwner(
          account,
          personalAgentId,
          context,
          action?.id ?? null,
          "denied",
          summary,
        );
        result.action = action;
        result.actionId = action?.id ?? null;
        result.connectedActionId = action?.id ?? null;
        result.approvalRequestId = approvalRequest.id;
        result.status = "denied";
        result.outcome = "denied";
        result.resultSummary = summary;
        return result;
      }
    }

    if (decision.decision === "approvalRequired" && !approvalCovers) {
      // Create or reuse the exact pending approval request; no provider
      // call happens and the connected action stays proposed/denied.
      let pending = approvalRequest;
      if (!pending || pending.status !== "pending") {
        // An approved request that did not cover this action never
        // releases a different action (FEAT-007 exactness).
        const approvalId = `approval-for-action:${derivedKey}`.slice(0, 255);
        const existingApproval =
          await store.findApprovalRequestByIdForAccount(
            approvalId,
            input.accountId,
          );
        if (existingApproval) {
          pending = existingApproval;
        } else {
          let counterpartyLabel = step.counterpartyLabel ?? null;
          if (!counterpartyLabel && step.counterpartyAccountId) {
            const counterparty = await store.findAccountById(
              step.counterpartyAccountId,
            );
            counterpartyLabel = counterparty?.displayName ?? null;
          }
          pending = await store.insertApprovalRequest({
            id: approvalId,
            accountId: input.accountId,
            personalAgentId,
            ownerSessionId: context.ownerSessionId,
            friendThreadId: context.friendThreadId,
            actionCategory,
            actionType: approvalActionTypeFor(
              step.actionType,
              Boolean(step.isContract),
            ),
            actionSummary: step.targetSummary.slice(0, 1000),
            counterpartyLabel: (
              counterpartyLabel ?? defaultCounterpartyLabel(step.actionType)
            ).slice(0, 200),
            amountMinor,
            amountCurrency,
            approvalReason,
            status: "pending",
            decidedAt: null,
            createdAt: now(),
          });
        }
      }
      approvalRequest = pending;

      // A redelivered step still waiting on the same pending approval
      // returns the recorded state without a second audit/message.
      if (
        existingProposed &&
        pending.status === "pending" &&
        existingProposed.approvalRequestId === pending.id
      ) {
        result.action = existingProposed;
        result.actionId = existingProposed.id;
        result.connectedActionId = existingProposed.id;
        result.approvalRequestId = pending.id;
        result.status = existingProposed.status;
        result.outcome = "approvalRequired";
        result.resultSummary = "This action is waiting for your approval.";
        result.duplicate = true;
        return result;
      }

      let action: ConnectedActionRecord | null = existingProposed;
      if (!action) {
        const connectedAccount = await resolveConnectedAccount(
          input.accountId,
          step,
          step.actionType,
        );
        if (connectedAccount) {
          const inserted = await store.insertConnectedActionIfAbsent({
            id: createId(),
            connectedAccountId: connectedAccount.id,
            approvalRequestId: pending.id,
            personalAgentId,
            actionType: step.actionType,
            targetSummary: step.targetSummary.slice(0, 1000),
            amountMinor,
            amountCurrency,
            idempotencyKey: derivedKey,
            status: "proposed",
            resultSummary: null,
            createdAt: now(),
            completedAt: null,
          });
          action = inserted.action;
          if (!inserted.created) {
            result.action = action;
            result.actionId = action.id;
            result.connectedActionId = action.id;
            result.status = action.status;
            result.outcome =
              action.status === "proposed" ? "approvalRequired" : "duplicate";
            result.resultSummary = action.resultSummary ?? "";
            result.approvalRequestId = action.approvalRequestId;
            result.duplicate = true;
            return result;
          }
        }
      } else if (action.approvalRequestId !== pending.id) {
        action = await store.updateConnectedActionForAccount(
          action.id,
          input.accountId,
          { approvalRequestId: pending.id },
        );
      }

      const summary =
        "Your personal agent needs your approval before taking that action.";
      await appendActionAudit({
        accountId: input.accountId,
        personalAgentId,
        actorKind: "personalAgent",
        ...context,
        approvalRequestId: pending.id,
        connectedActionId: action?.id ?? null,
        summary,
        outcome: "approvalRequired",
        undoStatus: "notApplicable",
      });
      await reportToOwner(
        account,
        personalAgentId,
        context,
        action?.id ?? null,
        "approvalRequired",
        "That action needs your approval first. I've created an approval request and won't proceed until you decide.",
      );
      result.action = action;
      result.actionId = action?.id ?? null;
      result.connectedActionId = action?.id ?? null;
      result.approvalRequestId = pending.id;
      result.status = action?.status ?? "proposed";
      result.outcome = "approvalRequired";
      result.resultSummary = summary;
      return result;
    }

    const connectedAccount = await resolveConnectedAccount(
      input.accountId,
      step,
      step.actionType,
    );
    if (!connectedAccount) {
      const summary =
        step.actionType === "purchase"
          ? "No connected account is available for this purchase. Connect an account in Agent Controls and try again."
          : "No connected account is available. Connect an account in Agent Controls and try again.";
      await appendActionAudit({
        accountId: input.accountId,
        personalAgentId,
        actorKind: "personalAgent",
        ...context,
        approvalRequestId: approvalRequest?.id ?? step.approvalRequestId ?? null,
        connectedActionId: null,
        summary,
        outcome: "failed",
        undoStatus: "notApplicable",
      });
      await reportToOwner(
        account,
        personalAgentId,
        context,
        null,
        "failed",
        `I couldn't take that action. ${summary}`,
      );
      result.status = "failed";
      result.outcome = "failed";
      result.resultSummary = summary;
      return result;
    }

    const reconnectInfo = (): RevokedAccountInfo => ({
      connectedAccountId: connectedAccount.id,
      provider: connectedAccount.provider,
      providerAccountLabel: connectedAccount.providerAccountLabel,
    });
    const reconnectText = `Access to ${connectedAccount.providerAccountLabel} (${providerLabel(connectedAccount.provider)}) was revoked. Reconnect that account in Agent Controls to continue.`;

    if (connectedAccount.status !== "connected") {
      const inserted = await store.insertConnectedActionIfAbsent({
        id: createId(),
        connectedAccountId: connectedAccount.id,
        approvalRequestId: approvalRequest?.id ?? step.approvalRequestId ?? null,
        personalAgentId,
        actionType: step.actionType,
        targetSummary: step.targetSummary.slice(0, 1000),
        amountMinor,
        amountCurrency,
        idempotencyKey: derivedKey,
        status: "failed",
        resultSummary: reconnectText.slice(0, 2000),
        createdAt: now(),
        completedAt: now(),
      });
      const action = inserted.action;
      if (inserted.created) {
        await appendActionAudit({
          accountId: input.accountId,
          personalAgentId,
          actorKind: "personalAgent",
          ...context,
          approvalRequestId: action.approvalRequestId,
          connectedActionId: action.id,
          summary: reconnectText,
          outcome: "failed",
          undoStatus: "notApplicable",
        });
        emitEvt013(
          input.accountId,
          action.id,
          "failed",
          context.ownerSessionId ?? context.friendThreadId ?? input.accountId,
        );
        await reportToOwner(
          account,
          personalAgentId,
          context,
          action.id,
          "revoked",
          `I couldn't use ${connectedAccount.providerAccountLabel} because access to that ${providerLabel(connectedAccount.provider)} account was revoked. Reconnect it in Agent Controls and I can try again.`,
        );
      }
      result.action = action;
      result.actionId = action.id;
      result.connectedActionId = action.id;
      result.status = "failed";
      result.outcome = "failed";
      result.resultSummary = reconnectText;
      result.revokedAccount = reconnectInfo();
      return result;
    }

    const adapter:
      | OAuthProviderAdapter
      | PaymentProviderAdapter
      | undefined =
      step.actionType === "purchase"
        ? providers.stripe
        : connectedAccount.provider === "google"
          ? providers.google
          : providers.microsoft;
    if (!adapter || !adapter.supportsAction(step.actionType)) {
      const summary =
        "Your connected provider does not support that action. Nothing was executed for this step.";
      let action: ConnectedActionRecord;
      if (existingProposed) {
        action =
          (await store.updateConnectedActionForAccount(
            existingProposed.id,
            input.accountId,
            {
              status: "failed",
              resultSummary: summary,
              completedAt: now(),
            },
          )) ?? existingProposed;
      } else {
        action = (
          await store.insertConnectedActionIfAbsent({
            id: createId(),
            connectedAccountId: connectedAccount.id,
            approvalRequestId:
              approvalRequest?.id ?? step.approvalRequestId ?? null,
            personalAgentId,
            actionType: step.actionType,
            targetSummary: step.targetSummary.slice(0, 1000),
            amountMinor,
            amountCurrency,
            idempotencyKey: derivedKey,
            status: "failed",
            resultSummary: summary,
            createdAt: now(),
            completedAt: now(),
          })
        ).action;
      }
      await appendActionAudit({
        accountId: input.accountId,
        personalAgentId,
        actorKind: "personalAgent",
        ...context,
        approvalRequestId: action.approvalRequestId,
        connectedActionId: action.id,
        summary,
        outcome: "failed",
        undoStatus: "notApplicable",
      });
      emitEvt013(
        input.accountId,
        action.id,
        "failed",
        context.ownerSessionId ?? context.friendThreadId ?? input.accountId,
      );
      await reportToOwner(
        account,
        personalAgentId,
        context,
        action.id,
        "failed",
        `That action isn't supported by ${providerLabel(connectedAccount.provider)}. Nothing was executed for it.`,
      );
      result.action = action;
      result.actionId = action.id;
      result.connectedActionId = action.id;
      result.status = "failed";
      result.outcome = "failed";
      result.resultSummary = summary;
      return result;
    }

    const storedTokens = await secretsStore.get<StoredProviderTokens>(
      connectedAccount.secretReference,
    );
    if (!storedTokens || storedTokens.accessToken.trim() === "") {
      const at = now();
      await store.updateConnectedAccountForAccount(
        connectedAccount.id,
        input.accountId,
        { status: "expired", revokedAt: at, updatedAt: at },
      );
      await secretsStore.delete(connectedAccount.secretReference).catch(() => undefined);
      const inserted = await store.insertConnectedActionIfAbsent({
        id: createId(),
        connectedAccountId: connectedAccount.id,
        approvalRequestId: approvalRequest?.id ?? step.approvalRequestId ?? null,
        personalAgentId,
        actionType: step.actionType,
        targetSummary: step.targetSummary.slice(0, 1000),
        amountMinor,
        amountCurrency,
        idempotencyKey: derivedKey,
        status: "failed",
        resultSummary: reconnectText.slice(0, 2000),
        createdAt: now(),
        completedAt: now(),
      });
      const action = inserted.action;
      if (inserted.created) {
        await appendActionAudit({
          accountId: input.accountId,
          personalAgentId,
          actorKind: "personalAgent",
          ...context,
          approvalRequestId: action.approvalRequestId,
          connectedActionId: action.id,
          summary: reconnectText,
          outcome: "failed",
          undoStatus: "notApplicable",
        });
        emitEvt013(
          input.accountId,
          action.id,
          "failed",
          context.ownerSessionId ?? context.friendThreadId ?? input.accountId,
        );
        await reportToOwner(
          account,
          personalAgentId,
          context,
          action.id,
          "revoked",
          `I couldn't use ${connectedAccount.providerAccountLabel} because access to that ${providerLabel(connectedAccount.provider)} account was revoked. Reconnect it in Agent Controls and I can try again.`,
        );
      }
      result.action = action;
      result.actionId = action.id;
      result.connectedActionId = action.id;
      result.status = "failed";
      result.outcome = "failed";
      result.resultSummary = reconnectText;
      result.revokedAccount = reconnectInfo();
      return result;
    }

    // Persist the step with its idempotency key before any provider call
    // (NFR-022): a crash or redelivery sees the recorded row.
    let action: ConnectedActionRecord;
    if (existingProposed) {
      const updated = await store.updateConnectedActionForAccount(
        existingProposed.id,
        input.accountId,
        {
          approvalRequestId:
            approvalRequest?.id ?? existingProposed.approvalRequestId,
          status: "proposed",
          resultSummary: null,
          completedAt: null,
        },
      );
      if (!updated) {
        result.resultSummary = "The action is no longer available.";
        return result;
      }
      action = updated;
    } else {
      const inserted = await store.insertConnectedActionIfAbsent({
        id: createId(),
        connectedAccountId: connectedAccount.id,
        approvalRequestId:
          approvalRequest?.id ?? step.approvalRequestId ?? null,
        personalAgentId,
        actionType: step.actionType,
        targetSummary: step.targetSummary.slice(0, 1000),
        amountMinor,
        amountCurrency,
        idempotencyKey: derivedKey,
        status: "proposed",
        resultSummary: null,
        createdAt: now(),
        completedAt: null,
      });
      if (!inserted.created) {
        result.action = inserted.action;
        result.actionId = inserted.action.id;
        result.connectedActionId = inserted.action.id;
        result.status = inserted.action.status;
        result.outcome = "duplicate";
        result.duplicate = true;
        result.resultSummary = inserted.action.resultSummary ?? "";
        return result;
      }
      action = inserted.action;
    }

    const providerInput: ProviderActionInput = {
      actionType: step.actionType,
      parameters: validated.parameters,
      idempotencyKey: derivedKey,
      connectedActionId: action.id,
      connectedAccountId: connectedAccount.id,
      accessToken: storedTokens.accessToken,
      ...(account.email ? { ownerEmail: account.email } : {}),
    };

    result.providerCalled = true;
    try {
      const providerResult = await adapter.executeAction(providerInput);
      const at = now();
      const updated = await store.updateConnectedActionForAccount(
        action.id,
        input.accountId,
        {
          status: "executed",
          resultSummary: providerResult.summary.slice(0, 2000),
          completedAt: at,
        },
      );
      action = updated ?? action;
      if (providerResult.undoSupported && providerResult.undoMetadata) {
        await secretsStore.put(undoSecretKey(action.id), {
          provider: connectedAccount.provider,
          actionType: step.actionType,
          undoMetadata: providerResult.undoMetadata,
          idempotencyKey: `undo:${action.id}`,
        });
      }
      const undoStatus: UndoStatus = providerResult.undoSupported
        ? "available"
        : "unavailable";
      await appendActionAudit({
        accountId: input.accountId,
        personalAgentId,
        actorKind: "personalAgent",
        ...context,
        approvalRequestId: action.approvalRequestId,
        connectedActionId: action.id,
        summary: providerResult.summary,
        outcome: "completed",
        undoStatus,
      });
      emitEvt013(
        input.accountId,
        action.id,
        "executed",
        context.ownerSessionId ?? context.friendThreadId ?? input.accountId,
      );
      await reportToOwner(
        account,
        personalAgentId,
        context,
        action.id,
        "executed",
        providerResult.summary,
      );
      result.action = action;
      result.actionId = action.id;
      result.connectedActionId = action.id;
      result.status = "executed";
      result.outcome = "executed";
      result.resultSummary = providerResult.summary;
      result.undoSupported = providerResult.undoSupported;
      return result;
    } catch (error) {
      let providerError =
        error instanceof ProviderError
          ? error
          : new ProviderError(
              step.actionType === "purchase" ? "unknown-outcome" : "unavailable",
              "The connected provider could not complete that action.",
            );
      if (
        step.actionType === "purchase" &&
        (providerError.kind === "unavailable" ||
          providerError.kind === "invalid-response")
      ) {
        // A transport/availability failure after a purchase request can
        // leave the charge outcome unknown; never retry automatically.
        providerError = new ProviderError(
          "unknown-outcome",
          "We couldn't confirm whether the purchase went through. It was not retried automatically.",
        );
      }
      const at = now();
      if (providerError.kind === "auth-revoked") {
        await store.updateConnectedAccountForAccount(
          connectedAccount.id,
          input.accountId,
          { status: "revoked", revokedAt: at, updatedAt: at },
        );
        await secretsStore
          .delete(connectedAccount.secretReference)
          .catch(() => undefined);
        const updated = await store.updateConnectedActionForAccount(
          action.id,
          input.accountId,
          {
            status: "failed",
            resultSummary: reconnectText.slice(0, 2000),
            completedAt: at,
          },
        );
        action = updated ?? action;
        await appendActionAudit({
          accountId: input.accountId,
          personalAgentId,
          actorKind: "personalAgent",
          ...context,
          approvalRequestId: action.approvalRequestId,
          connectedActionId: action.id,
          summary: reconnectText,
          outcome: "failed",
          undoStatus: "notApplicable",
        });
        emitEvt013(
          input.accountId,
          action.id,
          "failed",
          context.ownerSessionId ?? context.friendThreadId ?? input.accountId,
        );
        await reportToOwner(
          account,
          personalAgentId,
          context,
          action.id,
          "revoked",
          `I couldn't use ${connectedAccount.providerAccountLabel} because access to that ${providerLabel(connectedAccount.provider)} account was revoked. Reconnect it in Agent Controls and I can try again.`,
        );
        result.action = action;
        result.actionId = action.id;
        result.connectedActionId = action.id;
        result.status = "failed";
        result.outcome = "failed";
        result.resultSummary = reconnectText;
        result.revokedAccount = reconnectInfo();
        return result;
      }

      if (providerError.kind === "unknown-outcome") {
        const summary =
          "We couldn't confirm whether the purchase went through. It won't be retried automatically; please tell me how you want to proceed.";
        const updated = await store.updateConnectedActionForAccount(
          action.id,
          input.accountId,
          {
            status: "unknown",
            resultSummary: summary,
            completedAt: null,
          },
        );
        action = updated ?? action;
        await appendActionAudit({
          accountId: input.accountId,
          personalAgentId,
          actorKind: "personalAgent",
          ...context,
          approvalRequestId: action.approvalRequestId,
          connectedActionId: action.id,
          summary,
          outcome: "failed",
          undoStatus: "unavailable",
        });
        emitEvt013(
          input.accountId,
          action.id,
          "failed",
          context.ownerSessionId ?? context.friendThreadId ?? input.accountId,
        );
        await reportToOwner(
          account,
          personalAgentId,
          context,
          action.id,
          "unknown",
          "The purchase outcome is unknown because the payment provider did not confirm it. I won't retry it automatically — tell me how you want to proceed.",
        );
        result.action = action;
        result.actionId = action.id;
        result.connectedActionId = action.id;
        result.status = "unknown";
        result.outcome = "unknown";
        result.resultSummary = summary;
        return result;
      }

      const failureSummary = providerError.message;
      const updated = await store.updateConnectedActionForAccount(
        action.id,
        input.accountId,
        {
          status: "failed",
          resultSummary: failureSummary.slice(0, 2000),
          completedAt: at,
        },
      );
      action = updated ?? action;
      await appendActionAudit({
        accountId: input.accountId,
        personalAgentId,
        actorKind: "personalAgent",
        ...context,
        approvalRequestId: action.approvalRequestId,
        connectedActionId: action.id,
        summary: failureSummary,
        outcome: "failed",
        undoStatus: "notApplicable",
      });
      emitEvt013(
        input.accountId,
        action.id,
        "failed",
        context.ownerSessionId ?? context.friendThreadId ?? input.accountId,
      );
      await reportToOwner(
        account,
        personalAgentId,
        context,
        action.id,
        "failed",
        `I couldn't complete that action: ${failureSummary}`,
      );
      result.action = action;
      result.actionId = action.id;
      result.connectedActionId = action.id;
      result.status = "failed";
      result.outcome = "failed";
      result.resultSummary = failureSummary;
      return result;
    }
  }

  async function executeSteps(
    input: ExecuteConnectedActionsInput,
  ): Promise<ExecuteConnectedActionsResult> {
    const results: ConnectedActionStepResult[] = [];
    let stopped = false;
    let revokedInfo: RevokedAccountInfo | null = null;
    for (let index = 0; index < input.steps.length; index += 1) {
      const step = input.steps[index] as ConnectedActionStep;
      if (stopped && revokedInfo) {
        const summary = `Not attempted because access to ${revokedInfo.providerAccountLabel} (${providerLabel(revokedInfo.provider)}) was revoked.`;
        const skipped = baseResult(
          index,
          step.idempotencyKey ?? "skipped",
          step,
        );
        skipped.status = "skipped";
        skipped.outcome = "skipped";
        skipped.resultSummary = summary;
        results.push(skipped);
        const skippedAgentId =
          input.personalAgentId ??
          step.personalAgentId ??
          (await store.findPersonalAgentByAccountId(input.accountId))?.id ??
          null;
        await appendActionAudit({
          accountId: input.accountId,
          personalAgentId: skippedAgentId,
          actorKind: skippedAgentId ? "personalAgent" : "system",
          ownerSessionId:
            step.ownerSessionId ?? input.ownerSessionId ?? null,
          friendThreadId:
            step.friendThreadId ?? input.friendThreadId ?? null,
          approvalRequestId: step.approvalRequestId ?? null,
          connectedActionId: null,
          summary,
          outcome: "failed",
          undoStatus: "notApplicable",
        });
        continue;
      }
      const stepResult = await executeSingleStep(input, step, index);
      results.push(stepResult);
      if (stepResult.revokedAccount) {
        stopped = true;
        revokedInfo = stepResult.revokedAccount;
      }
    }
    return {
      results,
      stopped,
      ...(stopped ? { stopReason: "revoked" as const } : {}),
    };
  }

  return {
    executeSteps,

    async listConnectedActions(
      actor: ActorContext,
    ): Promise<ConnectedActionProjection[]> {
      const rows = await store.listConnectedActionsForAccount(
        actor.account.id,
      );
      return rows.map(toConnectedActionProjection);
    },

    async getConnectedAction(
      actor: ActorContext,
      connectedActionId: string,
    ): Promise<ConnectedActionProjection> {
      const row = await store.findConnectedActionByIdForAccount(
        connectedActionId,
        actor.account.id,
      );
      if (!row) throw new NotFoundError();
      return toConnectedActionProjection(row);
    },

    async executeAction(
      input: ExecuteConnectedActionInput,
    ): Promise<ConnectedActionStepResult> {
      const batch = await executeSteps({
        accountId: input.accountId,
        personalAgentId: input.personalAgentId ?? null,
        ownerSessionId: input.ownerSessionId ?? null,
        friendThreadId: input.friendThreadId ?? null,
        steps: [input],
      });
      return batch.results[0] as ConnectedActionStepResult;
    },

    /**
     * Undo support for C-051: reverses an eligible provider-supported
     * action using the stored provider resource metadata. Never mutates
     * the original action-log entry.
     */
    async undoConnectedAction(input: {
      accountId: string;
      actionLogEntry: ActionLogRecord;
      connectedAction: ConnectedActionRecord;
    }): Promise<{
      status: "undone" | "unavailable" | "failed";
      summary: string;
      providerCalled: boolean;
    }> {
      const { connectedAction } = input;
      if (
        input.actionLogEntry.undoStatus !== "available" ||
        connectedAction.status !== "executed"
      ) {
        return {
          status: "unavailable",
          summary: "Undo is unavailable for that action.",
          providerCalled: false,
        };
      }
      const undoRecord = await secretsStore.get<{
        provider: string;
        actionType: ConnectedActionType;
        undoMetadata: Record<string, unknown>;
      }>(undoSecretKey(connectedAction.id));
      if (!undoRecord) {
        return {
          status: "unavailable",
          summary: "Undo is unavailable for that action.",
          providerCalled: false,
        };
      }
      const account = await store.findConnectedAccountByIdForAccount(
        connectedAction.connectedAccountId,
        input.accountId,
      );
      if (!account || account.status !== "connected") {
        return {
          status: "failed",
          summary:
            "I couldn't undo that because the connected account is no longer available.",
          providerCalled: false,
        };
      }
      const tokens = await secretsStore.get<StoredProviderTokens>(
        account.secretReference,
      );
      if (!tokens) {
        return {
          status: "failed",
          summary:
            "I couldn't undo that because the connected account needs to be reconnected.",
          providerCalled: false,
        };
      }
      const adapter:
        | OAuthProviderAdapter
        | PaymentProviderAdapter
        | undefined =
        connectedAction.actionType === "purchase"
          ? providers.stripe
          : account.provider === "google"
            ? providers.google
            : providers.microsoft;
      if (!adapter) {
        return {
          status: "failed",
          summary: "I couldn't undo that because the provider is unavailable.",
          providerCalled: false,
        };
      }
      const undoInput: ProviderUndoInput = {
        actionType: connectedAction.actionType,
        undoMetadata: undoRecord.undoMetadata,
        idempotencyKey: `undo:${input.actionLogEntry.id}`,
        connectedActionId: connectedAction.id,
        accessToken: tokens.accessToken,
      };
      try {
        const undone = await adapter.undoAction(undoInput);
        return {
          status: "undone",
          summary: undone.summary,
          providerCalled: true,
        };
      } catch (error) {
        if (error instanceof ProviderError && error.kind === "unsupported") {
          return {
            status: "unavailable",
            summary: "Undo is unavailable for that action.",
            providerCalled: false,
          };
        }
        const summary =
          error instanceof ProviderError
            ? error.message
            : "The provider could not undo that action.";
        return { status: "failed", summary, providerCalled: true };
      }
    },
  };
}

export type ConnectedActionService = ReturnType<
  typeof createConnectedActionService
>;
