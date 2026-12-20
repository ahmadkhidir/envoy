import { existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { migrate } from "drizzle-orm/node-postgres/migrator";
import { createDatabase, type Database } from "./client.js";
import {
  loadDotEnv,
  parseEnv,
  requireDatabaseUrl,
} from "../shared/env.js";
import { createLogger } from "../shared/logger.js";

/**
 * Baseline migration harness: applies generated Drizzle migrations from
 * src/db/migrations. Drizzle tracks applied migrations, so rerunning this
 * is a no-op (idempotent). In the built output the build copies the same
 * folder next to this file, so both layouts resolve identically.
 */
export function resolveMigrationsFolder(): string {
  const here = dirname(fileURLToPath(import.meta.url));
  const candidates = [
    join(here, "migrations"),
    join(process.cwd(), "src", "db", "migrations"),
    join(process.cwd(), "apps", "server", "src", "db", "migrations"),
    join(process.cwd(), "dist", "db", "migrations"),
  ];
  for (const candidate of candidates) {
    if (existsSync(join(candidate, "meta", "_journal.json"))) {
      return candidate;
    }
  }
  return candidates[0] as string;
}

export async function runMigrations(database: Database): Promise<void> {
  await migrate(database.db, { migrationsFolder: resolveMigrationsFolder() });
}

const isMain =
  process.argv[1] !== undefined &&
  import.meta.url === pathToFileURL(process.argv[1]).href;

if (isMain) {
  loadDotEnv();
  const logger = createLogger();
  let database: Database | undefined;
  try {
    const env = parseEnv(process.env, { requireDatabaseUrl: true });
    database = createDatabase(requireDatabaseUrl(env));
    logger.info({}, "running database migrations");
    await runMigrations(database);
    logger.info({}, "database migrations complete");
  } catch (error) {
    logger.error({ err: error }, "database migration failed");
    process.exitCode = 1;
  } finally {
    await database?.close();
  }
}
