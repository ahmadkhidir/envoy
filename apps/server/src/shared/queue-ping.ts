import { pathToFileURL } from "node:url";
import {
  loadDotEnv,
  parseEnv,
  requireDatabaseUrl,
  EnvError,
} from "./env.js";
import { createLogger } from "./logger.js";
import {
  enqueuePing,
  startPingBoss,
  stopPingBoss,
  waitForPingCompletion,
} from "./queue.js";

/**
 * Queue probe (`pnpm --filter @envoy/server queue:ping`): enqueues one
 * baseline ping job and waits for a worker to complete it. Run the worker
 * entrypoint first; a timeout here means no worker consumed the job.
 */
export async function main(): Promise<void> {
  loadDotEnv();
  let env;
  try {
    env = parseEnv(process.env, { requireDatabaseUrl: true });
  } catch (error) {
    createLogger().error(
      { err: error instanceof EnvError ? { variables: error.variables } : error },
      "invalid environment; refusing to run",
    );
    process.exit(1);
  }

  const logger = createLogger(env.logLevel);
  const boss = await startPingBoss(requireDatabaseUrl(env));
  try {
    const { jobId, pingId } = await enqueuePing(boss, logger);
    const output = await waitForPingCompletion(boss, jobId);
    logger.info({ jobId, pingId, output }, "ping job completed");
  } finally {
    await stopPingBoss(boss);
  }
}

const isMain =
  process.argv[1] !== undefined &&
  import.meta.url === pathToFileURL(process.argv[1]).href;

if (isMain) {
  await main();
}
