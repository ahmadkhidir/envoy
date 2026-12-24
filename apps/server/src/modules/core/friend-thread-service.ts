import {
  BadRequestError,
  ConflictError,
  ForbiddenError,
  NotFoundError,
} from "../../shared/errors.js";
import type { FriendThreadNegotiationJob } from "../orchestrator/friend-thread-negotiation.js";
import { evaluatePolicy } from "../policy/policy-engine.js";
import type { ActorContext } from "./auth-service.js";
import {
  toFriendThreadProjection,
  toThreadMessageProjection,
  toThreadParticipantProjection,
  type FriendThreadProjection,
  type ThreadMessageProjection,
  type ThreadParticipantProjection,
} from "./projections.js";
import {
  isActiveFriendship,
  type ActionLogRecord,
  type FriendThreadRecord,
  type FriendshipRecord,
  type ThreadMessageRecord,
  type ThreadParticipantRecord,
} from "./repository.js";
import { emitTelemetry, type CoreDeps } from "./service-context.js";
import {
  hasPersonalAgentHeader,
  stampPersonalAgentMessage,
} from "./thread-disclosure.js";
import { addParticipantInvitationAuditId } from "./thread-participant-invitation.js";

/**
 * Friend threads and joining confirmation (C-023..C-031, FEAT-004,
 * FEAT-005). Every read and write is scoped to the acting owner's
 * participant record in the query itself, so a thread the owner's agent
 * was not invited to is indistinguishable from a missing id (404).
 *
 * Joining is per owner: C-023 creates the proposal with the initiating
 * owner already confirmed (their proposal confirmation is their joining
 * confirmation, EVT-007) and every invited owner invited; each invited
 * owner decides only their own participant through C-028. A decline
 * never joins and never sends a message; a duplicate confirm returns
 * the joined participant without a second event or duplicate row.
 *
 * Thread messages are visible only from after the acting owner's own
 * joining confirmation (C-027). Agent messages are stamped server-side
 * with a header naming the acting personal agent (NFR-025); takeover
 * messages are owner-sent and only allowed while the owner holds
 * control (C-029/C-030). Adding a participant (C-031) sends the
 * invitation only after the inviting owner confirms the discovery
 * proposal and gates the invitation through the acting owner's policy;
 * a confirmed plan stays confirmed until the added participant's
 * joining completes, then reopens to proposed (FEAT-004/FEAT-005).
 */

export type FriendThreadNegotiationSubmitter = (
  job: FriendThreadNegotiationJob,
) => Promise<void>;

export interface FriendThreadServiceOptions {
  submitNegotiation?: FriendThreadNegotiationSubmitter;
}

function trimmed(value: string): string {
  return value.trim();
}

function auditEntry(
  deps: CoreDeps,
  fields: Omit<ActionLogRecord, "id" | "createdAt"> & { createdAt?: Date },
): ActionLogRecord {
  return {
    id: deps.createId(),
    ...fields,
    createdAt: fields.createdAt ?? deps.now(),
  };
}

