import { BadRequestError, NotFoundError } from "../../shared/errors.js";
import type { ActorContext } from "./auth-service.js";
import type { SafetyReasonCode } from "./repository.js";
import type { CoreDeps } from "./service-context.js";
import {
  toSafetyReportProjection,
  type SafetyReportProjection,
} from "./projections.js";

/**
 * Safety reports (C-052, FEAT-011, NFR-019): a report that omits
 * reasonCode is still filed and recorded as "other". Every supplied
 * target must exist, thread and message targets must involve the
 * reporter as a participant, and an unknown or unrelated id fails 404
 * with nothing filed. The report and its append-only ActionLogEntry
 * audit record land in one transaction; the audit summary carries
 * categorical facts only (report id, reason), never the reporter's
 * free-text description. Blocking and consent withdrawal stay on the
 * friendship endpoints, not here.
 */

export interface CreateSafetyReportInput {
  reportedAccountId?: string;
  reportedPersonalAgentId?: string;
  reportedFriendThreadId?: string;
  reportedThreadMessageId?: string;
  reasonCode?: SafetyReasonCode;
  descriptionText?: string;
}

function present(value: string | undefined): string | undefined {
  const trimmed = value?.trim();
  return trimmed ? trimmed : undefined;
}

export function createSafetyService(deps: CoreDeps) {
  const { store, now, createId } = deps;

  return {
    async createSafetyReport(
      actor: ActorContext,
      input: CreateSafetyReportInput,
    ): Promise<SafetyReportProjection> {
      const reportedAccountId = present(input.reportedAccountId);
      const reportedPersonalAgentId = present(input.reportedPersonalAgentId);
      const reportedFriendThreadId = present(input.reportedFriendThreadId);
      const reportedThreadMessageId = present(input.reportedThreadMessageId);

      if (
        reportedAccountId === undefined &&
        reportedPersonalAgentId === undefined &&
        reportedFriendThreadId === undefined &&
        reportedThreadMessageId === undefined
      ) {
        throw new BadRequestError(
          "Choose what you are reporting before submitting.",
        );
      }

      if (reportedAccountId !== undefined) {
        const account = await store.findAccountById(reportedAccountId);
        if (!account) throw new NotFoundError();
      }
      if (reportedPersonalAgentId !== undefined) {
        const agent = await store.findPersonalAgentById(
          reportedPersonalAgentId,
        );
        if (!agent) throw new NotFoundError();
        if (
          reportedAccountId !== undefined &&
          agent.accountId !== reportedAccountId
        ) {
          throw new BadRequestError(
            "The reported agent does not belong to the reported account.",
          );
        }
      }
      if (reportedFriendThreadId !== undefined) {
        const thread = await store.findFriendThreadById(reportedFriendThreadId);
        if (!thread) throw new NotFoundError();
        const participant = await store.isThreadParticipant(
          reportedFriendThreadId,
          actor.account.id,
        );
        if (!participant) throw new NotFoundError();
      }
      if (reportedThreadMessageId !== undefined) {
        const message = await store.findThreadMessageById(
          reportedThreadMessageId,
        );
        if (!message) throw new NotFoundError();
        const participant = await store.isThreadParticipant(
          message.friendThreadId,
          actor.account.id,
        );
        if (!participant) throw new NotFoundError();
      }

      const reasonCode = input.reasonCode ?? "other";
      const at = now();
      const reportId = createId();
      const report = await store.insertSafetyReportWithAudit(
        {
          id: reportId,
          reporterAccountId: actor.account.id,
          reportedAccountId: reportedAccountId ?? null,
          reportedPersonalAgentId: reportedPersonalAgentId ?? null,
          reportedFriendThreadId: reportedFriendThreadId ?? null,
          reportedThreadMessageId: reportedThreadMessageId ?? null,
          reasonCode,
          descriptionText: input.descriptionText ?? null,
          status: "open",
          createdAt: at,
          closedAt: null,
        },
        {
          id: createId(),
          accountId: actor.account.id,
          personalAgentId: null,
          actorKind: "owner",
          ownerSessionId: null,
          friendThreadId: reportedFriendThreadId ?? null,
          approvalRequestId: null,
          connectedActionId: null,
          summary: `Safety report ${reportId} filed (reason: ${reasonCode}).`,
          outcome: "recorded",
          undoStatus: "notApplicable",
          relatedEntryId: null,
          createdAt: at,
        },
      );
      return toSafetyReportProjection(report);
    },
  };
}

export type SafetyService = ReturnType<typeof createSafetyService>;
