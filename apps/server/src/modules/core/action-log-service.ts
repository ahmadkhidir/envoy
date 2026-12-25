import { NotFoundError } from "../../shared/errors.js";
import type { ActorContext } from "./auth-service.js";
import {
  toActionLogEntryProjection,
  type ActionLogEntryProjection,
} from "./projections.js";
import type {
  ActionLogRecord,
  ConnectedActionRecord,
} from "./repository.js";
import { emitTelemetry, type CoreDeps } from "./service-context.js";

/**
 * Action log reads and undo (FEAT-009, C-049..C-051, NFR-019/NFR-033).
 *
 * The log is append-only and owner-scoped: list is newest first, detail
 * is owner-scoped 404, and undo never mutates the original entry. An
 * eligible provider-supported action is reversed through the Tools
 * layer and a new entry referencing relatedEntryId records the undone
 * result; failed or unavailable undo also appends its own entry.
 */

export interface ActionUndoHandler {
  undoConnectedAction(input: {
    accountId: string;
    actionLogEntry: ActionLogRecord;
    connectedAction: ConnectedActionRecord;
  }): Promise<{
    status: "undone" | "unavailable" | "failed";
    summary: string;
    providerCalled: boolean;
  }>;
}

export function createActionLogService(
  deps: CoreDeps,
  options: { undoHandler?: ActionUndoHandler } = {},
) {
  const { store, now, createId } = deps;

  /**
   * C-049/C-050 project the acting PersonalAgent's owner display name
   * when personalAgentId is present (frozen-revision-1). The lookup is
   * owner-scoped to the entry's account and fails closed to an absent
   * optional field when the agent or account is missing.
   */
  async function projectEntry(
    entry: ActionLogRecord,
  ): Promise<ActionLogEntryProjection> {
    if (entry.personalAgentId === null) {
      return toActionLogEntryProjection(entry);
    }
    const actorDisplayName = await store.findPersonalAgentOwnerDisplayName(
      entry.personalAgentId,
      entry.accountId,
    );
    return toActionLogEntryProjection(
      entry,
      actorDisplayName ?? undefined,
    );
  }

  async function appendUndoEntry(
    actor: ActorContext,
    original: ActionLogRecord,
    fields: {
      summary: string;
      outcome: ActionLogRecord["outcome"];
      undoStatus: ActionLogRecord["undoStatus"];
    },
  ): Promise<ActionLogRecord> {
    const entry: ActionLogRecord = {
      id: createId(),
      accountId: actor.account.id,
      personalAgentId: original.personalAgentId,
      actorKind: "owner",
      ownerSessionId: original.ownerSessionId,
      friendThreadId: original.friendThreadId,
      approvalRequestId: original.approvalRequestId,
      connectedActionId: original.connectedActionId,
      summary: fields.summary.slice(0, 2000),
      outcome: fields.outcome,
      undoStatus: fields.undoStatus,
      relatedEntryId: original.id,
      createdAt: now(),
    };
    return store.appendActionLogEntry(entry);
  }

  return {
    async listActionLog(
      actor: ActorContext,
    ): Promise<ActionLogEntryProjection[]> {
      const entries = await store.listActionLogEntriesForAccount(
        actor.account.id,
      );
      // Store returns newest first; re-sort defensively for both
      // implementations (stable tie order keeps later appends first).
      const ordered = [...entries]
        .map((entry, index) => ({ entry, index }))
        .sort((a, b) => {
          const byTime =
            b.entry.createdAt.getTime() - a.entry.createdAt.getTime();
          if (byTime !== 0) return byTime;
          return b.index - a.index;
        })
        .map((row) => row.entry);
      return Promise.all(ordered.map((entry) => projectEntry(entry)));
    },

    async getActionLogEntry(
      actor: ActorContext,
      actionLogEntryId: string,
    ): Promise<ActionLogEntryProjection> {
      const entry = await store.findActionLogEntryByIdForAccount(
        actionLogEntryId,
        actor.account.id,
      );
      if (!entry) throw new NotFoundError();
      return projectEntry(entry);
    },

    async undoActionLogEntry(
      actor: ActorContext,
      actionLogEntryId: string,
    ): Promise<ActionLogEntryProjection> {
      const original = await store.findActionLogEntryByIdForAccount(
        actionLogEntryId,
        actor.account.id,
      );
      if (!original) throw new NotFoundError();

      const existing = await store.listActionLogEntriesForAccount(
        actor.account.id,
      );
      const alreadyUndone = existing.some(
        (entry) =>
          entry.relatedEntryId === original.id && entry.outcome === "undone",
      );
      if (alreadyUndone) {
        const entry = await appendUndoEntry(actor, original, {
          summary: "That action was already undone.",
          outcome: "undoUnavailable",
          undoStatus: "unavailable",
        });
        return toActionLogEntryProjection(entry);
      }

      if (
        original.undoStatus !== "available" ||
        !original.connectedActionId ||
        !options.undoHandler
      ) {
        const entry = await appendUndoEntry(actor, original, {
          summary: "Undo is unavailable for that action.",
          outcome: "undoUnavailable",
          undoStatus: "unavailable",
        });
        return toActionLogEntryProjection(entry);
      }

      const connectedAction = await store.findConnectedActionByIdForAccount(
        original.connectedActionId,
        actor.account.id,
      );
      if (!connectedAction) {
        const entry = await appendUndoEntry(actor, original, {
          summary: "Undo is unavailable for that action.",
          outcome: "undoUnavailable",
          undoStatus: "unavailable",
        });
        return toActionLogEntryProjection(entry);
      }

      const undoResult = await options.undoHandler.undoConnectedAction({
        accountId: actor.account.id,
        actionLogEntry: original,
        connectedAction,
      });
      if (undoResult.status === "undone") {
        const entry = await appendUndoEntry(actor, original, {
          summary: undoResult.summary,
          outcome: "undone",
          undoStatus: "undone",
        });
        emitTelemetry(deps, {
          eventId: "EVT-011",
          userId: actor.account.id,
          sessionId: actor.sessionId,
          locale: actor.account.locale,
          properties: {
            actionLogEntryId: original.id,
            overrideKind: "reversed",
          },
        });
        return toActionLogEntryProjection(entry);
      }
      if (undoResult.status === "unavailable") {
        const entry = await appendUndoEntry(actor, original, {
          summary: undoResult.summary,
          outcome: "undoUnavailable",
          undoStatus: "unavailable",
        });
        return toActionLogEntryProjection(entry);
      }
      const entry = await appendUndoEntry(actor, original, {
        summary: undoResult.summary,
        outcome: "failed",
        undoStatus: "failed",
      });
      return toActionLogEntryProjection(entry);
    },
  };
}

export type ActionLogService = ReturnType<typeof createActionLogService>;
