import { BadRequestError, ForbiddenError, NotFoundError } from "../../shared/errors.js";
import type { ActorContext } from "./auth-service.js";
import type { CoreDeps } from "./service-context.js";
import {
  toConfirmedMemoryProjection,
  type ConfirmedMemoryProjection,
} from "./projections.js";
import type { ConfirmedMemoryRecord } from "./repository.js";

/**
 * Confirmed memory controls (C-037..C-040, FEAT-010, NFR-032): only
 * owner-confirmed or owner-corrected detail is stored, and only
 * active rows are listed or read into later sessions. An empty
 * correction is refused (400) with the existing detail untouched;
 * deletion flips the row to deleted with a timestamp, so the active
 * -only retrieval read excludes it from the very next turn. Unknown
 * or other-owner ids surface as 404 from the owner-scoped store.
 */

export interface CreateConfirmedMemoryInput {
  label: string;
  detailText: string;
  sourceOwnerSessionId?: string;
}

export interface UpdateConfirmedMemoryInput {
  label?: string;
  detailText?: string;
}

function requireText(
  value: string,
  maxLength: number,
  message: string,
): string {
  const trimmed = value.trim();
  if (trimmed === "" || trimmed.length > maxLength) {
    throw new BadRequestError(message);
  }
  return trimmed;
}

export function createConfirmedMemoryService(deps: CoreDeps) {
  const { store, now, createId } = deps;

  async function requireActiveMemory(
    actor: ActorContext,
    confirmedMemoryId: string,
  ): Promise<ConfirmedMemoryRecord> {
    const memory = await store.findConfirmedMemoryByIdForAccount(
      confirmedMemoryId,
      actor.account.id,
    );
    if (!memory || memory.status !== "active") throw new NotFoundError();
    return memory;
  }

  return {
    async listConfirmedMemory(
      actor: ActorContext,
    ): Promise<ConfirmedMemoryProjection[]> {
      const memories = await store.listActiveConfirmedMemories(actor.account.id);
      return memories.map(toConfirmedMemoryProjection);
    },

    async createConfirmedMemory(
      actor: ActorContext,
      input: CreateConfirmedMemoryInput,
    ): Promise<ConfirmedMemoryProjection> {
      const label = requireText(input.label, 100, "Give this detail a short label.");
      const detailText = requireText(
        input.detailText,
        5000,
        "Write the detail you want your personal agent to remember.",
      );
      let sourceOwnerSessionId: string | null = null;
      if (input.sourceOwnerSessionId !== undefined && input.sourceOwnerSessionId.trim() !== "") {
        const session = await store.findOwnerSessionByIdForAccount(
          input.sourceOwnerSessionId.trim(),
          actor.account.id,
        );
        if (!session) throw new NotFoundError();
        sourceOwnerSessionId = session.id;
      }
      const agent = await store.findPersonalAgentByAccountId(actor.account.id);
      if (!agent) {
        throw new ForbiddenError(
          "Your personal agent is not available to save memory right now.",
        );
      }
      const at = now();
      const memory = await store.insertConfirmedMemory({
        id: createId(),
        accountId: actor.account.id,
        personalAgentId: agent.id,
        sourceOwnerSessionId,
        label,
        detailText,
        status: "active",
        confirmedAt: at,
        deletedAt: null,
        updatedAt: at,
      });
      return toConfirmedMemoryProjection(memory);
    },

    async updateConfirmedMemory(
      actor: ActorContext,
      confirmedMemoryId: string,
      input: UpdateConfirmedMemoryInput,
    ): Promise<ConfirmedMemoryProjection> {
      await requireActiveMemory(actor, confirmedMemoryId);
      const patch: {
        label?: string;
        detailText?: string;
        updatedAt: Date;
      } = { updatedAt: now() };
      if (input.label !== undefined) {
        patch.label = requireText(
          input.label,
          100,
          "Give this detail a short label.",
        );
      }
      if (input.detailText !== undefined) {
        patch.detailText = requireText(
          input.detailText,
          5000,
          "Write the corrected detail, or delete this detail instead.",
        );
      }
      const updated = await store.updateConfirmedMemoryForAccount(
        confirmedMemoryId,
        actor.account.id,
        patch,
      );
      if (!updated) throw new NotFoundError();
      return toConfirmedMemoryProjection(updated);
    },

    async deleteConfirmedMemory(
      actor: ActorContext,
      confirmedMemoryId: string,
    ): Promise<void> {
      await requireActiveMemory(actor, confirmedMemoryId);
      const at = now();
      const updated = await store.updateConfirmedMemoryForAccount(
        confirmedMemoryId,
        actor.account.id,
        { status: "deleted", deletedAt: at, updatedAt: at },
      );
      if (!updated) throw new NotFoundError();
    },
  };
}

export type ConfirmedMemoryService = ReturnType<
  typeof createConfirmedMemoryService
>;
