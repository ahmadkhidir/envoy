import { createHash, randomUUID } from "node:crypto";
import { inArray, or, sql } from "drizzle-orm";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { buildApp } from "../src/server.js";
import { createDatabase, type Database } from "../src/db/client.js";
import { createDrizzleCoreStore } from "../src/db/core-repository.js";
import { runMigrations } from "../src/db/migrate.js";
import {
  accounts,
  actionLogEntries,
  authSessions,
  friendGroupMembers,
  friendGroups,
  friendships,
  personalAgents,
  safetyReports,
} from "../src/db/schema.js";
import { createCoreService } from "../src/modules/core/core-service.js";
import { createTestFirebase } from "./helpers/firebase.js";
import { createLogger } from "../src/shared/logger.js";

/**
 * Phase 1 core integration against PostgreSQL: the Drizzle store, the
 * 0001 auth-session migration, and the HTTP surface end to end.
 * Skipped without DATABASE_URL/TEST_DATABASE_URL so the offline suite
 * stays green (same gate as tests/db/baseline.integration.test.ts).
 * Rows created here carry unique emails and are deleted afterwards.
 */
const databaseUrl =
  process.env["TEST_DATABASE_URL"] ?? process.env["DATABASE_URL"];
const describeIntegration = databaseUrl ? describe : describe.skip;

describeIntegration("core service (Postgres)", () => {
  let database: Database;
  let app: ReturnType<typeof buildApp>;
  const suffix = randomUUID().slice(0, 8);
  const mayaEmail = `it-maya-${suffix}@example.com`;
  const jonasEmail = `it-jonas-${suffix}@example.com`;
  const accountIds: string[] = [];

  let firebase: ReturnType<typeof createTestFirebase>;

  beforeAll(async () => {
    database = createDatabase(databaseUrl as string);
    await runMigrations(database);
    firebase = createTestFirebase();
    const core = createCoreService({
      store: createDrizzleCoreStore(database),
      providerVerifier: firebase.verifier,
      logger: createLogger("silent"),
    });
    app = buildApp({ logger: createLogger("silent"), core });
  });

  afterAll(async () => {
    await app?.close();
    if (database && accountIds.length > 0) {
      const ids = [...new Set(accountIds)];
      const db = database.db;
      await db
        .delete(actionLogEntries)
        .where(inArray(actionLogEntries.accountId, ids));
      await db
        .delete(safetyReports)
        .where(inArray(safetyReports.reporterAccountId, ids));
      await db.delete(authSessions).where(inArray(authSessions.accountId, ids));
      const groups = await db
        .select({ id: friendGroups.id })
        .from(friendGroups)
        .where(inArray(friendGroups.ownerAccountId, ids));
      if (groups.length > 0) {
        await db
          .delete(friendGroupMembers)
          .where(
            inArray(
              friendGroupMembers.friendGroupId,
              groups.map((group) => group.id),
            ),
          );
      }
      await db
        .delete(friendGroups)
        .where(inArray(friendGroups.ownerAccountId, ids));
      await db
        .delete(friendships)
        .where(
          or(
            inArray(friendships.accountAId, ids),
            inArray(friendships.accountBId, ids),
          ),
        );
      await db
        .delete(personalAgents)
        .where(inArray(personalAgents.accountId, ids));
      await db.delete(accounts).where(inArray(accounts.id, ids));
    }
    await database?.close();
  });

  it("sign-in provisions once, stores token hashes, and flows invite to active group to safety report", async () => {
    const signIn = async (email: string) => {
      const response = await app.inject({
        method: "POST",
        url: "/auth/sign-in",
        payload: { email, providerAccessToken: firebase.tokenFor(email) },
      });
      expect(response.statusCode).toBe(200);
      const created = response.json() as {
        accessToken: string;
        account: { id: string };
      };
      accountIds.push(created.account.id);
      return created;
    };

    const maya = await signIn(mayaEmail);
    const jonas = await signIn(jonasEmail);
    const auth = (token: string) => ({ authorization: `Bearer ${token}` });

    // Token at rest is a hash, never the bearer value itself (NFR-015).
    const sessions = await database.db.execute<{ access_token_hash: string }>(
      sql`select access_token_hash from auth_sessions where account_id = ${maya.account.id}`,
    );
    expect(sessions.rows).toHaveLength(1);
    expect(sessions.rows[0]?.access_token_hash).toBe(
      createHash("sha256").update(maya.accessToken).digest("hex"),
    );
    expect(sessions.rows[0]?.access_token_hash).not.toBe(maya.accessToken);

    // Repeat sign-in keeps exactly one personal agent (FEAT-001).
    await signIn(mayaEmail);
    const agents = await database.db.execute<{ count: string }>(
      sql`select count(*)::text as count from personal_agents where account_id = ${maya.account.id}`,
    );
    expect(agents.rows[0]?.count).toBe("1");

    const invited = await app.inject({
      method: "POST",
      url: "/friendships",
      headers: auth(maya.accessToken),
      payload: { email: jonasEmail },
    });
    expect(invited.statusCode).toBe(201);
    const friendship = invited.json() as { id: string };
    expect([...new Set(accountIds)]).toHaveLength(2);

    const accepted = await app.inject({
      method: "POST",
      url: `/friendships/${friendship.id}/consent-response`,
      headers: auth(jonas.accessToken),
      payload: { consentStatus: "consented" },
    });
    expect(accepted.statusCode).toBe(200);
    expect((accepted.json() as { status: string }).status).toBe("active");

    const group = await app.inject({
      method: "POST",
      url: "/friend-groups",
      headers: auth(maya.accessToken),
      payload: { name: "Integration crew", memberAccountIds: [jonas.account.id] },
    });
    expect(group.statusCode).toBe(201);

    const report = await app.inject({
      method: "POST",
      url: "/safety-reports",
      headers: auth(maya.accessToken),
      payload: { reportedAccountId: jonas.account.id },
    });
    expect(report.statusCode).toBe(201);
    expect((report.json() as { reasonCode: string }).reasonCode).toBe("other");

    const audits = await database.db.execute<{ summary: string }>(
      sql`select summary from action_log_entries where account_id = ${maya.account.id}`,
    );
    expect(audits.rows.some((row) => row.summary.startsWith("Safety report"))).toBe(true);
  });
});
