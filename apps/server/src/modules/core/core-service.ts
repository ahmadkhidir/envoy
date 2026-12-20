import type { Logger } from "../../shared/logger.js";
import type { TelemetryLogger } from "../../shared/telemetry.js";
import { createAccountService } from "./account-service.js";
import {
  createAuthService,
  type ProviderTokenVerifier,
} from "./auth-service.js";
import { createFriendGroupService } from "./friend-group-service.js";
import { createFriendshipService } from "./friendship-service.js";
import type { CoreStore } from "./repository.js";
import { createSafetyService } from "./safety-service.js";
import type { CoreDeps } from "./service-context.js";

/**
 * Core Service composition (architecture.md, Core Service): accounts,
 * authentication, mutual-friendship consent, friend groups, and safety
 * controls over one persistence seam. HTTP routes delegate here; no
 * route touches the store directly.
 */
export interface CoreService {
  auth: ReturnType<typeof createAuthService>;
  accounts: ReturnType<typeof createAccountService>;
  friendships: ReturnType<typeof createFriendshipService>;
  friendGroups: ReturnType<typeof createFriendGroupService>;
  safety: ReturnType<typeof createSafetyService>;
}

export interface CreateCoreServiceOptions {
  store: CoreStore;
  providerVerifier: ProviderTokenVerifier;
  /** Structured logger: telemetry dispatch sink and failure notes. */
  logger: Logger | TelemetryLogger;
  now?: () => Date;
  createId?: () => string;
}

export function createCoreService(
  options: CreateCoreServiceOptions,
): CoreService {
  const logger = options.logger;
  const deps: CoreDeps = {
    store: options.store,
    telemetryLogger: logger as TelemetryLogger,
    logError: (eventId) => {
      if ("error" in logger && typeof logger.error === "function") {
        logger.error({ eventId }, "telemetry dispatch failed");
      }
    },
    now: options.now ?? (() => new Date()),
    createId: options.createId ?? (() => crypto.randomUUID()),
  };
  return {
    auth: createAuthService(deps, {
      providerVerifier: options.providerVerifier,
    }),
    accounts: createAccountService(deps),
    friendships: createFriendshipService(deps),
    friendGroups: createFriendGroupService(deps),
    safety: createSafetyService(deps),
  };
}
