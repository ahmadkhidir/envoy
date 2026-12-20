import pino, { type Logger } from "pino";

export type { Logger };

/**
 * Structured JSON logger for boot, job, and telemetry records. Paths that can
 * carry credentials or personal data are redacted so an accidental log call
 * cannot leak a secret or unmasked identity (NFR-015, NFR-019 baseline).
 */
export function createLogger(level = "info"): Logger {
  return pino({
    level,
    base: { service: "envoy-server" },
    timestamp: pino.stdTimeFunctions.isoTime,
    redact: {
      paths: [
        "*.password",
        "*.secret",
        "*.secretReference",
        "*.authorization",
        "*.token",
        "*.accessToken",
        "*.refreshToken",
        "*.databaseUrl",
        "DATABASE_URL",
        "req.headers.authorization",
        "req.headers.cookie",
      ],
      censor: "[redacted]",
    },
  });
}
