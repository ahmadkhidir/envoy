import {
  dispatchTelemetryEvent,
  type TelemetryEventId,
  type TelemetryLogger,
} from "../../shared/telemetry.js";
import type { CoreStore } from "./repository.js";

/** Dependencies shared by every Core sub-service. */
export interface CoreDeps {
  store: CoreStore;
  /** Telemetry sink; the pino logger satisfies it in production. */
  telemetryLogger: TelemetryLogger;
  /** Operational logger for dispatch-failure notes (values never logged). */
  logError: (eventId: TelemetryEventId) => void;
  now: () => Date;
  createId: () => string;
}

export interface EmitEventInput {
  eventId: TelemetryEventId;
  /** Pseudonymous owner id: the account id, never an email or name. */
  userId: string;
  sessionId: string;
  locale: string;
  properties: Record<string, unknown>;
}

/**
 * Emits one taxonomy event (analytics.md) through the validated
 * dispatcher. Common properties are server-derived: the account is its
 * own pseudonymous user and anonymous id, the Envoy session ties the
 * event to the authenticated call, and platform/app_version name the
 * emitting service rather than a device. A dispatch failure is logged
 * with the event id only and never fails the domain operation.
 */
export function emitTelemetry(deps: CoreDeps, input: EmitEventInput): void {
  try {
    dispatchTelemetryEvent(deps.telemetryLogger, {
      eventId: input.eventId,
      event_id: deps.createId(),
      occurred_at: deps.now().toISOString(),
      user_id: input.userId,
      anonymous_id: input.userId,
      session_id: input.sessionId,
      platform: "server",
      app_version: "server",
      locale: input.locale,
      properties: input.properties,
    });
  } catch {
    deps.logError(input.eventId);
  }
}

/** Exact-email shape shared by sign-in and friendship invites (FEAT-002). */
export function normalizeEmail(raw: string): string | null {
  const email = raw.trim().toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254) {
    return null;
  }
  return email;
}
