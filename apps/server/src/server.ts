import { pathToFileURL } from "node:url";
import Fastify from "fastify";
import { createDatabase } from "./db/client.js";
import {
  loadDotEnv,
  parseEnv,
  requireDatabaseUrl,
  EnvError,
} from "./shared/env.js";
import { createLogger, type Logger } from "./shared/logger.js";

/**
 * HTTP entrypoint: builds the Fastify app, validates the environment at
 * boot (failing fast), then listens. The only entrypoint that serves HTTP;
 * queued work lives in src/worker.ts.
 *
 * GET /healthz is the Phase 0 baseline liveness/readiness surface
 * (NFR-008 health records): 200 with service status when the Relational
 * Store answers, 503 degraded when it does not.
 */
export interface BuildAppOptions {
  logger?: Logger;
  logLevel?: string;
  /** Returns true when the Relational Store answers; omit in unit boots. */
  dbPing?: () => Promise<boolean>;
}

export function buildApp(options: BuildAppOptions = {}) {
  const app = Fastify({
    loggerInstance: options.logger ?? createLogger(options.logLevel),
  });

  app.get("/healthz", async (_request, reply) => {
    let database = "not_configured";
    let healthy = true;
    if (options.dbPing) {
      try {
        healthy = await options.dbPing();
        database = healthy ? "ok" : "unavailable";
      } catch {
        healthy = false;
        database = "unavailable";
      }
    }
    return reply.status(healthy ? 200 : 503).send({
      status: healthy ? "ok" : "degraded",
      service: "envoy-server",
      timestamp: new Date().toISOString(),
      database,
    });
  });

  return app;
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
  const database = createDatabase(requireDatabaseUrl(env));
  const app = buildApp({ logger, dbPing: () => database.ping() });

  const shutdown = async (signal: string): Promise<void> => {
    logger.info({ signal }, "shutting down");
    await app.close();
    await database.close();
    process.exit(0);
  };
  process.once("SIGINT", () => void shutdown("SIGINT"));
  process.once("SIGTERM", () => void shutdown("SIGTERM"));

  try {
    await app.listen({ host: env.host, port: env.port });
    logger.info(
      { host: env.host, port: env.port, nodeEnv: env.nodeEnv },
      "server listening",
    );
  } catch (error) {
    logger.error({ err: error }, "failed to listen");
    await app.close();
    await database.close();
    process.exit(1);
  }
}

const isMain =
  process.argv[1] !== undefined &&
  import.meta.url === pathToFileURL(process.argv[1]).href;

if (isMain) {
  await main();
}
