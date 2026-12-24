import { pathToFileURL } from "node:url";
import Fastify, { type FastifyError } from "fastify";
import { createDatabase } from "./db/client.js";
import { createDrizzleCoreStore } from "./db/core-repository.js";
import {
  createCoreService,
  type CoreService,
} from "./modules/core/core-service.js";
import { createFirebaseProviderVerifier } from "./modules/core/firebase-verifier.js";
import { registerCoreRoutes } from "./modules/core/routes.js";
import { ApiError } from "./shared/errors.js";
import {
  enqueueFriendThreadNegotiation,
  enqueueOwnerSessionTurn,
  startPingBoss,
  stopPingBoss,
} from "./shared/queue.js";
import {
  loadDotEnv,
  parseEnv,
  requireDatabaseUrl,
  requireFirebaseProjectId,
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
  /**
   * Core Service (C-001..C-016, C-052). Omit only for health-only unit
   * boots; the real entrypoint always wires the Drizzle-backed service.
   */
  core?: CoreService;
}

/**
 * Renders every failure as the contract Error shape ({ code, message }):
 * domain ApiErrors keep their status, boundary validation failures are
 * 400, and anything else is a generic 500 with the cause logged
 * server-side only (never leaked to the client).
 */
export function buildApp(options: BuildAppOptions = {}) {
  const logger = options.logger ?? createLogger(options.logLevel);
  // removeAdditional off: contract bodies are additionalProperties:false,
  // and unknown fields must fail validation (400), never be stripped.
  const app = Fastify({
    loggerInstance: logger,
    ajv: { customOptions: { removeAdditional: false } },
  });
  app.setErrorHandler((error: FastifyError, _request, reply) => {
    if (error instanceof ApiError) {
      return reply.status(error.statusCode).send({
        code: error.code,
        message: error.message,
      });
    }
    if (error.validation) {
      return reply.status(400).send({
        code: "bad_request",
        message: "The request is invalid.",
      });
    }
    const statusCode = error.statusCode ?? 500;
    if (statusCode >= 400 && statusCode < 500) {
      return reply.status(statusCode).send({
        code: statusCode === 401 ? "unauthorized" : "bad_request",
        message:
          statusCode === 401
            ? "Authentication required."
            : "The request is invalid.",
      });
    }
    logger.error({ err: error }, "unhandled request error");
    return reply.status(500).send({
      code: "internal_error",
      message: "Internal server error.",
    });
  });

  app.setNotFoundHandler((_request, reply) => {
    return reply.status(404).send({
      code: "not_found",
      message: "Not found.",
    });
  });

  if (options.core) {
    registerCoreRoutes(app, options.core);
  }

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
    env = parseEnv(process.env, {
      requireDatabaseUrl: true,
      requireFirebaseProjectId: true,
    });
  } catch (error) {
    createLogger().error(
      { err: error instanceof EnvError ? { variables: error.variables } : error },
      "invalid environment; refusing to boot",
    );
    process.exit(1);
  }

  const logger = createLogger(env.logLevel);
  const database = createDatabase(requireDatabaseUrl(env));
  // HTTP only submits queued owner-session turns; the worker runs them
  // against the pinned model (FEAT-003). Firebase ID tokens are
  // verified for real against Google's Secure Token JWKS (ADR-005).
  const boss = await startPingBoss(requireDatabaseUrl(env));
  const core = createCoreService({
    store: createDrizzleCoreStore(database),
    providerVerifier: createFirebaseProviderVerifier({
      projectId: requireFirebaseProjectId(env),
    }),
    logger,
    submitSessionTurn: async (job) => {
      await enqueueOwnerSessionTurn(boss, job, logger);
    },
    submitFriendThreadNegotiation: async (job) => {
      await enqueueFriendThreadNegotiation(boss, job, logger);
    },
  });
  const app = buildApp({ logger, dbPing: () => database.ping(), core });

  const shutdown = async (signal: string): Promise<void> => {
    logger.info({ signal }, "shutting down");
    await app.close();
    await stopPingBoss(boss);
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
    await stopPingBoss(boss);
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
