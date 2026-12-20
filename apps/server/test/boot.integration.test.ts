import { describe, expect, it } from "vitest";
import { buildApp } from "../src/server.js";
import { createLogger } from "../src/shared/logger.js";

/**
 * Harness integration skeleton (issue #8; NFR-008 health records): the
 * app boots on a real port and answers /healthz over HTTP, so a boot
 * regression fails the offline unit suite before the boot-smoke script
 * or the Phase 0 gate ever runs. Provider doubles only — no live calls,
 * no database (the ping seam stands in for the Relational Store).
 */
describe("server boot over HTTP (integration skeleton)", () => {
  function bootApp(dbPing: () => Promise<boolean>) {
    return buildApp({ logger: createLogger("silent"), dbPing });
  }

  it("answers 200 ok when the store ping succeeds", async () => {
    const app = bootApp(async () => true);
    const address = await app.listen({ host: "127.0.0.1", port: 0 });
    try {
      const response = await fetch(`${address}/healthz`);
      expect(response.status).toBe(200);
      await expect(response.json()).resolves.toMatchObject({
        status: "ok",
        service: "envoy-server",
        database: "ok",
      });
    } finally {
      await app.close();
    }
  });

  it("answers 503 degraded over HTTP when the store ping fails", async () => {
    const app = bootApp(async () => false);
    const address = await app.listen({ host: "127.0.0.1", port: 0 });
    try {
      const response = await fetch(`${address}/healthz`);
      expect(response.status).toBe(503);
      await expect(response.json()).resolves.toMatchObject({
        status: "degraded",
        database: "unavailable",
      });
    } finally {
      await app.close();
    }
  });
});