export function createFriendThreadService(
  deps: CoreDeps,
  options: FriendThreadServiceOptions = {},
) {
  const { store, now, createId } = deps;

  async function activeFriendshipExists(
    accountAId: string,
    accountBId: string,
  ): Promise<boolean> {
    const rows = await store.findFriendshipsBetween(accountAId, accountBId);
    return rows.some(isActiveFriendship);
  }

  /**
   * Whether a friendship row stops the acting owner from receiving new
   * thread messages. Blocks stop both sides (FEAT-011); a withdrawn or
   * declined consent stops only the owner whose side granted it, so
   * other participants keep seeing messages created after the cutoff
   * (FEAT-005, FEAT-011, NFR-029).
   */
  function actorContactStoppedBy(
    row: FriendshipRecord,
    actorAccountId: string,
  ): boolean {
    if (row.blockedByAccountId !== null || row.status === "blocked") {
      return true;
    }
    if (row.accountAId === actorAccountId) {
      return (
        row.accountAConsentStatus === "withdrawn" ||
        row.accountAConsentStatus === "declined"
      );
    }
    if (row.accountBId === actorAccountId) {
      return (
        row.accountBConsentStatus === "withdrawn" ||
        row.accountBConsentStatus === "declined"
      );
    }
    return false;
  }

  /** Earliest time the acting owner's own consent/contact with a co-participant stopped. */
  async function contactStoppedAt(
    actorAccountId: string,
    otherParticipantAccountIds: string[],
  ): Promise<Date | null> {
    let cutoff: Date | null = null;
    for (const otherAccountId of otherParticipantAccountIds) {
      if (otherAccountId === actorAccountId) continue;
      const rows = await store.findFriendshipsBetween(
        actorAccountId,
        otherAccountId,
      );
      for (const row of rows) {
        if (!actorContactStoppedBy(row, actorAccountId)) continue;
        if (!cutoff || row.updatedAt.getTime() < cutoff.getTime()) {
          cutoff = row.updatedAt;
        }
      }
    }
    return cutoff;
  }

  /**
   * Joining eligibility is between the inviting owner and the invitee
   * (FEAT-004, C-028, C-031): an initial invitee is checked against the
   * thread initiator; a participant added to an active thread is checked
   * against its inviting owner (recorded on the C-031 invitation audit),
   * who may be a non-initiator.
   */
  async function participantEligibleToJoin(
    thread: FriendThreadRecord,
    participant: ThreadParticipantRecord,
    participants: ThreadParticipantRecord[],
    initiator: ThreadParticipantRecord | undefined,
  ): Promise<boolean> {
    if (initiator === undefined || initiator.accountId === participant.accountId) {
      return true;
    }
    const isInitialParticipant =
      participant.createdAt.getTime() <= thread.createdAt.getTime();
    if (isInitialParticipant) {
      return activeFriendshipExists(
        participant.accountId,
        initiator.accountId,
      );
    }
    const otherConfirmed = participants.filter(
      (other) =>
        other.accountId !== participant.accountId &&
        other.joiningStatus === "confirmed",
    );
    for (const other of otherConfirmed) {
      const invitationAudit = await store.findActionLogEntryById(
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
        return activeFriendshipExists(participant.accountId, other.accountId);
      }
    }
    // Fallback for rows seeded without a C-031 audit entry: consent with
    // any confirmed co-participant keeps the invitee eligible.
    for (const other of otherConfirmed) {
      if (
        await activeFriendshipExists(participant.accountId, other.accountId)
      ) {
        return true;
      }
    }
    return false;
  }

  async function requireActiveActor(actor: ActorContext): Promise<void> {
    if (actor.account.status !== "active") {
      throw new ForbiddenError(
        "Your personal agent cannot use friend threads right now.",
      );
    }
  }

  async function requireActiveAgentAccount(accountId: string) {
    const agent = await store.findPersonalAgentByAccountId(accountId);
    if (!agent || agent.status !== "active") {
      throw new ForbiddenError(
        "That friend's personal agent is not available right now.",
      );
    }
    return agent;
  }

  /** The initiating owner is the earliest-created participant. */
  function initiatorOf(
    participants: ThreadParticipantRecord[],
  ): ThreadParticipantRecord | undefined {
    return [...participants].sort((a, b) => {
      const byTime = a.createdAt.getTime() - b.createdAt.getTime();
      return byTime !== 0 ? byTime : a.id.localeCompare(b.id);
    })[0];
  }

  async function nextThreadMessageTime(
    friendThreadId: string,
    after: Date,
  ): Promise<Date> {
    const existing = await store.listThreadMessages(friendThreadId);
    let floor = after.getTime();
    for (const message of existing) {
      if (message.createdAt.getTime() > floor) {
        floor = message.createdAt.getTime();
      }
    }
    return new Date(floor + 1);
  }

  async function submitNegotiation(
    friendThreadId: string,
    idempotencyKey: string,
    trigger: FriendThreadNegotiationJob["trigger"],
  ): Promise<void> {
    if (!options.submitNegotiation) return;
    await options.submitNegotiation({
      friendThreadId,
      idempotencyKey,
      trigger,
    });
  }

  return {
    async createFriendThread(
      actor: ActorContext,
      input: {
        ownerSessionId: string;
        purpose: string;
        participantAccountIds: string[];
      },
    ): Promise<FriendThreadProjection> {
      await requireActiveActor(actor);
      const session = await store.findOwnerSessionByIdForAccount(
        input.ownerSessionId,
        actor.account.id,
      );
      if (!session) throw new NotFoundError();
      if (session.status !== "active") {
        throw new ConflictError("This session is closed.");
      }
      const purpose = trimmed(input.purpose);
      if (purpose === "" || purpose.length > 500) {
        throw new BadRequestError("Describe the thread purpose before proposing it.");
      }
      const requested = input.participantAccountIds;
      if (!Array.isArray(requested) || requested.length === 0) {
        throw new BadRequestError(
          "Choose at least one mutual friend for this thread.",
        );
      }
      const accountIds = requested.map((id) => id.trim());
      if (accountIds.some((id) => id === "")) {
        throw new BadRequestError("Choose valid friend accounts.");
      }
      if (new Set(accountIds).size !== accountIds.length) {
        throw new BadRequestError("Each friend can appear only once.");
      }
      if (accountIds.includes(actor.account.id)) {
        throw new BadRequestError(
          "The acting owner's account is added as the initiating participant already.",
        );
      }
      const actorAgent = await store.findPersonalAgentByAccountId(
        actor.account.id,
      );
      if (!actorAgent || actorAgent.status !== "active") {
        throw new ForbiddenError(
          "Your personal agent is not available to propose a thread right now.",
        );
      }

      const invitedAgents = new Map<string, string>();
      for (const accountId of accountIds) {
        const account = await store.findAccountById(accountId);
        if (!account) throw new NotFoundError();
        if (account.status !== "active") {
          throw new ForbiddenError(
            "Only active mutual friends with consent can join a friend thread.",
          );
        }
        if (!(await activeFriendshipExists(actor.account.id, accountId))) {
          throw new ForbiddenError(
            "Only mutual friends who both consented can join a friend thread.",
          );
        }
        const agent = await requireActiveAgentAccount(accountId);
        invitedAgents.set(accountId, agent.id);
      }

      const at = now();
      const threadId = createId();
      const thread: FriendThreadRecord = {
        id: threadId,
        purpose,
        status: "pending",
        negotiationStatus: "proposed",
        createdAt: at,
        updatedAt: at,
      };
      // The initiating owner's participant is ordered first by creation
      // time (1ms earlier) so the initiator is deterministic without
      // pushing later timestamps ahead of the wall clock.
      const initiatorCreatedAt = new Date(at.getTime() - 1);
      const participants: ThreadParticipantRecord[] = [
        {
          id: createId(),
          friendThreadId: threadId,
          accountId: actor.account.id,
          personalAgentId: actorAgent.id,
          joiningStatus: "confirmed",
          controlMode: "agentActive",
          confirmedAt: at,
          createdAt: initiatorCreatedAt,
          updatedAt: at,
        },
        ...accountIds.map((accountId): ThreadParticipantRecord => {
          return {
            id: createId(),
            friendThreadId: threadId,
            accountId,
            personalAgentId: invitedAgents.get(accountId) as string,
            joiningStatus: "invited",
            controlMode: "agentActive",
            confirmedAt: null,
            createdAt: at,
            updatedAt: at,
          };
        }),
      ];
      const audit = auditEntry(deps, {
        accountId: actor.account.id,
        personalAgentId: actorAgent.id,
        actorKind: "personalAgent",
        ownerSessionId: session.id,
        friendThreadId: threadId,
        approvalRequestId: null,
        connectedActionId: null,
        summary:
          "Your personal agent proposed a friend thread for joining confirmation.",
        outcome: "recorded",
        undoStatus: "notApplicable",
        relatedEntryId: null,
        createdAt: at,
      });
      await store.insertFriendThreadWithParticipants(
        thread,
        participants,
        audit,
      );

      emitTelemetry(deps, {
        eventId: "EVT-006",
        userId: actor.account.id,
        sessionId: actor.sessionId,
        locale: actor.account.locale,
        properties: { friendThreadId: threadId, ownerSessionId: session.id },
      });
      // FEAT-004: the initiating owner's confirmation of the proposal in
      // the session is that owner's own joining confirmation.
      emitTelemetry(deps, {
        eventId: "EVT-007",
        userId: actor.account.id,
        sessionId: actor.sessionId,
        locale: actor.account.locale,
        properties: {
          friendThreadId: threadId,
          personalAgentId: actorAgent.id,
        },
      });
      return toFriendThreadProjection(thread);
    },

    async listFriendThreads(
      actor: ActorContext,
    ): Promise<FriendThreadProjection[]> {
      const threads = await store.listFriendThreadsForAccount(
        actor.account.id,
      );
      return threads.map(toFriendThreadProjection);
    },

    async getFriendThread(
      actor: ActorContext,
      friendThreadId: string,
    ): Promise<FriendThreadProjection> {
      const thread = await store.findFriendThreadForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (!thread) throw new NotFoundError();
      return toFriendThreadProjection(thread);
    },

    async listThreadParticipants(
      actor: ActorContext,
      friendThreadId: string,
    ): Promise<ThreadParticipantProjection[]> {
      const participants = await store.listThreadParticipantsForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (participants === null) throw new NotFoundError();
      return participants.map(toThreadParticipantProjection);
    },

    async listThreadMessages(
      actor: ActorContext,
      friendThreadId: string,
    ): Promise<ThreadMessageProjection[]> {
      const stored = await store.listThreadMessagesForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (stored === null) throw new NotFoundError();
      const threadParticipants = await store.listThreadParticipants(
        friendThreadId,
      );
      const cutoff = await contactStoppedAt(
        actor.account.id,
        threadParticipants.map((row) => row.accountId),
      );
      const messages: ThreadMessageRecord[] =
        cutoff === null
          ? stored
          : stored.filter(
              (message) => message.createdAt.getTime() <= cutoff.getTime(),
            );
      for (const message of messages) {
        if (message.senderKind !== "personalAgent") continue;
        const agent = message.senderPersonalAgentId
          ? await store.findPersonalAgentById(message.senderPersonalAgentId)
          : null;
        const owner = agent ? await store.findAccountById(agent.accountId) : null;
        if (
          !agent ||
          !owner ||
          !hasPersonalAgentHeader(owner.displayName, message.body)
        ) {
          // Shield the affected owner-facing read by recording the
          // disclosure case with ids only (EVT-014, NFR-025).
          emitTelemetry(deps, {
            eventId: "EVT-014",
            userId: actor.account.id,
            sessionId: actor.sessionId,
            locale: actor.account.locale,
            properties: {
              friendThreadId,
              threadMessageId: message.id,
            },
          });
        }
      }
      return messages.map(toThreadMessageProjection);
    },

    async recordJoiningDecision(
      actor: ActorContext,
      friendThreadId: string,
      joiningStatus: string,
    ): Promise<ThreadParticipantProjection> {
      if (joiningStatus !== "confirmed" && joiningStatus !== "declined") {
        throw new BadRequestError("Confirm or decline joining.");
      }
      await requireActiveActor(actor);
      const thread = await store.findFriendThreadForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (!thread) throw new NotFoundError();
      const participant = await store.findThreadParticipantForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (!participant) throw new NotFoundError();
      if (thread.status === "closed") {
        throw new ConflictError("This friend thread is closed.");
      }

      const at = now();
      const participants = await store.listThreadParticipants(friendThreadId);
      const initiator = initiatorOf(participants);

      if (joiningStatus === "declined") {
        if (participant.joiningStatus === "declined") {
          return toThreadParticipantProjection(participant);
        }
        if (
          participant.joiningStatus === "confirmed" ||
          participant.joiningStatus === "left" ||
          participant.joiningStatus === "blocked"
        ) {
          throw new ConflictError(
            "Your personal agent has already joined or left this thread.",
          );
        }
        const audit = auditEntry(deps, {
          accountId: actor.account.id,
          personalAgentId: participant.personalAgentId,
          actorKind: "owner",
          ownerSessionId: null,
          friendThreadId,
          approvalRequestId: null,
          connectedActionId: null,
          summary: "You declined your personal agent joining a friend thread.",
          outcome: "recorded",
          undoStatus: "notApplicable",
          relatedEntryId: null,
          createdAt: at,
        });
        const updated = await store.updateThreadParticipantForAccountWithAudit(
          friendThreadId,
          actor.account.id,
          { joiningStatus: "declined", updatedAt: at },
          audit,
          { updatedAt: at },
        );
        if (!updated) throw new NotFoundError();
        return toThreadParticipantProjection(updated);
      }

      // Confirm path: a withdrawn friendship consent after the proposal
      // (or invitation) prevents joining even if an earlier confirmation
      // existed.
      const consentActive = await participantEligibleToJoin(
        thread,
        participant,
        participants,
        initiator,
      );
      if (!consentActive) {
        if (participant.joiningStatus !== "blocked") {
          const audit = auditEntry(deps, {
            accountId: actor.account.id,
            personalAgentId: participant.personalAgentId,
            actorKind: "owner",
            ownerSessionId: null,
            friendThreadId,
            approvalRequestId: null,
            connectedActionId: null,
            summary:
              "Joining was blocked because friendship consent was withdrawn.",
            outcome: "denied",
            undoStatus: "notApplicable",
            relatedEntryId: null,
            createdAt: at,
          });
          await store.updateThreadParticipantForAccountWithAudit(
            friendThreadId,
            actor.account.id,
            { joiningStatus: "blocked", updatedAt: at },
            audit,
            { updatedAt: at },
          );
        }
        throw new ConflictError(
          "Friendship consent was withdrawn, so your personal agent cannot join this thread.",
        );
      }

      if (participant.joiningStatus === "confirmed") {
        // Duplicate confirm joins once and emits no second EVT-007.
        return toThreadParticipantProjection(participant);
      }
      if (participant.joiningStatus !== "invited") {
        throw new ConflictError(
          "Your personal agent cannot join this thread in its current state.",
        );
      }

      const confirmedCount =
        participants.filter((row) => row.joiningStatus === "confirmed").length +
        1;
      const existingMessages = await store.listThreadMessages(friendThreadId);
      let confirmedAtMs = Math.max(
        at.getTime(),
        participant.createdAt.getTime(),
      );
      for (const message of existingMessages) {
        confirmedAtMs = Math.max(
          confirmedAtMs,
          message.createdAt.getTime() + 1,
        );
      }
      const confirmedAt = new Date(confirmedAtMs);
      const threadBecomesActive =
        thread.status === "pending" && confirmedCount >= 2;
      const nextThreadStatus = threadBecomesActive
        ? ("active" as const)
        : thread.status;
      const reopenToProposed =
        thread.negotiationStatus === "confirmed" ? "proposed" : undefined;
      const nextNegotiationStatus =
        reopenToProposed ?? thread.negotiationStatus;

      const audit = auditEntry(deps, {
        accountId: actor.account.id,
        personalAgentId: participant.personalAgentId,
        actorKind: "owner",
        ownerSessionId: null,
        friendThreadId,
        approvalRequestId: null,
        connectedActionId: null,
        summary: "You confirmed your personal agent joining a friend thread.",
        outcome: "recorded",
        undoStatus: "notApplicable",
        relatedEntryId: null,
        createdAt: confirmedAt,
      });
      const updated = await store.updateThreadParticipantForAccountWithAudit(
        friendThreadId,
        actor.account.id,
        {
          joiningStatus: "confirmed",
          confirmedAt,
          updatedAt: confirmedAt,
        },
        audit,
        {
          ...(threadBecomesActive ? { status: nextThreadStatus } : {}),
          ...(reopenToProposed !== undefined
            ? { negotiationStatus: nextNegotiationStatus }
            : {}),
          updatedAt: confirmedAt,
        },
      );
      if (!updated) throw new NotFoundError();

      emitTelemetry(deps, {
        eventId: "EVT-007",
        userId: actor.account.id,
        sessionId: actor.sessionId,
        locale: actor.account.locale,
        properties: {
          friendThreadId,
          personalAgentId: participant.personalAgentId,
        },
      });

      const activeNow = threadBecomesActive || thread.status === "active";
      if (
        activeNow &&
        confirmedCount >= 2 &&
        nextNegotiationStatus === "proposed"
      ) {
        await submitNegotiation(
          friendThreadId,
          `join:${friendThreadId}:${participant.id}`,
          "join",
        );
      }
      return toThreadParticipantProjection(updated);
    },

    async setControlMode(
      actor: ActorContext,
      friendThreadId: string,
      controlMode: string,
    ): Promise<ThreadParticipantProjection> {
      if (controlMode !== "agentActive" && controlMode !== "ownerTakeover") {
        throw new BadRequestError("Choose agent control or owner takeover.");
      }
      await requireActiveActor(actor);
      const thread = await store.findFriendThreadForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (!thread) throw new NotFoundError();
      if (thread.status !== "active") {
        throw new ConflictError(
          "The friend thread is not active yet.",
        );
      }
      const participant = await store.findThreadParticipantForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (!participant) throw new NotFoundError();
      if (participant.joiningStatus !== "confirmed") {
        throw new ConflictError(
          "Only a joined personal agent can hand over control.",
        );
      }
      if (participant.controlMode === controlMode) {
        return toThreadParticipantProjection(participant);
      }
      const at = now();
      const audit = auditEntry(deps, {
        accountId: actor.account.id,
        personalAgentId: participant.personalAgentId,
        actorKind: "owner",
        ownerSessionId: null,
        friendThreadId,
        approvalRequestId: null,
        connectedActionId: null,
        summary:
          controlMode === "ownerTakeover"
            ? "You took over the friend thread from your personal agent."
            : "You returned friend-thread control to your personal agent.",
        outcome: "recorded",
        undoStatus: "notApplicable",
        relatedEntryId: null,
        createdAt: at,
      });
      const updated = await store.updateThreadParticipantForAccountWithAudit(
        friendThreadId,
        actor.account.id,
        { controlMode, updatedAt: at },
        audit,
      );
      if (!updated) throw new NotFoundError();

      if (controlMode === "agentActive") {
        const participants = await store.listThreadParticipants(friendThreadId);
        const confirmed = participants.filter(
          (row) =>
            row.joiningStatus === "confirmed" &&
            row.controlMode === "agentActive",
        );
        if (confirmed.length >= 2) {
          await submitNegotiation(
            friendThreadId,
            `resume:${friendThreadId}:${participant.id}:${at.toISOString()}`,
            "resume",
          );
        }
      }
      return toThreadParticipantProjection(updated);
    },

    async sendThreadMessage(
      actor: ActorContext,
      friendThreadId: string,
      body: string,
    ): Promise<ThreadMessageProjection> {
      const text = trimmed(body);
      if (text === "" || text.length > 10_000) {
        throw new BadRequestError("Write a message before sending.");
      }
      await requireActiveActor(actor);
      const thread = await store.findFriendThreadForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (!thread) throw new NotFoundError();
      if (thread.status !== "active") {
        throw new ConflictError("The friend thread is not active yet.");
      }
      const participant = await store.findThreadParticipantForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (!participant) throw new NotFoundError();
      if (participant.joiningStatus !== "confirmed") {
        throw new ConflictError(
          "Your personal agent has not joined this thread.",
        );
      }
      if (participant.controlMode !== "ownerTakeover") {
        throw new ConflictError(
          "Take over the conversation before sending as the owner.",
        );
      }
      const floor =
        participant.confirmedAt !== null &&
        participant.confirmedAt.getTime() > now().getTime()
          ? participant.confirmedAt
          : now();
      const createdAt = await nextThreadMessageTime(friendThreadId, floor);
      const message = await store.insertThreadMessage({
        id: createId(),
        friendThreadId,
        senderKind: "owner",
        senderAccountId: actor.account.id,
        senderPersonalAgentId: null,
        body: text,
        createdAt,
      });
      await store.updateFriendThreadForParticipant(
        friendThreadId,
        actor.account.id,
        { updatedAt: createdAt },
      );
      await store.appendActionLogEntry(
        auditEntry(deps, {
          accountId: actor.account.id,
          personalAgentId: participant.personalAgentId,
          actorKind: "owner",
          ownerSessionId: null,
          friendThreadId,
          approvalRequestId: null,
          connectedActionId: null,
          summary: "You sent a friend-thread message during owner takeover.",
          outcome: "recorded",
          undoStatus: "notApplicable",
          relatedEntryId: null,
          createdAt,
        }),
      );
      return toThreadMessageProjection(message);
    },

    async addThreadParticipant(
      actor: ActorContext,
      friendThreadId: string,
      accountIdRaw: string,
    ): Promise<ThreadParticipantProjection> {
      const accountId = accountIdRaw.trim();
      if (accountId === "") {
        throw new BadRequestError("Choose a friend to add to the thread.");
      }
      await requireActiveActor(actor);
      const thread = await store.findFriendThreadForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (!thread) throw new NotFoundError();
      if (thread.status !== "active") {
        throw new ConflictError(
          "Only an active friend thread can add a participant.",
        );
      }
      const actorParticipant = await store.findThreadParticipantForAccount(
        friendThreadId,
        actor.account.id,
      );
      if (!actorParticipant) throw new NotFoundError();
      if (actorParticipant.joiningStatus !== "confirmed") {
        throw new ConflictError(
          "Your personal agent must join the thread before adding a friend.",
        );
      }
      if (accountId === actor.account.id) {
        throw new BadRequestError("You are already in this thread.");
      }
      const existingParticipants = await store.listThreadParticipants(
        friendThreadId,
      );
      if (existingParticipants.some((row) => row.accountId === accountId)) {
        throw new ConflictError(
          "That friend is already invited to this thread.",
        );
      }
      const account = await store.findAccountById(accountId);
      if (!account) throw new NotFoundError();
      if (account.status !== "active") {
        throw new ForbiddenError(
          "Only an active mutual friend can be added to a thread.",
        );
      }
      if (!(await activeFriendshipExists(actor.account.id, accountId))) {
        throw new ForbiddenError(
          "Only a mutual friend who consented can be added to a thread.",
        );
      }
      const targetAgent = await requireActiveAgentAccount(accountId);

      const rules = await store.listPolicyRulesForAccount(actor.account.id);
      const groups = await store.listFriendGroupsContainingMember(
        actor.account.id,
        accountId,
      );
      const decision = evaluatePolicy(rules, {
        actionCategory: "messaging",
        counterpartyAccountId: accountId,
        counterpartyGroupIds: groups.map((group) => group.id),
      });
      if (decision.decision !== "allow") {
        throw new ForbiddenError(
          decision.decision === "approvalRequired"
            ? "Your policy requires approval before your personal agent can invite this friend."
            : "Your policy does not allow your personal agent to invite this friend.",
        );
      }

      const at = now();
      const createdAt = at;
      const participant: ThreadParticipantRecord = {
        id: createId(),
        friendThreadId,
        accountId,
        personalAgentId: targetAgent.id,
        joiningStatus: "invited",
        controlMode: "agentActive",
        confirmedAt: null,
        createdAt,
        updatedAt: createdAt,
      };
      const audit: ActionLogRecord = {
        id: addParticipantInvitationAuditId(
          friendThreadId,
          actor.account.id,
          participant.id,
        ),
        accountId: actor.account.id,
        personalAgentId: actorParticipant.personalAgentId,
        actorKind: "personalAgent",
        ownerSessionId: null,
        friendThreadId,
        approvalRequestId: null,
        connectedActionId: null,
        summary:
          "Your personal agent invited a friend to the friend thread after you confirmed the proposal.",
        outcome: "recorded",
        undoStatus: "notApplicable",
        relatedEntryId: null,
        createdAt: createdAt,
      };
      // A confirmed plan stays confirmed while the invitation is
      // pending; C-028 reopens it to proposed once joining completes.
      const inserted = await store.insertThreadParticipantWithAudit(
        participant,
        audit,
        { updatedAt: createdAt },
      );
      return toThreadParticipantProjection(inserted);
    },

    /** Shared stamping helper for agent-sent thread messages. */
    stampAgentBody(ownerDisplayName: string, body: string): string {
      return stampPersonalAgentMessage(ownerDisplayName, body);
    },
  };
}

export type FriendThreadService = ReturnType<typeof createFriendThreadService>;
