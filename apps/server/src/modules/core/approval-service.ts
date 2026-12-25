import { BadRequestError, ConflictError, NotFoundError } from "../../shared/errors.js";
import type { ActorContext } from "./auth-service.js";
import type { CoreDeps } from "./service-context.js";
import { emitTelemetry } from "./service-context.js";
import {
  toApprovalRequestProjection,
  type ApprovalRequestProjection,
} from "./projections.js";
import type { ApprovalRequestRecord, ApprovalStatus } from "./repository.js";

export type ApprovalDecisionCallback = (
  request: ApprovalRequestRecord,
  actor: ActorContext,
  decision: "approved" | "denied",
) => Promise<void>;

/**
 * Approval requests (C-041..C-043, FEAT-007, NFR-019): the owner
 * reviews the exact gated action and records an approval or denial.
 * Decisions land only from pending — a second decision is a 409
 * conflict and never overwrites the recorded one — and the decision
 * plus its append-only audit entry commit in one transaction, with
 * EVT-012 emitted for the recorded decision. Pending never expires
 * into approval. Creation happens only at a genuine policy gate
 * (the orchestrator's session-turn gate); nothing is seeded here.
 */

export function createApprovalService(
  deps: CoreDeps,
  options: { onDecisionRecorded?: ApprovalDecisionCallback } = {},
) {
  const { store, now, createId } = deps;

  /**
   * Resolves the requester's owner display name from the PersonalAgent's
   * owning Account, scoped to the request's owner (C-041..C-043
   * frozen-revision-1). A missing agent or account is a data-integrity
   * failure: fail closed with a structured 500 instead of crashing or
   * serving a broken projection.
   */
  async function projectApproval(
    record: ApprovalRequestRecord,
  ): Promise<ApprovalRequestProjection> {
    const requesterDisplayName =
      await store.findPersonalAgentOwnerDisplayName(
        record.personalAgentId,
        record.accountId,
      );
    if (requesterDisplayName === null) {
      throw new Error("approval requester account missing");
    }
    return toApprovalRequestProjection(record, requesterDisplayName);
  }

  return {
    async listApprovalRequests(
      actor: ActorContext,
      status?: ApprovalStatus,
    ): Promise<ApprovalRequestProjection[]> {
      // C-041 documents no 400 for a bad filter value: an unknown
      // status matches no requests and returns an empty list.
      if (
        status !== undefined &&
        status !== "pending" &&
        status !== "approved" &&
        status !== "denied"
      ) {
        return [];
      }
      const requests = await store.listApprovalRequestsForAccount(
        actor.account.id,
        status,
      );
      return Promise.all(requests.map((request) => projectApproval(request)));
    },

    async getApprovalRequest(
      actor: ActorContext,
      approvalRequestId: string,
    ): Promise<ApprovalRequestProjection> {
      const request = await store.findApprovalRequestByIdForAccount(
        approvalRequestId,
        actor.account.id,
      );
      if (!request) throw new NotFoundError();
      return projectApproval(request);
    },

    async recordApprovalDecision(
      actor: ActorContext,
      approvalRequestId: string,
      status: string,
    ): Promise<ApprovalRequestProjection> {
      if (status !== "approved" && status !== "denied") {
        throw new BadRequestError("Approve or deny this request.");
      }
      const at = now();
      const result = await store.recordApprovalDecisionForAccount(
        approvalRequestId,
        actor.account.id,
        { status, decidedAt: at },
        {
          id: createId(),
          accountId: actor.account.id,
          personalAgentId: null,
          actorKind: "owner",
          ownerSessionId: null,
          friendThreadId: null,
          approvalRequestId,
          connectedActionId: null,
          summary:
            status === "approved"
              ? "You approved an action your personal agent requested."
              : "You denied an action your personal agent requested.",
          outcome: status === "approved" ? "recorded" : "denied",
          undoStatus: "notApplicable",
          relatedEntryId: null,
          createdAt: at,
        },
      );
      if (result.kind === "not-found") throw new NotFoundError();
      if (result.kind === "already-decided") {
        throw new ConflictError(
          "This request already has a recorded decision.",
        );
      }
      emitTelemetry(deps, {
        eventId: "EVT-012",
        userId: actor.account.id,
        sessionId: actor.sessionId,
        locale: actor.account.locale,
        properties: { approvalRequestId, decision: status },
      });
      if (options.onDecisionRecorded) {
        try {
          await options.onDecisionRecorded(result.request, actor, status);
        } catch {
          // The recorded decision stands; the connected-action path logs
          // its own failure outcome and never retries automatically.
        }
      }
      return projectApproval(result.request);
    },
  };
}

export type ApprovalService = ReturnType<typeof createApprovalService>;
