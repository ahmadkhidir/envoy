import { defineConfig } from "drizzle-kit";

/**
 * Generation is offline and needs no live database or credentials.
 * Migrations themselves are applied by src/db/migrate.ts, which reads
 * DATABASE_URL from the environment.
 */
export default defineConfig({
  schema: "./src/db/schema.ts",
  out: "./src/db/migrations",
  dialect: "postgresql",
  ...(process.env.DATABASE_URL
    ? { dbCredentials: { url: process.env.DATABASE_URL } }
    : {}),
});
