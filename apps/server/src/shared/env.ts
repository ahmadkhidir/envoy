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
   * Firebase project id (ADR-005): the Secure Token issuer audience.
   * Configuration, never a committed secret; required at HTTP boot so
   * token verification can never run unconfigured.
   */
  firebaseProjectId?: string;
  /**
   * OpenCode Go API key (ADR-002), server-side only. Required at worker
   * boot: the owner-session turn fails fast with this named variable
   * rather than ever producing a substitute answer.
   */
  openCodeGoApiKey?: string;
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
  requireFirebaseProjectId?: boolean;
  requireOpenCodeGoApiKey?: boolean;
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

  const firebaseProjectId = value(source, "FIREBASE_PROJECT_ID");
  if (options.requireFirebaseProjectId && firebaseProjectId === undefined) {
    invalid.push("FIREBASE_PROJECT_ID");
  }

  const openCodeGoApiKey = value(source, "OPENCODE_GO_API_KEY");
  if (options.requireOpenCodeGoApiKey && openCodeGoApiKey === undefined) {
    invalid.push("OPENCODE_GO_API_KEY");
  }

  if (invalid.length > 0) {
    throw new EnvError(invalid, "Invalid or missing environment variables");
  }

  return {
    nodeEnv,
    host,
    port,
    logLevel,
    databaseUrl,
    firebaseProjectId,
    openCodeGoApiKey,
  };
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

export function requireFirebaseProjectId(config: EnvConfig): string {
  if (!config.firebaseProjectId) {
    throw new EnvError(["FIREBASE_PROJECT_ID"], "Missing environment variable");
  }
  return config.firebaseProjectId;
}

export function requireOpenCodeGoApiKey(config: EnvConfig): string {
  if (!config.openCodeGoApiKey) {
    throw new EnvError(["OPENCODE_GO_API_KEY"], "Missing environment variable");
  }
  return config.openCodeGoApiKey;
}
