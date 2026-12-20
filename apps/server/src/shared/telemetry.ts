/**
 * Telemetry dispatcher baseline (analytics.md, EVT-001..EVT-015).
 *
 * This module only validates and logs. No feature code calls it yet, so no
 * feature event is fabricated by the baseline: future feature work emits
 * through dispatchTelemetryEvent at the moment the documented trigger
 * occurs. Payloads carry record IDs and categorical states only — never
 * personal data such as emails, message bodies, purposes, summaries, or
 * free text (analytics.md content exclusion, NFR-023/NFR-024) — and every
 * event must carry the common properties, including a pseudonymous
 * user_id, so nothing is emitted before account creation ties activity to
 * an owner (consent gating).
 */

export type TelemetryEventId =
  | "EVT-001"
  | "EVT-002"
  | "EVT-003"
  | "EVT-004"
  | "EVT-005"
  | "EVT-006"
  | "EVT-007"
  | "EVT-008"
  | "EVT-009"
  | "EVT-010"
  | "EVT-011"
  | "EVT-012"
  | "EVT-013"
  | "EVT-014"
  | "EVT-015";

export interface TelemetryLogger {
  info: (object: Record<string, unknown>, message: string) => void;
}

export interface TelemetryEventInput {
  eventId: TelemetryEventId;
  event_id: string;
  occurred_at: string;
  user_id: string;
  anonymous_id: string;
  session_id: string;
  platform: string;
  app_version: string;
  locale: string;
  event_name?: string;
  properties: Record<string, unknown>;
}

export interface ValidatedTelemetryEvent extends TelemetryEventInput {
  event_name: string;
}

export class TelemetryValidationError extends Error {
  readonly issues: string[];

  constructor(issues: string[]) {
    super(`Invalid telemetry event: ${issues.join("; ")}`);
    this.name = "TelemetryValidationError";
    this.issues = issues;
  }
}

interface EventDefinition {
  name: string;
  requiredProperties: string[];
  propertyValidators?: Record<
    string,
    (value: unknown) => boolean
  >;
}

const nonEmptyString = (value: unknown): value is string =>
  typeof value === "string" && value.trim() !== "";

const oneOf =
  (allowed: readonly string[]) =>
  (value: unknown): boolean =>
    typeof value === "string" && allowed.includes(value);

const nonNegativeNumber = (value: unknown): boolean =>
  typeof value === "number" && Number.isFinite(value) && value >= 0;

const featureId = (value: unknown): boolean =>
  typeof value === "string" && /^FEAT-[0-9]{3}$/.test(value);

/** Key properties per analytics.md Event Taxonomy; nothing else is allowed. */
export const TELEMETRY_EVENT_DEFINITIONS: Record<
  TelemetryEventId,
  EventDefinition
> = {
  "EVT-001": { name: "account_created", requiredProperties: ["accountId"] },
  "EVT-002": { name: "friendship_invited", requiredProperties: ["friendshipId"] },
  "EVT-003": {
    name: "friendship_activated",
    requiredProperties: ["friendshipId"],
  },
  "EVT-004": {
    name: "owner_session_started",
    requiredProperties: ["ownerSessionId"],
  },
  "EVT-005": {
    name: "owner_session_message_sent",
    requiredProperties: ["ownerSessionId"],
  },
  "EVT-006": {
    name: "friend_thread_proposed",
    requiredProperties: ["friendThreadId", "ownerSessionId"],
  },
  "EVT-007": {
    name: "agent_joining_confirmed",
    requiredProperties: ["friendThreadId", "personalAgentId"],
  },
  "EVT-008": {
    name: "agent_message_sent",
    requiredProperties: ["friendThreadId", "threadMessageId", "personalAgentId"],
  },
  "EVT-009": {
    name: "friend_thread_confirmed",
    requiredProperties: ["friendThreadId"],
  },
  "EVT-010": {
    name: "friend_thread_escalated",
    requiredProperties: ["friendThreadId"],
  },
  "EVT-011": {
    name: "agent_action_overridden",
    requiredProperties: ["actionLogEntryId", "overrideKind"],
    propertyValidators: {
      overrideKind: oneOf(["edited", "reversed", "blocked"]),
    },
  },
  "EVT-012": {
    name: "approval_decided",
    requiredProperties: ["approvalRequestId", "decision"],
    propertyValidators: { decision: oneOf(["approved", "denied"]) },
  },
  "EVT-013": {
    name: "connected_action_completed",
    requiredProperties: ["connectedActionId", "status"],
    propertyValidators: { status: oneOf(["executed", "failed"]) },
  },
  "EVT-014": {
    name: "disclosure_failure_confirmed",
    requiredProperties: ["friendThreadId", "threadMessageId"],
  },
  "EVT-015": {
    name: "model_step_completed",
    requiredProperties: [
      "featureId",
      "modelUsageRecordId",
      "correlation_id",
      "latency_ms",
    ],
    propertyValidators: {
      featureId,
      correlation_id: nonEmptyString,
      latency_ms: nonNegativeNumber,
    },
  },
};

