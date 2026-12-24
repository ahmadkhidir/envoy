import { pathToFileURL } from "node:url";
import type { PgBoss } from "pg-boss";
import { createDatabase } from "./db/client.js";
import { createDrizzleCoreStore } from "./db/core-repository.js";
import {
  createPinnedLiveModelGateway,
  type ModelGateway,
} from "./model-gateway/model-gateway.js";
import { createDrizzleModelUsageRecorder } from "./model-gateway/usage-recorder.js";
import { createFriendThreadNegotiationProcessor } from "./modules/orchestrator/friend-thread-negotiation.js";
import { createSessionTurnProcessor } from "./modules/orchestrator/session-turn.js";
import { createRetrieval } from "./modules/retrieval/retrieval.js";
import {
  loadDotEnv,
  parseEnv,
  requireDatabaseUrl,
  requireOpenCodeGoApiKey,
  EnvError,
} from "./shared/env.js";
import { createLogger, type Logger } from "./shared/logger.js";
import {
  registerFriendThreadNegotiationHandler,
  registerOwnerSessionTurnHandler,
  registerPingHandler,
  startPingBoss,
  stopPingBoss,
  FRIEND_THREAD_NEGOTIATION_QUEUE,
  OWNER_SESSION_TURN_QUEUE,
  PING_QUEUE,
  type FriendThreadNegotiationHandler,
  type OwnerSessionTurnHandler,
  type PingHandlerHook,
} from "./shared/queue.js";

/**
 * Worker entrypoint: consumes the Postgres-backed queue for Agent
 * Orchestrator and tool steps. Never merged into the HTTP entrypoint;
 * scaling adds worker processes, not a new deployable. Owner-session
 * turns run here against the pinned model only — construction fails
 * fast naming OPENCODE_GO_API_KEY when it is missing, so no fake
 * answer can ever stand in (FEAT-003, ADR-002).
 */
export interface StartedWorker {
  boss: PgBoss;
  close(): Promise<void>;
}

export async function startWorker(options: {
  databaseUrl: string;
  logger: Logger;
  onPing?: PingHandlerHook;
  onOwnerSessionTurn?: OwnerSessionTurnHandler;
  onFriendThreadNegotiation?: FriendThreadNegotiationHandler;
}): Promise<StartedWorker> {
  const boss = await startPingBoss(options.databaseUrl);
  await registerPingHandler(boss, options.logger, options.onPing);
  if (options.onOwnerSessionTurn) {
    await registerOwnerSessionTurnHandler(
      boss,
      options.logger,
      options.onOwnerSessionTurn,
    );
  }
  if (options.onFriendThreadNegotiation) {
    await registerFriendThreadNegotiationHandler(
      boss,
      options.logger,
      options.onFriendThreadNegotiation,
    );
  }
  options.logger.info(
    {
      queue: PING_QUEUE,
      sessionTurnQueue: OWNER_SESSION_TURN_QUEUE,
      negotiationQueue: FRIEND_THREAD_NEGOTIATION_QUEUE,
    },
    "worker ready",
  );
  return {
    boss,
    async close(): Promise<void> {
      await stopPingBoss(boss);
    },
  };
}

export async function main(): Promise<void> {
  loadDotEnv();
  let env;
  try {
    env = parseEnv(process.env, {
      requireDatabaseUrl: true,
      requireOpenCodeGoApiKey: true,
    });
  } catch (error) {
    createLogger().error(
      { err: error instanceof EnvError ? { variables: error.variables } : error },
      "invalid environment; refusing to boot",
    );
    process.exit(1);
  }

  const logger = createLogger(env.logLevel);
  const databaseUrl = requireDatabaseUrl(env);
  const database = createDatabase(databaseUrl);
  const store = createDrizzleCoreStore(database);
  const gateway: ModelGateway = createPinnedLiveModelGateway({
    apiKey: requireOpenCodeGoApiKey(env),
    recorder: createDrizzleModelUsageRecorder(database),
  });
  const processor = createSessionTurnProcessor({
    store,
    retrieval: createRetrieval(store),
    gateway,
    telemetryLogger: logger,
    logger,
  });
  const negotiationProcessor = createFriendThreadNegotiationProcessor({
    store,
    gateway,
    telemetryLogger: logger,
    logger,
  });
  const worker = await startWorker({
    databaseUrl,
    logger,
    onOwnerSessionTurn: async (data) =>
      processor.processOwnerSessionTurn(data),
    onFriendThreadNegotiation: async (data) =>
      negotiationProcessor.processFriendThreadNegotiation(data),
  });

  const shutdown = async (signal: string): Promise<void> => {
    logger.info({ signal }, "shutting down");
    await worker.close();
    await database.close();
    process.exit(0);
  };
  process.once("SIGINT", () => void shutdown("SIGINT"));
  process.once("SIGTERM", () => void shutdown("SIGTERM"));
}

const isMain =
  process.argv[1] !== undefined &&
  import.meta.url === pathToFileURL(process.argv[1]).href;

if (isMain) {
  await main();
}
