import { randomUUID } from "node:crypto";
import { inArray } from "drizzle-orm";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { buildApp } from "../src/server.js";
import { createDatabase, type Database } from "../src/db/client.js";
import { createDrizzleCoreStore } from "../src/db/core-repository.js";
import { runMigrations } from "../src/db/migrate.js";
import {
  accounts,
  actionLogEntries,
  approvalRequests,
  authSessions,
  connectedAccounts,
  connectedActions,
  ownerSessions,
  personalAgents,
  policyRules,
  sessionMessages,
} from "../src/db/schema.js";
import { createCoreService } from "../src/modules/core/core-service.js";
import {
  InMemorySecretsStore,
  type StoredProviderTokens,
} from "../src/modules/tools/secrets-store.js";
import type { TransportFetch } from "../src/modules/tools/providers/types.js";
import { createLogger } from "../src/shared/logger.js";
import { createTestFirebase } from "./helpers/firebase.js";

/**
 * Phase 4 Postgres integration (issue #110, FEAT-008/FEAT-009):
 * connected-account references persist without credential values,
 * connected actions keep one row per idempotency key, disconnect deletes
 * the Secrets Store entry, action log/undo entries append and persist,
 * and mobile projections never expose secretReference or idempotencyKey.
 * Skipped without DATABASE_URL/TEST_DATABASE_URL (same gate as other
 * integration specs).
 */
const databaseUrl =
  process.env["TEST_DATABASE_URL"] ?? process.env["DATABASE_URL"];
const describeIntegration = databaseUrl ? describe : describe.skip;

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

