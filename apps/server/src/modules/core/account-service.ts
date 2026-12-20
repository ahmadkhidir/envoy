import { BadRequestError, ForbiddenError, NotFoundError } from "../../shared/errors.js";
import type { ActorContext } from "./auth-service.js";
import type { CoreDeps } from "./service-context.js";
import {
  toAccountProjection,
  toPersonalAgentProjection,
  type AccountProjection,
  type PersonalAgentProjection,
} from "./projections.js";

/**
 * Account reads and personal-agent provisioning (C-004..C-007, FEAT-001):
 * the acting owner is read and written by id from the authenticated
 * context only, and provisioning keeps exactly one agent per account —
 * a repeat or racing call returns the existing agent (200), never a
 * second one. A deactivated account is refused provisioning (403).
 */

export interface UpdateAccountInput {
  displayName?: string;
  locale?: string;
  spendLimitMinor?: number;
  spendCurrency?: string;
}

function requireTrimmedNonEmpty(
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

export function createAccountService(deps: CoreDeps) {
  const { store, now, createId } = deps;

  return {
    async getMe(actor: ActorContext): Promise<AccountProjection> {
      const account = await store.findAccountById(actor.account.id);
      if (!account) throw new NotFoundError();
      return toAccountProjection(account);
    },

    async updateMe(
      actor: ActorContext,
      input: UpdateAccountInput,
    ): Promise<AccountProjection> {
      const hasLimit = input.spendLimitMinor !== undefined;
      const hasCurrency = input.spendCurrency !== undefined;
      if (hasLimit !== hasCurrency) {
        throw new BadRequestError(
          "Spend limit and currency must be set together.",
        );
      }
      if (
        hasLimit &&
        (!Number.isInteger(input.spendLimitMinor) ||
          (input.spendLimitMinor as number) < 0)
      ) {
        throw new BadRequestError("Spend limit must be a non-negative amount.");
      }
      if (hasCurrency && !/^[A-Z]{3}$/.test(input.spendCurrency as string)) {
        throw new BadRequestError("Spend currency must be a three-letter code.");
      }

      const at = now();
      const updated = await store.updateAccountProfile(actor.account.id, {
        ...(input.displayName !== undefined
          ? {
              displayName: requireTrimmedNonEmpty(
                input.displayName,
                100,
                "Display name is invalid.",
              ),
            }
          : {}),
        ...(input.locale !== undefined
          ? {
              locale: requireTrimmedNonEmpty(
                input.locale,
                20,
                "Locale is invalid.",
              ),
            }
          : {}),
        ...(hasLimit
          ? {
              spendLimitMinor: input.spendLimitMinor,
              spendCurrency: input.spendCurrency,
            }
          : {}),
        updatedAt: at,
      });
      if (!updated) throw new NotFoundError();
      return toAccountProjection(updated);
    },

    async provisionPersonalAgent(actor: ActorContext): Promise<{
      agent: PersonalAgentProjection;
      created: boolean;
    }> {
      const account = await store.findAccountById(actor.account.id);
      if (!account) throw new NotFoundError();
      if (account.status !== "active") {
        throw new ForbiddenError(
          "Your personal agent cannot be provisioned right now.",
        );
      }
      const at = now();
      const { agent, created } = await store.ensurePersonalAgent({
        id: createId(),
        accountId: account.id,
        status: "active",
        createdAt: at,
        updatedAt: at,
      });
      return { agent: toPersonalAgentProjection(agent), created };
    },

    async getPersonalAgent(
      actor: ActorContext,
    ): Promise<PersonalAgentProjection> {
      const agent = await store.findPersonalAgentByAccountId(actor.account.id);
      if (!agent) throw new NotFoundError();
      return toPersonalAgentProjection(agent);
    },
  };
}

export type AccountService = ReturnType<typeof createAccountService>;
