import { describe, expect, it } from "vitest";
import {
  dispatchTelemetryEvent,
  TelemetryValidationError,
  TELEMETRY_EVENT_DEFINITIONS,
  type TelemetryEventId,
  type TelemetryLogger,
} from "./telemetry.js";

function capturingLogger(): TelemetryLogger & {
  records: Record<string, unknown>[];
} {
  const records: Record<string, unknown>[] = [];
  return {
    records,
    info(object) {
      records.push(object);
    },
  };
}

function validEvent(
  eventId: TelemetryEventId,
  properties: Record<string, unknown>,
): Record<string, unknown> {
  return {
    eventId,
    event_id: "7f3a1c2e-0000-4000-8000-000000000001",
    occurred_at: "2026-12-20T12:00:00.000Z",
    user_id: "user_pseudonymous_1",
    anonymous_id: "anon_1",
    session_id: "session_1",
    platform: "ios",
    app_version: "0.1.0",
    locale: "en-US",
    properties,
  };
}

const VALID_PROPERTIES: Record<TelemetryEventId, Record<string, unknown>> = {
  "EVT-001": { accountId: "acc_1" },
  "EVT-002": { friendshipId: "fr_1" },
  "EVT-003": { friendshipId: "fr_1" },
  "EVT-004": { ownerSessionId: "os_1" },
  "EVT-005": { ownerSessionId: "os_1" },
  "EVT-006": { friendThreadId: "ft_1", ownerSessionId: "os_1" },
  "EVT-007": { friendThreadId: "ft_1", personalAgentId: "pa_1" },
  "EVT-008": {
    friendThreadId: "ft_1",
    threadMessageId: "tm_1",
    personalAgentId: "pa_1",
  },
  "EVT-009": { friendThreadId: "ft_1" },
  "EVT-010": { friendThreadId: "ft_1" },
  "EVT-011": { actionLogEntryId: "ale_1", overrideKind: "edited" },
  "EVT-012": { approvalRequestId: "ar_1", decision: "approved" },
  "EVT-013": { connectedActionId: "ca_1", status: "executed" },
  "EVT-014": { friendThreadId: "ft_1", threadMessageId: "tm_1" },
  "EVT-015": {
    featureId: "FEAT-003",
    modelUsageRecordId: "mur_1",
    correlation_id: "corr_1",
    latency_ms: 42,
  },
};

describe("dispatchTelemetryEvent", () => {
  it.each(Object.keys(VALID_PROPERTIES) as TelemetryEventId[])(
    "accepts a valid %s payload and logs it",
    (eventId) => {
      const logger = capturingLogger();
      const validated = dispatchTelemetryEvent(
        logger,
        validEvent(eventId, VALID_PROPERTIES[eventId]),
      );
      expect(validated.event_name).toBe(
        TELEMETRY_EVENT_DEFINITIONS[eventId].name,
      );
      expect(logger.records).toHaveLength(1);
      expect(logger.records[0]).toMatchObject({
        telemetry: { eventId, event_name: validated.event_name },
      });
    },
  );

  it("rejects an unknown EVT id", () => {
    expect(() =>
      dispatchTelemetryEvent(
        capturingLogger(),
        validEvent("EVT-099" as TelemetryEventId, {}),
      ),
    ).toThrowError(TelemetryValidationError);
  });

  it("rejects a payload with no pseudonymous user_id (consent gating)", () => {
    const event = validEvent("EVT-001", { accountId: "acc_1" });
    delete event["user_id"];
    expect(() => dispatchTelemetryEvent(capturingLogger(), event)).toThrowError(
      /user_id/,
    );
  });

  it("rejects a payload missing a required key property", () => {
    expect(() =>
      dispatchTelemetryEvent(
        capturingLogger(),
        validEvent("EVT-006", { friendThreadId: "ft_1" }),
      ),
    ).toThrowError(/ownerSessionId/);
  });

  it("rejects properties not defined for the event", () => {
    expect(() =>
      dispatchTelemetryEvent(
        capturingLogger(),
        validEvent("EVT-001", { accountId: "acc_1", friendshipId: "fr_1" }),
      ),
    ).toThrowError(/friendshipId/);
  });

  it("rejects personal-data properties", () => {
    for (const key of ["email", "body", "purpose", "actionSummary"]) {
      expect(() =>
        dispatchTelemetryEvent(
          capturingLogger(),
          validEvent("EVT-001", { accountId: "acc_1", [key]: "x" }),
        ),
      ).toThrowError(TelemetryValidationError);
    }
  });

  it("rejects out-of-range categorical and numeric property values", () => {
    expect(() =>
      dispatchTelemetryEvent(
        capturingLogger(),
        validEvent("EVT-011", {
          actionLogEntryId: "ale_1",
          overrideKind: "deleted",
        }),
      ),
    ).toThrowError(/overrideKind/);
    expect(() =>
      dispatchTelemetryEvent(
        capturingLogger(),
        validEvent("EVT-013", {
          connectedActionId: "ca_1",
          status: "approved",
        }),
      ),
    ).toThrowError(/status/);
    expect(() =>
      dispatchTelemetryEvent(
        capturingLogger(),
        validEvent("EVT-015", {
          featureId: "FEAT-99",
          modelUsageRecordId: "mur_1",
          correlation_id: "corr_1",
          latency_ms: -1,
        }),
      ),
    ).toThrowError(TelemetryValidationError);
  });

  it("rejects a non-ISO occurred_at and a mismatched event_name", () => {
    const badTime = validEvent("EVT-001", { accountId: "acc_1" });
    badTime["occurred_at"] = "yesterday";
    expect(() =>
      dispatchTelemetryEvent(capturingLogger(), badTime),
    ).toThrowError(/occurred_at/);

    const badName = validEvent("EVT-001", { accountId: "acc_1" });
    badName["event_name"] = "friendship_invited";
    expect(() =>
      dispatchTelemetryEvent(capturingLogger(), badName),
    ).toThrowError(/event_name/);
  });

  it("does not log when validation fails", () => {
    const logger = capturingLogger();
    expect(() =>
      dispatchTelemetryEvent(logger, validEvent("EVT-009", {})),
    ).toThrowError(TelemetryValidationError);
    expect(logger.records).toHaveLength(0);
  });
});
