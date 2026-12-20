import { describe, expect, it } from "vitest";
import { buildApp } from "./server.js";
import { createLogger } from "./shared/logger.js";

const silentLogger = () => createLogger("silent");

describe("buildApp GET /healthz", () => {
  it("returns 200 with service status when no database is configured", async () => {
    const app = buildApp({ logger: silentLogger() });
    const response = await app.inject({ method: "GET", url: "/healthz" });
    expect(response.statusCode).toBe(200);
    const body = response.json() as Record<string, unknown>;
    expect(body).toMatchObject({
      status: "ok",
      service: "envoy-server",
      database: "not_configured",
    });
    expect(typeof body["timestamp"]).toBe("string");
    await app.close();
  });

  it("returns 200 database ok when the store answers", async () => {
    const app = buildApp({
      logger: silentLogger(),
      dbPing: async () => true,
    });
    const response = await app.inject({ method: "GET", url: "/healthz" });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toMatchObject({ status: "ok", database: "ok" });
    await app.close();
  });

  it("returns 503 degraded when the store does not answer", async () => {
    const app = buildApp({
      logger: silentLogger(),
      dbPing: async () => false,
    });
    const response = await app.inject({ method: "GET", url: "/healthz" });
    expect(response.statusCode).toBe(503);
    expect(response.json()).toMatchObject({
      status: "degraded",
      database: "unavailable",
    });
    await app.close();
  });

  it("boots on a real port and answers over HTTP (boot smoke)", async () => {
    const app = buildApp({
      logger: silentLogger(),
      dbPing: async () => true,
    });
    const address = await app.listen({ host: "127.0.0.1", port: 0 });
    try {
      const response = await fetch(`${address}/healthz`);
      expect(response.status).toBe(200);
      const body = (await response.json()) as Record<string, unknown>;
      expect(body).toMatchObject({ status: "ok", database: "ok" });
    } finally {
      await app.close();
    }
  });
});
