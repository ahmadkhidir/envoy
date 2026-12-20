import { randomUUID } from "node:crypto";
import { PgBoss } from "pg-boss";
import type { Logger } from "./logger.js";

/**
 * Postgres-backed queue submission and the baseline ping job (pg-boss).
 * The worker entrypoint consumes jobs; HTTP code only ever submits here,
 * never blocks on a step. Each ping carries a job-scoped id (pingId) logged
 * with the outcome so enqueue-to-completion is traceable in JSON logs.
 */
export const PING_QUEUE = "ping";

export interface PingJobData {
  pingId: string;
  sentAt: string;
}

export interface PingJobResult {
  pingId: string;
  receivedAt: string;
}

export async function createPingBoss(databaseUrl: string): Promise<PgBoss> {
  return new PgBoss(databaseUrl);
}

export async function ensurePingQueue(boss: PgBoss): Promise<void> {
  const existing = await boss.getQueue(PING_QUEUE);
  if (!existing) {
    await boss.createQueue(PING_QUEUE);
  }
}

/** Starts a pg-boss instance against the Relational Store and ensures the ping queue exists. */
export async function startPingBoss(databaseUrl: string): Promise<PgBoss> {
  const boss = await createPingBoss(databaseUrl);
  await boss.start();
  await ensurePingQueue(boss);
  return boss;
}

export type PingHandlerHook = (
  data: PingJobData,
  result: PingJobResult,
) => void;

/** Registers the baseline ping handler: logs each job and answers with a pong result. */
export async function registerPingHandler(
  boss: PgBoss,
  logger: Logger,
  onPing?: PingHandlerHook,
): Promise<string> {
  return boss.work<PingJobData, PingJobResult[]>(PING_QUEUE, async (jobs) => {
    const results: PingJobResult[] = jobs.map((job) => {
      const result: PingJobResult = {
        pingId: job.data.pingId,
        receivedAt: new Date().toISOString(),
      };
      logger.info(
        { queue: PING_QUEUE, jobId: job.id, pingId: job.data.pingId },
        "ping job received",
      );
      onPing?.(job.data, result);
      return result;
    });
    return results;
  });
}

export interface EnqueuedPing {
  jobId: string;
  pingId: string;
}

/** Enqueues one ping job and returns its job and ping ids. */
export async function enqueuePing(
  boss: PgBoss,
  logger?: Logger,
  pingId: string = randomUUID(),
): Promise<EnqueuedPing> {
  const data: PingJobData = {
    pingId,
    sentAt: new Date().toISOString(),
  };
  const jobId = await boss.send(PING_QUEUE, data);
  if (jobId === null) {
    throw new Error("pg-boss did not return a job id for the ping job");
  }
  logger?.info(
    { queue: PING_QUEUE, jobId, pingId },
    "ping job enqueued",
  );
  return { jobId, pingId };
}

/** Polls a job until it completes, fails, or the timeout elapses. */
export async function waitForPingCompletion(
  boss: PgBoss,
  jobId: string,
  timeoutMs = 15_000,
  pollMs = 250,
): Promise<unknown> {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    const job = await boss.getJobById(PING_QUEUE, jobId);
    if (job) {
      if (job.state === "completed") {
        return job.output ?? {};
      }
      if (job.state === "failed" || job.state === "cancelled") {
        throw new Error(`ping job ${jobId} ended in state ${job.state}`);
      }
    }
    if (Date.now() >= deadline) {
      throw new Error(
        `timed out after ${timeoutMs}ms waiting for ping job ${jobId}; is the worker running?`,
      );
    }
    await new Promise((resolve) => setTimeout(resolve, pollMs));
  }
}

export async function stopPingBoss(boss: PgBoss): Promise<void> {
  await boss.stop({ graceful: false });
}
