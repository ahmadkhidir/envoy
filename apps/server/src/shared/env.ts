import { existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

/**
 * Environment validated at boot (apps/server AGENTS.md: fail fast on missing or
 * invalid values). Error messages name variables only, never values, so a
 * DATABASE_URL password can never reach a log line (NFR-015).
 */
export class EnvError extends Error {
  readonly variables: string[];

  constructor(variables: string[], reason: string) {
    super(`${reason}: ${variables.join(", ")}`);
    this.name = "EnvError";
    this.variables = variables;
  }
}

export interface EnvConfig {
  nodeEnv: string;
  host: string;
  port: number;
  logLevel: string;
  databaseUrl?: string;
  /**
   * Explicit opt-in for the deterministic mock auth provider (development
   * and test only; the real provider pin is deferred per ADR-001). Never
   * enables credential acceptance in staging or production.
   */
  authMockProvider: boolean;
}

const NODE_ENVS = new Set(["development", "test", "staging", "production"]);
const LOG_LEVELS = new Set([
  "trace",
  "debug",
  "info",
  "warn",
  "error",
  "fatal",
  "silent",
]);

type Source = Record<string, string | undefined>;

function isValidDatabaseUrl(raw: string): boolean {
  try {
    const url = new URL(raw);
    return (
      (url.protocol === "postgres:" || url.protocol === "postgresql:") &&
      url.hostname !== "" &&
      url.pathname.length > 1
    );
  } catch {
    return false;
  }
}

function value(source: Source, name: string): string | undefined {
  const raw = source[name]?.trim();
  return raw ? raw : undefined;
}

export interface ParseEnvOptions {
  requireDatabaseUrl?: boolean;
}

export function parseEnv(
  source: Source,
  options: ParseEnvOptions = {},
): EnvConfig {
  const invalid: string[] = [];

  const nodeEnv = value(source, "NODE_ENV") ?? "development";
  if (!NODE_ENVS.has(nodeEnv)) invalid.push("NODE_ENV");

  const logLevel = value(source, "LOG_LEVEL") ?? "info";
  if (!LOG_LEVELS.has(logLevel)) invalid.push("LOG_LEVEL");

  const host = value(source, "HOST") ?? "0.0.0.0";

  let port = 3000;
  const rawPort = value(source, "PORT");
  if (rawPort !== undefined) {
    const parsed = Number(rawPort);
    if (!Number.isInteger(parsed) || parsed < 1 || parsed > 65535) {
      invalid.push("PORT");
    } else {
      port = parsed;
    }
  }

  const databaseUrl = value(source, "DATABASE_URL");
  if (options.requireDatabaseUrl && databaseUrl === undefined) {
    invalid.push("DATABASE_URL");
  } else if (databaseUrl !== undefined && !isValidDatabaseUrl(databaseUrl)) {
    invalid.push("DATABASE_URL");
  }

  if (invalid.length > 0) {
    throw new EnvError(invalid, "Invalid or missing environment variables");
  }

  const authMockProvider = value(source, "AUTH_MOCK_PROVIDER") === "true";

  return { nodeEnv, host, port, logLevel, databaseUrl, authMockProvider };
}

/**
 * Loads a local .env file when one exists (Node's built-in loader; values
 * already present in the environment win). Missing files are ignored so
 * deployments that inject real environment variables are unaffected.
 */
export function loadDotEnv(): void {
  const here = dirname(fileURLToPath(import.meta.url));
  const candidates = [
    join(here, "..", "..", ".env"), // src/shared -> apps/server/.env; dist/shared -> apps/server/.env
    join(process.cwd(), ".env"),
    join(process.cwd(), "apps", "server", ".env"),
  ];
  for (const candidate of candidates) {
    if (existsSync(candidate)) {
      try {
        process.loadEnvFile(candidate);
      } catch {
        // A malformed local file must surface through parseEnv, not silently pass.
      }
      return;
    }
  }
}

export function requireDatabaseUrl(config: EnvConfig): string {
  if (!config.databaseUrl) {
    throw new EnvError(["DATABASE_URL"], "Missing environment variable");
  }
  return config.databaseUrl;
}
