import { describe, expect, it } from "vitest";
import { EnvError, parseEnv } from "./env.js";

const VALID_URL = "postgresql://envoy:local-only@localhost:5432/envoy";

describe("parseEnv", () => {
  it("applies defaults when nothing is set", () => {
    const config = parseEnv({});
    expect(config).toMatchObject({
      nodeEnv: "development",
      host: "0.0.0.0",
      port: 3000,
      logLevel: "info",
    });
    expect(config.databaseUrl).toBeUndefined();
  });

  it("accepts a valid DATABASE_URL", () => {
    const config = parseEnv(
      { DATABASE_URL: VALID_URL, PORT: "4100" },
      { requireDatabaseUrl: true },
    );
    expect(config.databaseUrl).toBe(VALID_URL);
    expect(config.port).toBe(4100);
  });

  it("fails fast naming DATABASE_URL when required but missing or empty", () => {
    for (const source of [{}, { DATABASE_URL: "" }, { DATABASE_URL: "  " }]) {
      try {
        parseEnv(source, { requireDatabaseUrl: true });
        expect.unreachable();
      } catch (error) {
        expect(error).toBeInstanceOf(EnvError);
        expect((error as EnvError).variables).toContain("DATABASE_URL");
        // The error must name the variable without echoing any value.
        expect((error as Error).message).not.toContain("local-only");
      }
    }
  });

  it("rejects a non-Postgres DATABASE_URL without echoing its value", () => {
    try {
      parseEnv({ DATABASE_URL: "mysql://u:hunter2@db/app" });
      expect.unreachable();
    } catch (error) {
      expect(error).toBeInstanceOf(EnvError);
      expect((error as Error).message).not.toContain("hunter2");
    }
  });

  it("parses FIREBASE_PROJECT_ID and OPENCODE_GO_API_KEY without echoing values", () => {
    const config = parseEnv({
      FIREBASE_PROJECT_ID: "envoy-test",
      OPENCODE_GO_API_KEY: "hunter2-secret",
    });
    expect(config.firebaseProjectId).toBe("envoy-test");
    expect(config.openCodeGoApiKey).toBe("hunter2-secret");
    expect(parseEnv({}).firebaseProjectId).toBeUndefined();
    expect(parseEnv({}).openCodeGoApiKey).toBeUndefined();
  });

  it("fails fast naming FIREBASE_PROJECT_ID / OPENCODE_GO_API_KEY when required", () => {
    try {
      parseEnv({}, { requireFirebaseProjectId: true });
      expect.unreachable();
    } catch (error) {
      expect(error).toBeInstanceOf(EnvError);
      expect((error as EnvError).variables).toContain("FIREBASE_PROJECT_ID");
    }
    try {
      parseEnv({}, { requireOpenCodeGoApiKey: true });
      expect.unreachable();
    } catch (error) {
      expect(error).toBeInstanceOf(EnvError);
      expect((error as EnvError).variables).toContain("OPENCODE_GO_API_KEY");
      expect((error as Error).message).not.toContain("hunter2");
    }
  });

  it("rejects invalid PORT, NODE_ENV, and LOG_LEVEL", () => {
    expect(() => parseEnv({ PORT: "0" })).toThrowError(EnvError);
    expect(() => parseEnv({ PORT: "not-a-port" })).toThrowError(EnvError);
    expect(() => parseEnv({ NODE_ENV: "prod" })).toThrowError(EnvError);
    expect(() => parseEnv({ LOG_LEVEL: "loud" })).toThrowError(EnvError);
  });
});
