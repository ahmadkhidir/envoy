#!/usr/bin/env node
// Boot smoke check (issue #8; AGENTS.md Verification): builds the server,
// boots the built entrypoint, requires GET /healthz to answer ok, then
// runs the mobile launch widget test so the app shell boot is proven too.
// Fails loudly (exit 1 with the failing step named) on any error.
//
// CI wiring lands with issue #9 (.github/workflows/ci.yml owns the
// workflow); invoke from the repo root as:
//   node apps/server/test/boot-smoke.mjs
// Requires PostgreSQL reachable at DATABASE_URL, defaulting to the
// docker-compose local database (docker compose up -d first locally).
// BOOT_SMOKE_PORT overrides the ephemeral port chosen for the server.

/* global console, process, setTimeout, clearTimeout, fetch */

import { spawn } from "node:child_process";
import { createServer } from "node:net";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const HEALTH_TIMEOUT_MS = 30_000;
const POLL_INTERVAL_MS = 500;

const here = dirname(fileURLToPath(import.meta.url)); // apps/server/test
const serverDir = join(here, "..");
const repoRoot = join(here, "..", "..", "..");
const mobileDir = join(repoRoot, "apps", "mobile");

function log(step, message) {
  console.log(`boot-smoke[${step}]: ${message}`);
}

function run(command, args, options) {
  return new Promise((resolve, reject) => {
    const child = spawn(command, args, { stdio: "inherit", ...options });
    child.on("error", (error) => {
      reject(new Error(`${command} failed to start: ${error.message}`));
    });
    child.on("close", (code) => {
      if (code === 0) {
        resolve();
      } else {
        reject(new Error(`${command} ${args.join(" ")} exited with code ${code}`));
      }
    });
  });
}

function pickFreePort() {
  return new Promise((resolve, reject) => {
    const probe = createServer();
    probe.once("error", reject);
    probe.listen(0, "127.0.0.1", () => {
      const { port } = probe.address();
      probe.close(() => resolve(port));
    });
  });
}

function stopChild(child) {
  return new Promise((resolve) => {
    if (child.exitCode !== null) {
      resolve();
      return;
    }
    const force = setTimeout(() => child.kill("SIGKILL"), 5_000);
    child.once("close", () => {
      clearTimeout(force);
      resolve();
    });
    child.kill("SIGTERM");
  });
}

async function buildAndBootServer() {
  log("server-build", "pnpm --filter @envoy/server build");
  await run("pnpm", ["--filter", "@envoy/server", "build"], { cwd: repoRoot });

  const port = process.env.BOOT_SMOKE_PORT ?? (await pickFreePort());
  const databaseUrl =
    process.env.DATABASE_URL ??
    "postgresql://envoy:envoy_local@localhost:5432/envoy";
  log("server-boot", `node dist/server.js on 127.0.0.1:${port}`);
  const child = spawn("node", [join(serverDir, "dist", "server.js")], {
    cwd: serverDir,
    env: {
      ...process.env,
      HOST: "127.0.0.1",
      PORT: String(port),
      DATABASE_URL: databaseUrl,
      // Boot now requires a Firebase project id (ADR-005); the smoke
      // check only proves /healthz, so a placeholder name suffices and
      // no token is ever verified here.
      FIREBASE_PROJECT_ID:
        process.env.FIREBASE_PROJECT_ID ?? "envoy-boot-smoke",
    },
    stdio: ["ignore", "pipe", "pipe"],
  });
  let output = "";
  const capture = (chunk) => {
    output = `${output}${chunk}`.slice(-8_192);
  };
  child.stdout.on("data", capture);
  child.stderr.on("data", capture);

  try {
    const healthUrl = `http://127.0.0.1:${port}/healthz`;
    const deadline = Date.now() + HEALTH_TIMEOUT_MS;
    let lastError = "no response yet";
    while (Date.now() < deadline) {
      if (child.exitCode !== null) {
        throw new Error(
          `server exited early with code ${child.exitCode}; output tail:\n${output.trim()}`,
        );
      }
      try {
        const response = await fetch(healthUrl);
        const body = await response.json().catch(() => ({}));
        if (response.ok && body.status === "ok") {
          log("server-boot", `GET /healthz ok (database=${body.database})`);
          return;
        }
        lastError = `GET /healthz returned ${response.status} ${JSON.stringify(body)}`;
      } catch (error) {
        lastError = error instanceof Error ? error.message : String(error);
      }
      await new Promise((resolve) => setTimeout(resolve, POLL_INTERVAL_MS));
    }
    throw new Error(
      `server did not become healthy within ${HEALTH_TIMEOUT_MS}ms: ${lastError}; ` +
        `is PostgreSQL reachable at DATABASE_URL (docker compose up -d)? output tail:\n${output.trim()}`,
    );
  } finally {
    await stopChild(child);
  }
}

async function bootMobileShell() {
  log("mobile-boot", "flutter test test/widget_test.dart (sign-in launch)");
  await run("flutter", ["test", "test/widget_test.dart"], { cwd: mobileDir });
}

async function main() {
  await buildAndBootServer();
  await bootMobileShell();
  log("done", "PASS server build+boot and mobile shell launch");
}

main().catch((error) => {
  console.error(
    `boot-smoke: FAIL ${error instanceof Error ? error.message : String(error)}`,
  );
  process.exit(1);
});
