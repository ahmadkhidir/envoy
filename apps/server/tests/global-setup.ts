import { createDatabase } from "../src/db/client.js";
import { runMigrations } from "../src/db/migrate.js";

/**
 * Vitest global setup for the relational integration files: applies the
 * Drizzle migrations once before any worker starts. Without this, the
 * integration files each call `runMigrations` in their own `beforeAll`
 * concurrently on a fresh database, racing the same CREATE TABLE/type
 * statements (duplicate pg_type). With migrations already recorded, the
 * per-file `runMigrations` calls are idempotent no-ops.
 */
export default async function setup(): Promise<void> {
  const databaseUrl =
    process.env["TEST_DATABASE_URL"] ?? process.env["DATABASE_URL"];
  if (!databaseUrl) return;
  const database = createDatabase(databaseUrl);
  try {
    await runMigrations(database);
  } finally {
    await database.close();
  }
}
