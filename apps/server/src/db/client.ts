import { drizzle, type NodePgDatabase } from "drizzle-orm/node-postgres";
import { Pool } from "pg";
import * as schema from "./schema.js";

/** Relational Store handle (PostgreSQL via Drizzle). The URL is never logged. */
export interface Database {
  db: NodePgDatabase<typeof schema>;
  pool: Pool;
  ping(): Promise<boolean>;
  close(): Promise<void>;
}

export function createDatabase(databaseUrl: string): Database {
  const pool = new Pool({ connectionString: databaseUrl });
  const db = drizzle(pool, { schema });
  return {
    db,
    pool,
    async ping(): Promise<boolean> {
      try {
        await pool.query("select 1");
        return true;
      } catch {
        return false;
      }
    },
    async close(): Promise<void> {
      await pool.end();
    },
  };
}
