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

/**
 * Owner-session turn queue (FEAT-003): the HTTP entrypoint only ever
 * submits here; the worker's orchestrator step runs the policy gate,
 * retrieval, and the pinned-model call, then persists the agent
 * reply. Each job carries the owner message id as its idempotency
 * key — the worker derives the reply id from it, so duplicate
 * delivery returns the recorded outcome without a second model step.
 */
export const OWNER_SESSION_TURN_QUEUE = "owner-session-turn";

/**
 * Friend-thread negotiation queue (FEAT-005): Core submits one step
 * after a joining confirmation makes a thread active (or reopens a
 * confirmed plan); the worker runs it against the pinned model. Each
 * job carries an idempotency key persisted with the thread's audit
 * trail so duplicate delivery returns the recorded outcome without a
 * second model step.
 */
export const FRIEND_THREAD_NEGOTIATION_QUEUE = "friend-thread-negotiation";

export interface FriendThreadNegotiationJobData {
  friendThreadId: string;
  idempotencyKey: string;
  trigger: "join" | "addParticipant" | "resume" | "manual";
}

export type FriendThreadNegotiationHandler = (
  data: FriendThreadNegotiationJobData,
) => Promise<unknown>;

export interface OwnerSessionTurnJobData {
  ownerSessionId: string;
  ownerMessageId: string;
  accountId: string;
  personalAgentId: string;
  idempotencyKey: string;
}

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

export async function ensureOwnerSessionTurnQueue(boss: PgBoss): Promise<void> {
  const existing = await boss.getQueue(OWNER_SESSION_TURN_QUEUE);
  if (!existing) {
    await boss.createQueue(OWNER_SESSION_TURN_QUEUE);
  }
}

export async function ensureFriendThreadNegotiationQueue(
  boss: PgBoss,
): Promise<void> {
  const existing = await boss.getQueue(FRIEND_THREAD_NEGOTIATION_QUEUE);
  if (!existing) {
    await boss.createQueue(FRIEND_THREAD_NEGOTIATION_QUEUE);
  }
}

/** Starts a pg-boss instance against the Relational Store and ensures baseline queues exist. */
export async function startPingBoss(databaseUrl: string): Promise<PgBoss> {
  const boss = await createPingBoss(databaseUrl);
  await boss.start();
  await ensurePingQueue(boss);
  await ensureOwnerSessionTurnQueue(boss);
  await ensureFriendThreadNegotiationQueue(boss);
  return boss;
}

/** Enqueues one owner-session turn; a null job id means an identical step is already queued. */
export async function enqueueOwnerSessionTurn(
  boss: PgBoss,
  data: OwnerSessionTurnJobData,
  logger?: Logger,
): Promise<string | null> {
  const jobId = await boss.send(OWNER_SESSION_TURN_QUEUE, data, {
    retryLimit: 2,
    retryDelay: 5,
  });
  logger?.info(
    {
      queue: OWNER_SESSION_TURN_QUEUE,
      jobId,
      ownerSessionId: data.ownerSessionId,
      ownerMessageId: data.ownerMessageId,
    },
    "owner-session turn enqueued",
  );
  return jobId;
}

export type OwnerSessionTurnHandler = (
  data: OwnerSessionTurnJobData,
) => Promise<unknown>;

/** Enqueues one friend-thread negotiation step with bounded retries. */
export async function enqueueFriendThreadNegotiation(
  boss: PgBoss,
  data: FriendThreadNegotiationJobData,
  logger?: Logger,
): Promise<string | null> {
  const jobId = await boss.send(FRIEND_THREAD_NEGOTIATION_QUEUE, data, {
    retryLimit: 2,
    retryDelay: 5,
  });
  logger?.info(
    {
      queue: FRIEND_THREAD_NEGOTIATION_QUEUE,
      jobId,
      friendThreadId: data.friendThreadId,
      trigger: data.trigger,
    },
    "friend-thread negotiation enqueued",
  );
  return jobId;
}

/** Registers the friend-thread negotiation consumer: one orchestrator step per job. */
export async function registerFriendThreadNegotiationHandler(
  boss: PgBoss,
  logger: Logger,
  handler: FriendThreadNegotiationHandler,
): Promise<string> {
  return boss.work<FriendThreadNegotiationJobData, unknown[]>(
    FRIEND_THREAD_NEGOTIATION_QUEUE,
    async (jobs) => {
      const results: unknown[] = [];
      for (const job of jobs) {
        const result = await handler(job.data);
        logger.info(
          {
            queue: FRIEND_THREAD_NEGOTIATION_QUEUE,
            jobId: job.id,
            friendThreadId: job.data.friendThreadId,
            trigger: job.data.trigger,
          },
          "friend-thread negotiation processed",
        );
        results.push(result);
      }
      return results;
    },
  );
}

/** Registers the owner-session turn consumer: one orchestrator step per job. */
export async function registerOwnerSessionTurnHandler(
  boss: PgBoss,
  logger: Logger,
  handler: OwnerSessionTurnHandler,
): Promise<string> {
  return boss.work<OwnerSessionTurnJobData, unknown[]>(
    OWNER_SESSION_TURN_QUEUE,
    async (jobs) => {
      const results: unknown[] = [];
      for (const job of jobs) {
        const result = await handler(job.data);
        logger.info(
          {
            queue: OWNER_SESSION_TURN_QUEUE,
            jobId: job.id,
            ownerSessionId: job.data.ownerSessionId,
            ownerMessageId: job.data.ownerMessageId,
          },
          "owner-session turn processed",
        );
        results.push(result);
      }
      return results;
    },
  );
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
