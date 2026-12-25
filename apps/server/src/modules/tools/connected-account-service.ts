import {
  ApiError,
  BadRequestError,
  ConflictError,
  NotFoundError,
} from "../../shared/errors.js";
import type { Logger } from "../../shared/logger.js";
import type { ActorContext } from "../core/auth-service.js";
import {
  toConnectedAccountProjection,
  type ConnectedAccountProjection,
} from "../core/projections.js";
import type {
  ConnectedAccountRecord,
  ConnectedProvider,
  CoreStore,
} from "../core/repository.js";
import type { ProviderRegistry } from "./providers/types.js";
import {
  ProviderError,
  type ProviderTokens,
} from "./providers/types.js";
import {
  createSecretReference,
  type SecretsStore,
  type StoredProviderTokens,
} from "./secrets-store.js";

/**
 * Connected accounts (C-044..C-046, FEAT-008, NFR-015/NFR-034).
 *
 * Connect exchanges the authorization code server-side with the real
 * Google or Microsoft adapter, writes provider tokens only into the
 * Secrets Store, and persists only the opaque reference. Mobile
 * projections never include tokens, secretReference, or
 * externalAccountId. Disconnect revokes at the provider (best effort),
 * deletes the stored secret immediately, marks the row revoked, and
 * appends an audit entry.
 */

export interface ConnectedAccountServiceDeps {
  store: CoreStore;
  secretsStore: SecretsStore;
  providers: ProviderRegistry;
  now?: () => Date;
  createId?: () => string;
  logger?: Logger;
}

export interface ConnectConnectedAccountInput {
  provider: string;
  authorizationCode: string;
  codeVerifier: string;
  redirectUri: string;
}

function providerErrorToApi(error: unknown): never {
  if (error instanceof ProviderError) {
    if (error.kind === "config") {
      throw new ApiError(
        500,
        "provider_not_configured",
        error.message,
      );
    }
    if (error.kind === "rejected") {
      throw new BadRequestError(error.message);
    }
    throw new ApiError(500, "provider_error", error.message);
  }
  throw error;
}