/** Property keys that would put personal data or free text in a payload. */
const FORBIDDEN_PROPERTY_KEYS = new Set([
  "email",
  "emailaddress",
  "body",
  "messagebody",
  "messagetext",
  "content",
  "text",
  "purpose",
  "threadpurpose",
  "detail",
  "detailtext",
  "description",
  "descriptiontext",
  "summary",
  "actionsummary",
  "targetsummary",
  "resultsummary",
  "counterpartylabel",
  "displayname",
  "name",
  "fullname",
  "instructiontext",
  "secret",
  "secretreference",
  "password",
  "token",
  "label",
]);

const COMMON_STRING_FIELDS = [
  "event_id",
  "user_id",
  "anonymous_id",
  "session_id",
  "platform",
  "app_version",
  "locale",
] as const;

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return (
    typeof value === "object" && value !== null && !Array.isArray(value)
  );
}

/**
 * Validates an event payload against its EVT-### definition and the common
 * properties, logs it as one structured record, and returns the validated
 * event (with event_name resolved from the taxonomy). Throws
 * TelemetryValidationError listing offending field names (never values).
 */
export function dispatchTelemetryEvent(
  logger: TelemetryLogger,
  input: unknown,
): ValidatedTelemetryEvent {
  const issues: string[] = [];
  if (!isPlainObject(input)) {
    throw new TelemetryValidationError(["event must be an object"]);
  }

  const eventId = input["eventId"];
  const definition =
    typeof eventId === "string"
      ? TELEMETRY_EVENT_DEFINITIONS[eventId as TelemetryEventId]
      : undefined;
  if (eventId === undefined) {
    issues.push("eventId is required");
  } else if (!definition) {
    issues.push("eventId is not a defined EVT-### event");
  }

  for (const field of COMMON_STRING_FIELDS) {
    if (!nonEmptyString(input[field])) {
      issues.push(`${field} is required`);
    }
  }

  const occurredAt = input["occurred_at"];
  if (
    !nonEmptyString(occurredAt) ||
    !occurredAt.includes("T") ||
    Number.isNaN(Date.parse(occurredAt))
  ) {
    issues.push("occurred_at must be an ISO-8601 timestamp");
  }

  if (
    input["event_name"] !== undefined &&
    definition &&
    input["event_name"] !== definition.name
  ) {
    issues.push("event_name does not match eventId");
  }

  const properties = input["properties"];
  if (!isPlainObject(properties)) {
    issues.push("properties must be an object");
  } else if (definition) {
    for (const key of Object.keys(properties)) {
      const normalized = key.toLowerCase().replace(/[^a-z0-9]/g, "");
      if (FORBIDDEN_PROPERTY_KEYS.has(normalized)) {
        issues.push(`properties.${key} is not allowed in telemetry`);
      } else if (!definition.requiredProperties.includes(key)) {
        issues.push(`properties.${key} is not defined for ${eventId as string}`);
      }
    }
    for (const key of definition.requiredProperties) {
      const propertyValue = properties[key];
      const validator = definition.propertyValidators?.[key];
      if (validator ? !validator(propertyValue) : !nonEmptyString(propertyValue)) {
        issues.push(`properties.${key} is required and must be valid`);
      }
    }
  }

  if (issues.length > 0) {
    throw new TelemetryValidationError(issues);
  }

  const validated: ValidatedTelemetryEvent = {
    ...(input as unknown as TelemetryEventInput),
    event_name: definition?.name as string,
  };
  logger.info({ telemetry: validated }, "telemetry event dispatched");
  return validated;
}
