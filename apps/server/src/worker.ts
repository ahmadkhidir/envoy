import { pathToFileURL } from "node:url";
import type { PgBoss } from "pg-boss";
import {
  loadDotEnv,
  parseEnv,
  requireDatabaseUrl,
  EnvError,
} from "./shared/env.js";
import { createLogger, type Logger } from "./shared/logger.js";
import {
  registerPingHandler,
  startPingBoss,
  stopPingBoss,
  PING_QUEUE,
  type PingHandlerHook,
} from "./shared/queue.js";

/**
 * Worker entrypoint: consumes the Postgres-backed queue for Agent
 * Orchestrator and tool steps. Never merged into the HTTP entrypoint;
 * scaling adds worker processes, not a new deployable. The Phase 0
 * baseline registers the ping job handler only.
 */
export interface StartedWorker {
  boss: PgBoss;
  close(): Promise<void>;
}

export async function startWorker(options: {
  databaseUrl: string;
  logger: Logger;
  onPing?: PingHandlerHook;
}): Promise<StartedWorker> {
  const boss = await startPingBoss(options.databaseUrl);
  await registerPingHandler(boss, options.logger, options.onPing);
  options.logger.info({ queue: PING_QUEUE }, "worker ready");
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
    env = parseEnv(process.env, { requireDatabaseUrl: true });
  } catch (error) {
    createLogger().error(
      { err: error instanceof EnvError ? { variables: error.variables } : error },
      "invalid environment; refusing to boot",
    );
    process.exit(1);
  }

  const logger = createLogger(env.logLevel);
  const worker = await startWorker({
    databaseUrl: requireDatabaseUrl(env),
    logger,
  });

  const shutdown = async (signal: string): Promise<void> => {
    logger.info({ signal }, "shutting down");
    await worker.close();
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