describeIntegration("phase 4 connected actions + action log (Postgres)", () => {
  let database: Database;
  let app: ReturnType<typeof buildApp>;
  let secretsStore: InMemorySecretsStore;
  let firebase: ReturnType<typeof createTestFirebase>;
  const suffix = randomUUID().slice(0, 8);
  const email = `phase4-${suffix}@example.com`;
  const accountIds: string[] = [];
  const fetchCalls: { url: string; method: string; body: string }[] = [];

  const fetchStub: TransportFetch = async (input, init) => {
    const url =
      typeof input === "string"
        ? input
        : input instanceof URL
          ? input.href
          : input.url;
    const method = (init?.method ?? "GET").toUpperCase();
    const body = typeof init?.body === "string" ? init.body : "";
    fetchCalls.push({ url, method, body });
    if (url === "https://oauth2.googleapis.com/token") {
      return json(200, {
        access_token: "pg-google-access",
        refresh_token: "pg-google-refresh",
        expires_in: 3600,
      });
    }
    if (url === "https://openidconnect.googleapis.com/v1/userinfo") {
      return json(200, {
        sub: "pg-google-sub",
        email: "phase4.google@example.com",
        name: "Phase Four",
      });
    }
    if (url === "https://oauth2.googleapis.com/revoke") {
      return json(200, {});
    }
    if (
      url ===
      "https://www.googleapis.com/calendar/v3/calendars/primary/events"
    ) {
      return json(200, { id: `pg-event-${fetchCalls.length}` });
    }
    if (
      url.startsWith(
        "https://www.googleapis.com/calendar/v3/calendars/primary/events/",
      ) &&
      method === "DELETE"
    ) {
      return new Response(null, { status: 204 });
    }
    return json(404, {});
  };

  beforeAll(async () => {
    database = createDatabase(databaseUrl as string);
    await runMigrations(database);
    secretsStore = new InMemorySecretsStore();
    firebase = createTestFirebase();
    let tick = Date.parse("2026-12-25T12:00:00.000Z");
    let sequence = 0;
    const now = () => new Date((tick += 1000));
    const createId = () => `p4pg-${suffix}-${++sequence}`;
    const core = createCoreService({
      store: createDrizzleCoreStore(database),
      providerVerifier: firebase.verifier,
      logger: createLogger("silent"),
      now,
      createId,
      env: {
        GOOGLE_CLIENT_ID: "pg-gid",
        GOOGLE_CLIENT_SECRET: "pg-gsecret",
      },
      providerFetch: fetchStub,
      secretsStore,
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
      const conns = await db
        .select({ id: connectedAccounts.id })
        .from(connectedAccounts)
        .where(inArray(connectedAccounts.accountId, ids));
      if (conns.length > 0) {
        await db
          .delete(connectedActions)
          .where(
            inArray(
              connectedActions.connectedAccountId,
              conns.map((row) => row.id),
            ),
          );
      }
      await db
        .delete(connectedAccounts)
        .where(inArray(connectedAccounts.accountId, ids));
      await db
        .delete(approvalRequests)
        .where(inArray(approvalRequests.accountId, ids));
      await db
        .delete(sessionMessages)
        .where(inArray(sessionMessages.senderAccountId, ids));
      await db
        .delete(ownerSessions)
        .where(inArray(ownerSessions.accountId, ids));
      await db.delete(policyRules).where(inArray(policyRules.accountId, ids));
      await db.delete(authSessions).where(inArray(authSessions.accountId, ids));
      await db
        .delete(personalAgents)
        .where(inArray(personalAgents.accountId, ids));
      await db.delete(accounts).where(inArray(accounts.id, ids));
    }
    await database?.close();
  });

  it("persists connected accounts/actions, keeps secrets out of projections, deletes the secret on disconnect, and appends undo audit entries", async () => {
    const signIn = await app.inject({
      method: "POST",
      url: "/auth/sign-in",
      payload: {
        email,
        providerAccessToken: firebase.tokenFor(email, { name: "Phase Four" }),
      },
    });
    expect(signIn.statusCode).toBe(200);
    const signed = signIn.json() as { accessToken: string; account: { id: string } };
    accountIds.push(signed.account.id);
    const auth = { authorization: `Bearer ${signed.accessToken}` };

    // Connect via real OAuth handoff (transport stub only).
    const connected = await app.inject({
      method: "POST",
      url: "/connected-accounts",
      headers: auth,
      payload: {
        provider: "google",
        authorizationCode: "pg-code",
        codeVerifier: "pg-verifier",
        redirectUri: "com.example.mobile:/oauthredirect",
      },
    });
    expect(connected.statusCode).toBe(201);
    const tokenCall = fetchCalls.find(
      (call) => call.url === "https://oauth2.googleapis.com/token",
    );
    expect(tokenCall?.body).toContain("code_verifier=pg-verifier");
    expect(tokenCall?.body).toContain(
      "redirect_uri=com.example.mobile%3A%2Foauthredirect",
    );
    const accountProjection = connected.json() as Record<string, unknown>;
    expect(accountProjection).not.toHaveProperty("secretReference");
    expect(accountProjection).not.toHaveProperty("externalAccountId");
    const storedAccounts = await database.db
      .select()
      .from(connectedAccounts)
      .where(inArray(connectedAccounts.accountId, [signed.account.id]));
    expect(storedAccounts).toHaveLength(1);
    const storedAccount = storedAccounts[0];
    expect(storedAccount?.secretReference).toBeTruthy();
    expect(JSON.stringify(storedAccount)).not.toContain("pg-google-access");
    expect(JSON.stringify(storedAccount)).not.toContain("pg-google-refresh");
    const storedSecret = await secretsStore.get<StoredProviderTokens>(
      storedAccount?.secretReference as string,
    );
    expect(storedSecret?.accessToken).toBe("pg-google-access");

    const agent = await database.db
      .select()
      .from(personalAgents)
      .where(inArray(personalAgents.accountId, [signed.account.id]));
    const personalAgentId = agent[0]?.id as string;
    const rule = await app.inject({
      method: "POST",
      url: "/policy-rules",
      headers: auth,
      payload: {
        actionCategory: "scheduling",
        scopeType: "allFriends",
        effect: "allow",
      },
    });
    expect(rule.statusCode).toBe(201);
    const sessionResponse = await app.inject({
      method: "POST",
      url: "/owner-sessions",
      headers: auth,
    });
    const ownerSessionId = (sessionResponse.json() as { id: string }).id;

    const actionService = createCoreService({
      store: createDrizzleCoreStore(database),
      providerVerifier: firebase.verifier,
      logger: createLogger("silent"),
      env: { GOOGLE_CLIENT_ID: "pg-gid", GOOGLE_CLIENT_SECRET: "pg-gsecret" },
      providerFetch: fetchStub,
      secretsStore,
      now: () => new Date("2026-12-25T12:10:00.000Z"),
      createId: (() => {
        let n = 0;
        return () => `p4pg-extra-${suffix}-${++n}`;
      })(),
    }).tools;
    const executed = await actionService.executeAction({
      accountId: signed.account.id,
      personalAgentId,
      ownerSessionId,
      actionType: "calendarCreate",
      targetSummary: "Postgres dentist appointment",
      parameters: {
        summary: "Dentist",
        start: "2026-12-26T10:00:00.000Z",
        end: "2026-12-26T11:00:00.000Z",
      },
      actionCategory: "scheduling",
      idempotencyKey: "pg-action-1",
    });
    expect(executed.status).toBe("executed");
    expect(executed.connectedActionId).toBeTruthy();

    // Duplicate idempotency step returns recorded row without another row.
    const duplicate = await actionService.executeAction({
      accountId: signed.account.id,
      personalAgentId,
      ownerSessionId,
      actionType: "calendarCreate",
      targetSummary: "Postgres dentist appointment",
      parameters: {
        summary: "Dentist",
        start: "2026-12-26T10:00:00.000Z",
        end: "2026-12-26T11:00:00.000Z",
      },
      actionCategory: "scheduling",
      idempotencyKey: "pg-action-1",
    });
    expect(duplicate.duplicate).toBe(true);
    const actionRows = await database.db
      .select()
      .from(connectedActions)
      .where(inArray(connectedActions.id, [executed.connectedActionId as string]));
    expect(actionRows).toHaveLength(1);
    expect(actionRows[0]?.status).toBe("executed");

    const listActions = await app.inject({
      method: "GET",
      url: "/connected-actions",
      headers: auth,
    });
    expect(listActions.statusCode).toBe(200);
    const actionProjection = (listActions.json() as Record<string, unknown>[])[0];
    expect(actionProjection).not.toHaveProperty("idempotencyKey");
    expect(actionProjection?.status).toBe("executed");

    const logResponse = await app.inject({
      method: "GET",
      url: "/action-log",
      headers: auth,
    });
    expect(logResponse.statusCode).toBe(200);
    const log = logResponse.json() as Record<string, unknown>[];
    const actionEntry = log.find(
      (entry) => entry.connectedActionId === executed.connectedActionId,
    );
    expect(actionEntry).toMatchObject({
      accountId: signed.account.id,
      actorKind: "personalAgent",
      actorDisplayName: "Phase Four",
      outcome: "completed",
      undoStatus: "available",
    });

    const undoResponse = await app.inject({
      method: "POST",
      url: `/action-log/${actionEntry?.id}/undo`,
      headers: auth,
    });
    expect(undoResponse.statusCode).toBe(200);
    expect(undoResponse.json()).toMatchObject({
      relatedEntryId: actionEntry?.id,
      outcome: "undone",
      undoStatus: "undone",
    });
    expect(undoResponse.json()).not.toHaveProperty("actorDisplayName");
    const logRows = await database.db
      .select()
      .from(actionLogEntries)
      .where(inArray(actionLogEntries.accountId, [signed.account.id]));
    expect(logRows.some((row) => row.relatedEntryId === actionEntry?.id)).toBe(
      true,
    );
    const original = await app.inject({
      method: "GET",
      url: `/action-log/${actionEntry?.id}`,
      headers: auth,
    });
    expect(original.json()).toMatchObject({
      outcome: "completed",
      undoStatus: "available",
      actorDisplayName: "Phase Four",
    });
    const systemEntryId = `phase4-system-${suffix}`;
    await database.db.insert(actionLogEntries).values({
      id: systemEntryId,
      accountId: signed.account.id,
      personalAgentId: null,
      actorKind: "system",
      ownerSessionId: null,
      friendThreadId: null,
      approvalRequestId: null,
      connectedActionId: null,
      summary: "Session refresh token reuse detected; session revoked.",
      outcome: "denied",
      undoStatus: "notApplicable",
      relatedEntryId: null,
      createdAt: new Date("2026-12-25T12:20:00.000Z"),
    });
    const systemList = await app.inject({
      method: "GET",
      url: "/action-log",
      headers: auth,
    });
    expect(systemList.statusCode).toBe(200);
    const systemEntry = (
      systemList.json() as Record<string, unknown>[]
    ).find((entry) => entry["id"] === systemEntryId);
    expect(systemEntry).toBeTruthy();
    expect(systemEntry).not.toHaveProperty("actorDisplayName");
    const systemDetail = await app.inject({
      method: "GET",
      url: `/action-log/${systemEntryId}`,
      headers: auth,
    });
    expect(systemDetail.statusCode).toBe(200);
    expect(systemDetail.json()).not.toHaveProperty("actorDisplayName");
    expect(fetchCalls.some((call) => call.method === "DELETE")).toBe(true);

    // Disconnect deletes the secret immediately and marks the row revoked.
    const disconnected = await app.inject({
      method: "DELETE",
      url: `/connected-accounts/${storedAccount?.id}`,
      headers: auth,
    });
    expect(disconnected.statusCode).toBe(200);
    expect(disconnected.json()).toMatchObject({ status: "revoked" });
    expect(
      await secretsStore.has(storedAccount?.secretReference as string),
    ).toBe(false);
    const afterDisconnect = await database.db
      .select()
      .from(connectedAccounts)
      .where(inArray(connectedAccounts.id, [storedAccount?.id as string]));
    expect(afterDisconnect[0]?.status).toBe("revoked");
    expect(afterDisconnect[0]?.revokedAt).toBeTruthy();
    expect(fetchCalls.some((call) => call.url === "https://oauth2.googleapis.com/revoke")).toBe(
      true,
    );
  });
});
