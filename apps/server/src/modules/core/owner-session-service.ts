import { BadRequestError, ConflictError, ForbiddenError, NotFoundError } from "../../shared/errors.js";
import type { SessionTurnJob } from "../orchestrator/session-turn.js";
import type { ActorContext } from "./auth-service.js";
import type { CoreDeps } from "./service-context.js";
import { emitTelemetry } from "./service-context.js";
import {
  toOwnerSessionProjection,
  toSessionMessageProjection,
  type OwnerSessionProjection,
  type SessionMessageProjection,
} from "./projections.js";
import type { Retrieval } from "../retrieval/retrieval.js";

/**
 * Owner sessions (C-017..C-022, FEAT-003): a fresh session per chat,
 * never a resurrection of a prior one. Creating a session requires
 * the owner's active personal agent (403 otherwise). Sending a turn
 * persists the owner message, emits EVT-005, and submits the queued
 * orchestrator step, returning 202 per contract — the agent reply
 * lands later as a SessionMessage readable via C-020. A closed
 * session refuses new turns (409). Search delegates to Retrieval,
 * whose store predicate pins matches to this session only.
 */
export type SessionTurnSubmitter = (job: SessionTurnJob) => Promise<void>;

export interface OwnerSessionServiceOptions {
  /** Queued-work submission seam; production wires pg-boss, tests wire the processor directly. */
  submitSessionTurn?: SessionTurnSubmitter;
  retrieval: Retrieval;
}

function requireAgent(deps: CoreDeps, actor: ActorContext) {
  return deps.store.findPersonalAgentByAccountId(actor.account.id);
}

export function createOwnerSessionService(
  deps: CoreDeps,
  options: OwnerSessionServiceOptions,
) {
  const { store, now, createId } = deps;

  async function requireOwnedSession(
    actor: ActorContext,
    ownerSessionId: string,
  ) {
    const session = await store.findOwnerSessionByIdForAccount(
      ownerSessionId,
      actor.account.id,
    );
    if (!session) throw new NotFoundError();
    return session;
  }

  return {
    async listOwnerSessions(
      actor: ActorContext,
    ): Promise<OwnerSessionProjection[]> {
      const sessions = await store.listOwnerSessionsForAccount(actor.account.id);
      return sessions.map(toOwnerSessionProjection);
    },

    async createOwnerSession(
      actor: ActorContext,
    ): Promise<OwnerSessionProjection> {
      const agent = await requireAgent(deps, actor);
      if (!agent || agent.status !== "active") {
        throw new ForbiddenError(
          "Your personal agent is not available to start a session right now.",
        );
      }
      const at = now();
      const session = await store.insertOwnerSession({
        id: createId(),
        accountId: actor.account.id,
        personalAgentId: agent.id,
        status: "active",
        createdAt: at,
        updatedAt: at,
      });
      emitTelemetry(deps, {
        eventId: "EVT-004",
        userId: actor.account.id,
        sessionId: actor.sessionId,
        locale: actor.account.locale,
        properties: { ownerSessionId: session.id },
      });
      return toOwnerSessionProjection(session);
    },

    async getOwnerSession(
      actor: ActorContext,
      ownerSessionId: string,
    ): Promise<OwnerSessionProjection> {
      const session = await requireOwnedSession(actor, ownerSessionId);
      return toOwnerSessionProjection(session);
    },

    async listSessionMessages(
      actor: ActorContext,
      ownerSessionId: string,
    ): Promise<SessionMessageProjection[]> {
      await requireOwnedSession(actor, ownerSessionId);
      const messages = await store.listSessionMessagesForSession(
        ownerSessionId,
        actor.account.id,
      );
      return messages.map(toSessionMessageProjection);
    },

    async sendSessionMessage(
      actor: ActorContext,
      ownerSessionId: string,
      body: string,
    ): Promise<SessionMessageProjection> {
      const session = await requireOwnedSession(actor, ownerSessionId);
      if (session.status !== "active") {
        throw new ConflictError("This session is closed.");
      }
      const text = body.trim();
      if (text === "" || text.length > 10_000) {
        throw new BadRequestError("Write a message before sending.");
      }
      const at = now();
      const message = await store.insertSessionMessage({
        id: createId(),
        ownerSessionId: session.id,
        senderKind: "owner",
        senderAccountId: actor.account.id,
        senderPersonalAgentId: null,
        body: text,
        createdAt: at,
      });
      await store.touchOwnerSessionForAccount(
        session.id,
        actor.account.id,
        at,
      );
      emitTelemetry(deps, {
        eventId: "EVT-005",
        userId: actor.account.id,
        sessionId: actor.sessionId,
        locale: actor.account.locale,
        properties: { ownerSessionId: session.id },
      });
      if (options.submitSessionTurn) {
        await options.submitSessionTurn({
          ownerSessionId: session.id,
          ownerMessageId: message.id,
          accountId: actor.account.id,
          personalAgentId: session.personalAgentId,
          idempotencyKey: message.id,
        });
      }
      return toSessionMessageProjection(message);
    },

    async searchSession(
      actor: ActorContext,
      ownerSessionId: string,
      query: string,
    ): Promise<SessionMessageProjection[]> {
      await requireOwnedSession(actor, ownerSessionId);
      const needle = query.trim();
      if (needle === "") {
        throw new BadRequestError("Enter something to search for.");
      }
      const matches = await options.retrieval.searchCurrentSession({
        accountId: actor.account.id,
        ownerSessionId,
        query: needle,
      });
      return matches.map(toSessionMessageProjection);
    },
  };
}

export type OwnerSessionService = ReturnType<typeof createOwnerSessionService>;
