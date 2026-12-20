import { BadRequestError, ConflictError, NotFoundError } from "../../shared/errors.js";
import type { ActorContext } from "./auth-service.js";
import {
  isActiveFriendship,
  type FriendGroupMemberRecord,
  type FriendGroupRecord,
} from "./repository.js";
import type { CoreDeps } from "./service-context.js";
import {
  toFriendGroupProjection,
  type FriendGroupProjection,
} from "./projections.js";

/**
 * Friend groups (C-013..C-016): owner-scoped groups whose members must
 * each be a consenting mutual friend of the owner at write time —
 * server-enforced by checking the pair's derived active state, never by
 * client assertion. An unknown, self, pending, declined, withdrawn, or
 * blocked member id fails the whole write with 409 and changes nothing.
 */

function validatedName(name: string): string {
  const trimmed = name.trim();
  if (trimmed === "" || trimmed.length > 50) {
    throw new BadRequestError("Group name is invalid.");
  }
  return trimmed;
}

export function createFriendGroupService(deps: CoreDeps) {
  const { store, now, createId } = deps;

  async function assertConsentingMembers(
    ownerAccountId: string,
    memberAccountIds: string[],
  ): Promise<string[]> {
    const unique = [...new Set(memberAccountIds)];
    for (const memberAccountId of unique) {
      if (memberAccountId === ownerAccountId) {
        throw new ConflictError(
          "Friend groups contain consenting mutual friends only.",
        );
      }
      const pair = await store.findFriendshipsBetween(
        ownerAccountId,
        memberAccountId,
      );
      if (!pair.some(isActiveFriendship)) {
        throw new ConflictError(
          "Friend groups contain consenting mutual friends only.",
        );
      }
    }
    return unique;
  }

  function memberRecords(
    friendGroupId: string,
    memberAccountIds: string[],
  ): FriendGroupMemberRecord[] {
    const at = now();
    return memberAccountIds.map((memberAccountId) => ({
      id: createId(),
      friendGroupId,
      memberAccountId,
      createdAt: at,
    }));
  }

  async function toProjection(
    group: FriendGroupRecord,
  ): Promise<FriendGroupProjection> {
    const members = await store.listFriendGroupMembers(group.id);
    return toFriendGroupProjection(
      group,
      members.map((row) => row.memberAccountId),
    );
  }

  async function requireOwnedGroup(
    actor: ActorContext,
    friendGroupId: string,
  ): Promise<FriendGroupRecord> {
    const group = await store.findFriendGroupByIdForOwner(
      friendGroupId,
      actor.account.id,
    );
    if (!group) throw new NotFoundError();
    return group;
  }

  return {
    async listFriendGroups(
      actor: ActorContext,
    ): Promise<FriendGroupProjection[]> {
      const groups = await store.listFriendGroupsForOwner(actor.account.id);
      const projections: FriendGroupProjection[] = [];
      for (const group of groups) {
        projections.push(await toProjection(group));
      }
      return projections;
    },

    async createFriendGroup(
      actor: ActorContext,
      input: { name: string; memberAccountIds?: string[] },
    ): Promise<FriendGroupProjection> {
      const name = validatedName(input.name);
      const memberIds = await assertConsentingMembers(
        actor.account.id,
        input.memberAccountIds ?? [],
      );
      const at = now();
      const group: FriendGroupRecord = {
        id: createId(),
        ownerAccountId: actor.account.id,
        name,
        createdAt: at,
        updatedAt: at,
      };
      const created = await store.insertFriendGroupWithMembers(
        group,
        memberRecords(group.id, memberIds),
      );
      return toFriendGroupProjection(
        created,
        memberIds,
      );
    },

    async getFriendGroup(
      actor: ActorContext,
      friendGroupId: string,
    ): Promise<FriendGroupProjection> {
      const group = await requireOwnedGroup(actor, friendGroupId);
      return toProjection(group);
    },

    async updateFriendGroup(
      actor: ActorContext,
      friendGroupId: string,
      input: { name?: string; memberAccountIds?: string[] },
    ): Promise<FriendGroupProjection> {
      const group = await requireOwnedGroup(actor, friendGroupId);
      const name =
        input.name !== undefined ? validatedName(input.name) : undefined;
      const members =
        input.memberAccountIds !== undefined
          ? memberRecords(
              group.id,
              await assertConsentingMembers(
                actor.account.id,
                input.memberAccountIds,
              ),
            )
          : undefined;

      const updated = await store.updateFriendGroupForOwner(
        group.id,
        actor.account.id,
        {
          ...(name !== undefined ? { name } : {}),
          updatedAt: now(),
          ...(members !== undefined ? { members } : {}),
        },
      );
      if (!updated) throw new NotFoundError();
      return toProjection(updated);
    },
  };
}

export type FriendGroupService = ReturnType<
  typeof createFriendGroupService
>;
