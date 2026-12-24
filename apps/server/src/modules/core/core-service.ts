import type { Logger } from "../../shared/logger.js";
import type { TelemetryLogger } from "../../shared/telemetry.js";
import { createRetrieval, type Retrieval } from "../retrieval/retrieval.js";
import { createAccountService } from "./account-service.js";
import { createApprovalService } from "./approval-service.js";
import {
  createAuthService,
  type ProviderTokenVerifier,
} from "./auth-service.js";
import { createConfirmedMemoryService } from "./confirmed-memory-service.js";
import { createFriendGroupService } from "./friend-group-service.js";
import {
  createFriendThreadService,
  type FriendThreadNegotiationSubmitter,
} from "./friend-thread-service.js";
import { createFriendshipService } from "./friendship-service.js";
import {
  createOwnerSessionService,
  type SessionTurnSubmitter,
} from "./owner-session-service.js";
import { createPolicyControlsService } from "./policy-controls-service.js";
import type { CoreStore } from "./repository.js";
import { createSafetyService } from "./safety-service.js";
import type { CoreDeps } from "./service-context.js";

/**
 * Core Service composition (architecture.md, Core Service): accounts,
 * authentication, mutual-friendship consent, friend groups, owner
 * sessions (FEAT-003), owner controls (FEAT-006), confirmed memory
 * (FEAT-010), approvals (FEAT-007), and safety controls over one
 * persistence seam. HTTP routes delegate here; no route touches the
 * store directly. Owner-session turns are submitted to the queued
 * orchestrator through `submitSessionTurn` — production wires the
 * Postgres queue, tests wire the processor directly.
 */
export interface CoreService {
  auth: ReturnType<typeof createAuthService>;
  accounts: ReturnType<typeof createAccountService>;
  friendships: ReturnType<typeof createFriendshipService>;
  friendGroups: ReturnType<typeof createFriendGroupService>;
  friendThreads: ReturnType<typeof createFriendThreadService>;
  safety: ReturnType<typeof createSafetyService>;
  ownerSessions: ReturnType<typeof createOwnerSessionService>;
  policyControls: ReturnType<typeof createPolicyControlsService>;
  confirmedMemory: ReturnType<typeof createConfirmedMemoryService>;
  approvals: ReturnType<typeof createApprovalService>;
}

export interface CreateCoreServiceOptions {
  store: CoreStore;
  providerVerifier: ProviderTokenVerifier;
  /** Structured logger: telemetry dispatch sink and failure notes. */
  logger: Logger | TelemetryLogger;
  now?: () => Date;
  createId?: () => string;
  /** Queued owner-session turn submission (C-021 async path). */
  submitSessionTurn?: SessionTurnSubmitter;
  /** Queued friend-thread negotiation step submission (FEAT-005). */
  submitFriendThreadNegotiation?: FriendThreadNegotiationSubmitter;
  /** Session-scoped retrieval; defaults to the store-backed retrieval. */
  retrieval?: Retrieval;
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
  const retrieval = options.retrieval ?? createRetrieval(options.store);
  return {
    auth: createAuthService(deps, {
      providerVerifier: options.providerVerifier,
    }),
    accounts: createAccountService(deps),
    friendships: createFriendshipService(deps),
    friendGroups: createFriendGroupService(deps),
    friendThreads: createFriendThreadService(deps, {
      submitNegotiation: options.submitFriendThreadNegotiation,
    }),
    safety: createSafetyService(deps),
    ownerSessions: createOwnerSessionService(deps, {
      submitSessionTurn: options.submitSessionTurn,
      retrieval,
    }),
    policyControls: createPolicyControlsService(deps),
    confirmedMemory: createConfirmedMemoryService(deps),
    approvals: createApprovalService(deps),
  };
}