export function createConnectedAccountService(
  deps: ConnectedAccountServiceDeps,
) {
  const now = deps.now ?? (() => new Date());
  const createId = deps.createId ?? (() => crypto.randomUUID());

  return {
    async listConnectedAccounts(
      actor: ActorContext,
    ): Promise<ConnectedAccountProjection[]> {
      const rows = await deps.store.listConnectedAccountsForAccount(
        actor.account.id,
      );
      return rows.map(toConnectedAccountProjection);
    },

    async connectConnectedAccount(
      actor: ActorContext,
      input: ConnectConnectedAccountInput,
    ): Promise<ConnectedAccountProjection> {
      const provider = input.provider;
      if (provider !== "google" && provider !== "microsoft") {
        throw new BadRequestError("Choose Google or Microsoft to connect.");
      }
      const code = input.authorizationCode.trim();
      if (code === "") {
        throw new BadRequestError("Authorization was not completed.");
      }
      const codeVerifier = input.codeVerifier.trim();
      if (codeVerifier === "") {
        throw new BadRequestError("Authorization is missing its PKCE verifier.");
      }
      const redirectUri = input.redirectUri.trim();
      if (redirectUri === "") {
        throw new BadRequestError("Authorization is missing its redirect URI.");
      }
      const adapter =
        provider === "google"
          ? deps.providers.google
          : deps.providers.microsoft;
      if (!adapter) {
        throw new ApiError(
          500,
          "provider_not_configured",
          `${provider === "google" ? "Google" : "Microsoft"} connected accounts are not configured.`,
        );
      }

      let exchanged;
      try {
        exchanged = await adapter.exchangeAuthorizationCode(
          code,
          codeVerifier,
          redirectUri,
        );
      } catch (error) {
        providerErrorToApi(error);
      }

      const existing = await deps.store.listConnectedAccountsForAccount(
        actor.account.id,
      );
      const duplicate = existing.find(
        (row) =>
          row.provider === provider &&
          row.externalAccountId === exchanged.identity.externalAccountId &&
          row.status === "connected",
      );
      if (duplicate) {
        // The authorization code produced live tokens that will not be
        // stored; revoke them at the provider before refusing.
        try {
          await adapter.revoke(exchanged.tokens);
        } catch {
          // The 409 still stands; no secret was written locally.
        }
        throw new ConflictError("That account is already connected.");
      }

      const at = now();
      const secretReference = createSecretReference();
      const storedTokens: StoredProviderTokens = {
        provider: provider as ConnectedProvider,
        accessToken: exchanged.tokens.accessToken,
        ...(exchanged.tokens.refreshToken
          ? { refreshToken: exchanged.tokens.refreshToken }
          : {}),
        ...(exchanged.tokens.tokenType
          ? { tokenType: exchanged.tokens.tokenType }
          : {}),
        ...(exchanged.tokens.scope ? { scope: exchanged.tokens.scope } : {}),
        ...(exchanged.tokens.expiresAt
          ? { expiresAt: exchanged.tokens.expiresAt }
          : {}),
        ...(exchanged.tokens.idToken
          ? { idToken: exchanged.tokens.idToken }
          : {}),
        externalAccountId: exchanged.identity.externalAccountId,
        label: exchanged.identity.label,
      };
      await deps.secretsStore.put(secretReference, storedTokens);
      const record: ConnectedAccountRecord = {
        id: createId(),
        accountId: actor.account.id,
        provider: provider as ConnectedProvider,
        providerAccountLabel: exchanged.identity.label.slice(0, 200),
        externalAccountId: exchanged.identity.externalAccountId,
        secretReference,
        status: "connected",
        connectedAt: at,
        revokedAt: null,
        updatedAt: at,
      };
      try {
        const inserted = await deps.store.insertConnectedAccount(record);
        return toConnectedAccountProjection(inserted);
      } catch (error) {
        // Never leave an orphaned credential behind a failed row write.
        await deps.secretsStore.delete(secretReference).catch(() => undefined);
        throw error;
      }
    },

    async disconnectConnectedAccount(
      actor: ActorContext,
      connectedAccountId: string,
    ): Promise<ConnectedAccountProjection> {
      const row = await deps.store.findConnectedAccountByIdForAccount(
        connectedAccountId,
        actor.account.id,
      );
      if (!row) throw new NotFoundError();

      const stored = await deps.secretsStore
        .get<StoredProviderTokens>(row.secretReference)
        .catch(() => null);
      if (stored && row.status === "connected") {
        const adapter =
          row.provider === "google"
            ? deps.providers.google
            : deps.providers.microsoft;
        if (adapter) {
          try {
            const tokens: ProviderTokens = {
              provider: row.provider,
              accessToken: stored.accessToken,
              ...(stored.refreshToken
                ? { refreshToken: stored.refreshToken }
                : {}),
              ...(stored.tokenType ? { tokenType: stored.tokenType } : {}),
              ...(stored.scope ? { scope: stored.scope } : {}),
              ...(stored.expiresAt ? { expiresAt: stored.expiresAt } : {}),
              ...(stored.idToken ? { idToken: stored.idToken } : {}),
            };
            await adapter.revoke(tokens);
          } catch (error) {
            deps.logger?.warn(
              {
                provider: row.provider,
                kind: error instanceof ProviderError ? error.kind : "unknown",
              },
              "provider credential revocation failed during disconnect; local secret still deleted",
            );
          }
        }
      }

      // Immediate local invalidation (NFR-034): delete the secret before
      // anything else can read it again, even when provider revoke failed.
      await deps.secretsStore.delete(row.secretReference);
      const at = now();
      const transitioned = row.status === "connected";
      const updated = await deps.store.updateConnectedAccountForAccount(
        row.id,
        actor.account.id,
        {
          ...(transitioned
            ? { status: "revoked" as const, revokedAt: at }
            : {}),
          updatedAt: at,
        },
      );
      if (!updated) throw new NotFoundError();

      if (transitioned) {
        try {
          await deps.store.appendActionLogEntry({
            id: createId(),
            accountId: actor.account.id,
            personalAgentId: null,
            actorKind: "owner",
            ownerSessionId: null,
            friendThreadId: null,
            approvalRequestId: null,
            connectedActionId: null,
            summary: `You disconnected a ${row.provider === "google" ? "Google" : "Microsoft"} account.`,
            outcome: "completed",
            undoStatus: "notApplicable",
            relatedEntryId: null,
            createdAt: at,
          });
        } catch (error) {
          deps.logger?.error(
            { err: error instanceof Error ? error.name : "unknown" },
            "disconnect audit append failed",
          );
        }
      }
      return toConnectedAccountProjection(updated);
    },
  };
}

export type ConnectedAccountService = ReturnType<
  typeof createConnectedAccountService
>;
