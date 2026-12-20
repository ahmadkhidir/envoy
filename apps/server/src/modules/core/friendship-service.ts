import {
  BadRequestError,
  ConflictError,
  ForbiddenError,
  NotFoundError,
} from "../../shared/errors.js";
import type { ActorContext } from "./auth-service.js";
import {
  deriveFriendshipStatus,
  type ConsentStatus,
  type FriendshipRecord,
} from "./repository.js";
import { emitTelemetry, normalizeEmail, type CoreDeps } from "./service-context.js";
import {
  toFriendshipProjection,
  type FriendshipProjection,
} from "./projections.js";

/**
 * Mutual friendship consent (C-008..C-012, FEAT-002, FEAT-011). The
 * inviting owner is account A for the row created: that side is recorded
 * consented and the invited side stays pending until its owner responds.
 * There is no directory search — an exact email resolves to the holding
 * active account or fails 404 with nothing created; accounts cannot be
 * enumerated. Consent responses and blocks mutate only the acting
 * owner's side (blocker identity recorded), and the derived status is
 * recomputed on every write so later agent-contact checks read exactly
 * one eligibility state. Every projection carries
 * `counterpartDisplayName` (C-008..C-012 frozen-revision-1): the other
 * party's Account.displayName relative to the acting owner, never the
 * acting owner's own name (change-request #34).
 */

export function createFriendshipService(deps: CoreDeps) {
  const { store, now, createId } = deps;

  async function requirePartyFriendship(
    actor: ActorContext,
    friendshipId: string,
  ): Promise<FriendshipRecord> {
    const friendship = await store.findFriendshipByIdForParty(
      friendshipId,
      actor.account.id,
    );
    if (!friendship) throw new NotFoundError();
    return friendship;
  }

  /**
   * Projects a friendship for the acting owner, resolving the other
   * party's display name. The acting owner is always one side (rows are
   * party-scoped above), so the counterpart is the opposite account id;
   * an inviter therefore sees the invitee's name and vice versa.
   */
  async function projectFor(
    actor: ActorContext,
    record: FriendshipRecord,
  ): Promise<FriendshipProjection> {
    const otherId =
      record.accountAId === actor.account.id
        ? record.accountBId
        : record.accountAId;
    const other = await store.findAccountById(otherId);
    if (!other) {
      // FK guarantees the counterpart account; a missing row is a data
      // integrity failure, never a licence to show the acting name.
      throw new Error("friendship counterpart account missing");
    }
    return toFriendshipProjection(record, other.displayName);
  }

  return {
    async listFriendships(
      actor: ActorContext,
    ): Promise<FriendshipProjection[]> {
      const rows = await store.listFriendshipsForAccount(actor.account.id);
      return Promise.all(rows.map((row) => projectFor(actor, row)));
    },

    async getFriendship(
      actor: ActorContext,
      friendshipId: string,
    ): Promise<FriendshipProjection> {
      const friendship = await requirePartyFriendship(actor, friendshipId);
      return projectFor(actor, friendship);
    },

    async inviteFriendship(
      actor: ActorContext,
      input: { email: string },
    ): Promise<FriendshipProjection> {
      if (actor.account.status !== "active") {
        throw new ForbiddenError(
          "Your personal agent cannot contact others right now.",
        );
      }
      const email = normalizeEmail(input.email);
      if (email === null) {
        throw new BadRequestError("Enter a valid email address.");
      }
      if (email === actor.account.email) {
        throw new BadRequestError("You cannot invite yourself.");
      }
      const invitee = await store.findAccountByEmail(email);
      if (!invitee || invitee.status !== "active") {
        // Unknown, deactivated, and deleted addresses are indistinguishable
        // here: no friendship is created and nothing is disclosed.
        throw new NotFoundError("No account holds that email address.");
      }
      const existing = await store.findFriendshipsBetween(
        actor.account.id,
        invitee.id,
      );
      const live = existing.filter(
        (row) => deriveFriendshipStatus(row) !== "withdrawn",
      );
      if (live.length > 0) {
        throw new ConflictError(
          "A friendship with this person already exists.",
        );
      }

      const at = now();
      const created = await store.insertFriendship({
        id: createId(),
        accountAId: actor.account.id,
        accountBId: invitee.id,
        accountAConsentStatus: "consented",
        accountBConsentStatus: "pending",
        blockedByAccountId: null,
        status: "pending",
        createdAt: at,
        updatedAt: at,
      });

      emitTelemetry(deps, {
        eventId: "EVT-002",
        userId: actor.account.id,
        sessionId: actor.sessionId,
        locale: actor.account.locale,
        properties: { friendshipId: created.id },
      });

      return projectFor(actor, created);
    },

    async respondToConsent(
      actor: ActorContext,
      friendshipId: string,
      consentStatus: ConsentStatus,
    ): Promise<FriendshipProjection> {
      const friendship = await requirePartyFriendship(actor, friendshipId);
      if (friendship.blockedByAccountId !== null) {
        throw new ConflictError(
          "This friendship is blocked and cannot change.",
        );
      }
      const isSideA = friendship.accountAId === actor.account.id;
      const next: FriendshipRecord = {
        ...friendship,
        ...(isSideA
          ? { accountAConsentStatus: consentStatus }
          : { accountBConsentStatus: consentStatus }),
        updatedAt: now(),
      };
      next.status = deriveFriendshipStatus(next);

      const updated = await store.updateFriendshipForParty(
        friendship.id,
        actor.account.id,
        {
          ...(isSideA
            ? { accountAConsentStatus: consentStatus }
            : { accountBConsentStatus: consentStatus }),
          status: next.status,
          updatedAt: next.updatedAt,
        },
      );
      if (!updated) throw new NotFoundError();

      if (friendship.status !== "active" && updated.status === "active") {
        emitTelemetry(deps, {
          eventId: "EVT-003",
          userId: actor.account.id,
          sessionId: actor.sessionId,
          locale: actor.account.locale,
          properties: { friendshipId: updated.id },
        });
      }
      return projectFor(actor, updated);
    },

    async blockFriendship(
      actor: ActorContext,
      friendshipId: string,
    ): Promise<FriendshipProjection> {
      const friendship = await requirePartyFriendship(actor, friendshipId);
      if (friendship.blockedByAccountId !== null) {
        // Idempotent: the first block stands, whoever repeats the call.
        return projectFor(actor, friendship);
      }
      const updated = await store.updateFriendshipForParty(
        friendship.id,
        actor.account.id,
        {
          blockedByAccountId: actor.account.id,
          status: "blocked",
          updatedAt: now(),
        },
      );
      if (!updated) throw new NotFoundError();
      return projectFor(actor, updated);
    },
  };
}

export type FriendshipService = ReturnType<typeof createFriendshipService>;
