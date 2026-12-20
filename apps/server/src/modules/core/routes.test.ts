import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { buildApp } from "../../server.js";
import { createLogger } from "../../shared/logger.js";
import {
  createTestFirebase,
  tamperToken,
  type TestFirebaseHarness,
} from "../../../test/helpers/firebase.js";
import { createCoreService } from "./core-service.js";
import { InMemoryCoreStore } from "./in-memory-repository.js";
import type {
  AccountProjection,
  FriendGroupProjection,
  FriendshipProjection,
  PersonalAgentProjection,
  SafetyReportProjection,
} from "./projections.js";

/**
 * HTTP contract tests for C-001..C-016 and C-052 over the in-memory
 * store with locally signed Firebase tokens (test/helpers/firebase):
 * auth/session lifecycle, owner-scoped account and agent reads,
 * exact-email invitations, per-side consent, block, consenting-only
 * groups, and safety reports with audit entries. No live provider or
 * database is touched.
 */

interface SignInResult {
  accessToken: string;
  refreshToken?: string;
  account: AccountProjection;
}

interface ErrorBody {
  code: string;
  message: string;
}

function body<T>(response: { json(): unknown }): T {
  return response.json() as T;
}

describe("core routes (C-001..C-016, C-052)", () => {
  let store: InMemoryCoreStore;
  let app: ReturnType<typeof buildApp>;
  let telemetry: Record<string, unknown>[];

  let firebase: TestFirebaseHarness;

  async function makeApp(harness: TestFirebaseHarness = createTestFirebase()) {
    firebase = harness;
    store = new InMemoryCoreStore();
    telemetry = [];
    let sequence = 0;
    const core = createCoreService({
      store,
      providerVerifier: harness.verifier,
      logger: {
        info: (object: Record<string, unknown>) => {
          telemetry.push(object);
        },
        error: () => undefined,
      },
      createId: () => `id-${++sequence}`,
    });
    app = buildApp({ logger: createLogger("silent"), core });
  }

  async function signIn(email: string): Promise<SignInResult> {
    const response = await app.inject({
      method: "POST",
      url: "/auth/sign-in",
      payload: { email, providerAccessToken: firebase.tokenFor(email) },
    });
    expect(response.statusCode).toBe(200);
    return body<SignInResult>(response);
  }

  function auth(token: string): Record<string, string> {
    return { authorization: `Bearer ${token}` };
  }

  beforeEach(async () => {
    await makeApp();
  });

  afterEach(async () => {
    await app.close();
  });

  describe("auth and account (C-001..C-007)", () => {
    it("sign-in creates the account and exactly one personal agent", async () => {
      const signedIn = await signIn("maya@example.com");

      expect(signedIn.account.email).toBe("maya@example.com");
      expect(signedIn.accessToken).toBeTruthy();
      expect(signedIn.account).not.toHaveProperty("externalSubjectId");
      expect(signedIn.account).not.toHaveProperty("spendLimitMinor");
      expect(signedIn.account).not.toHaveProperty("spendCurrency");

      const agentResponse = await app.inject({
        method: "GET",
        url: "/me/personal-agent",
        headers: auth(signedIn.accessToken),
      });
      expect(agentResponse.statusCode).toBe(200);
      const agent = body<PersonalAgentProjection>(agentResponse);
      expect(agent.accountId).toBe(signedIn.account.id);
      expect([...store.personalAgents.values()]).toHaveLength(1);

      const provisioned = await app.inject({
        method: "POST",
        url: "/me/personal-agent",
        headers: auth(signedIn.accessToken),
      });
      expect(provisioned.statusCode).toBe(200);
      expect(body<PersonalAgentProjection>(provisioned).id).toBe(agent.id);
      expect([...store.personalAgents.values()]).toHaveLength(1);
    });

    it("provisioning a missing agent returns 201 exactly once", async () => {
      const signedIn = await signIn("maya@example.com");
      // Simulate an account that predates provisioning at sign-in.
      store.personalAgents.clear();
      const created = await app.inject({
        method: "POST",
        url: "/me/personal-agent",
        headers: auth(signedIn.accessToken),
      });
      expect(created.statusCode).toBe(201);
      const again = await app.inject({
        method: "POST",
        url: "/me/personal-agent",
        headers: auth(signedIn.accessToken),
      });
      expect(again.statusCode).toBe(200);
      expect(body<PersonalAgentProjection>(again).id).toBe(
        body<PersonalAgentProjection>(created).id,
      );
      expect([...store.personalAgents.values()]).toHaveLength(1);
    });

    it("repeat sign-in returns the same account and agent", async () => {
      const first = await signIn("maya@example.com");
      const second = await signIn("maya@example.com");
      expect(second.account.id).toBe(first.account.id);
      expect([...store.personalAgents.values()]).toHaveLength(1);
      expect([...store.accounts.values()]).toHaveLength(1);
    });

    it("rejects unauthenticated and bogus bearer calls with the Error shape", async () => {
      const missing = await app.inject({ method: "GET", url: "/me" });
      expect(missing.statusCode).toBe(401);
      expect(Object.keys(body<ErrorBody>(missing)).sort()).toEqual([
        "code",
        "message",
      ]);

      await signIn("maya@example.com");
      const bogus = await app.inject({
        method: "GET",
        url: "/me",
        headers: auth("not-a-real-token"),
      });
      expect(bogus.statusCode).toBe(401);
    });

    it("sign-in with an unvalidatable credential is 401, never a guessed account", async () => {
      const response = await app.inject({
        method: "POST",
        url: "/auth/sign-in",
        payload: {
          email: "maya@example.com",
          providerAccessToken: tamperToken(firebase.tokenFor("maya@example.com")),
        },
      });
      expect(response.statusCode).toBe(401);
      expect([...store.accounts.values()]).toHaveLength(0);

      const badEmail = await app.inject({
        method: "POST",
        url: "/auth/sign-in",
        payload: { email: "not-an-email", providerAccessToken: "x" },
      });
      expect(badEmail.statusCode).toBe(400);
    });

    it("PATCH /me requires the spend pair together and hides unset values", async () => {
      const signedIn = await signIn("maya@example.com");

      const halfPair = await app.inject({
        method: "PATCH",
        url: "/me",
        headers: auth(signedIn.accessToken),
        payload: { spendLimitMinor: 5000 },
      });
      expect(halfPair.statusCode).toBe(400);

      const extra = await app.inject({
        method: "PATCH",
        url: "/me",
        headers: auth(signedIn.accessToken),
        payload: { displayName: "Maya", email: "other@example.com" },
      });
      expect(extra.statusCode).toBe(400);

      const updated = await app.inject({
        method: "PATCH",
        url: "/me",
        headers: auth(signedIn.accessToken),
        payload: {
          displayName: "Maya R",
          spendLimitMinor: 5000,
          spendCurrency: "EUR",
        },
      });
      expect(updated.statusCode).toBe(200);
      const projection = body<AccountProjection>(updated);
      expect(projection.displayName).toBe("Maya R");
      expect(projection.spendLimitMinor).toBe(5000);
      expect(projection.spendCurrency).toBe("EUR");
      expect(projection).not.toHaveProperty("externalSubjectId");
    });

    it("refresh rotation revokes the predecessor and reuse revokes the family", async () => {
      const signedIn = await signIn("maya@example.com");
      const firstRefresh = signedIn.refreshToken as string;

      const refreshed = await app.inject({
        method: "POST",
        url: "/auth/session/refresh",
        payload: { refreshToken: firstRefresh },
      });
      expect(refreshed.statusCode).toBe(200);
      const next = body<SignInResult>(refreshed);
      expect(next.accessToken).not.toBe(signedIn.accessToken);

      const staleAccess = await app.inject({
        method: "GET",
        url: "/me",
        headers: auth(signedIn.accessToken),
      });
      expect(staleAccess.statusCode).toBe(401);

      const reuse = await app.inject({
        method: "POST",
        url: "/auth/session/refresh",
        payload: { refreshToken: firstRefresh },
      });
      expect(reuse.statusCode).toBe(401);

      const familyAccess = await app.inject({
        method: "GET",
        url: "/me",
        headers: auth(next.accessToken),
      });
      expect(familyAccess.statusCode).toBe(401);

      const audits = [...store.actionLogEntries.values()];
      expect(audits.some((row) => row.summary.includes("reuse"))).toBe(true);
    });

    it("sign-out revokes the session family and returns 204", async () => {
      const signedIn = await signIn("maya@example.com");
      const out = await app.inject({
        method: "POST",
        url: "/auth/sign-out",
        headers: auth(signedIn.accessToken),
      });
      expect(out.statusCode).toBe(204);
      expect(out.body).toBe("");

      const me = await app.inject({
        method: "GET",
        url: "/me",
        headers: auth(signedIn.accessToken),
      });
      expect(me.statusCode).toBe(401);

      const refresh = await app.inject({
        method: "POST",
        url: "/auth/session/refresh",
        payload: { refreshToken: signedIn.refreshToken },
      });
      expect(refresh.statusCode).toBe(401);
    });
  });

  describe("friendships (C-008..C-012, FEAT-002)", () => {
    it("invite by exact email records inviter consent and invitee pending", async () => {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");

      const invited = await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "jonas@example.com" },
      });
      expect(invited.statusCode).toBe(201);
      const friendship = body<FriendshipProjection>(invited);
      expect(friendship.accountAId).toBe(maya.account.id);
      expect(friendship.accountBId).toBe(jonas.account.id);
      expect(friendship.accountAConsentStatus).toBe("consented");
      expect(friendship.accountBConsentStatus).toBe("pending");
      expect(friendship.status).toBe("pending");
      expect(friendship).not.toHaveProperty("blockedByAccountId");

      const duplicate = await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "jonas@example.com" },
      });
      expect(duplicate.statusCode).toBe(409);

      const asJonas = await app.inject({
        method: "GET",
        url: `/friendships/${friendship.id}`,
        headers: auth(jonas.accessToken),
      });
      expect(asJonas.statusCode).toBe(200);
    });

    it("C-008..C-012 carry counterpartDisplayName resolved relative to the acting owner (#34)", async () => {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");
      expect(maya.account.displayName).not.toBe(jonas.account.displayName);

      // C-009 invite: inviter sees the invitee's name, never their own.
      const invited = await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "jonas@example.com" },
      });
      const friendship = body<FriendshipProjection>(invited);
      expect(friendship.counterpartDisplayName).toBe(
        jonas.account.displayName,
      );
      expect(friendship.counterpartDisplayName).not.toBe(
        maya.account.displayName,
      );

      // C-008 list resolves per acting owner in both directions.
      const listAsMaya = await app.inject({
        method: "GET",
        url: "/friendships",
        headers: auth(maya.accessToken),
      });
      const asJonasList = await app.inject({
        method: "GET",
        url: "/friendships",
        headers: auth(jonas.accessToken),
      });
      expect(
        body<FriendshipProjection[]>(listAsMaya).map(
          (row) => row.counterpartDisplayName,
        ),
      ).toEqual([jonas.account.displayName]);
      expect(
        body<FriendshipProjection[]>(asJonasList).map(
          (row) => row.counterpartDisplayName,
        ),
      ).toEqual([maya.account.displayName]);

      // C-010 get resolves per acting owner in both directions.
      for (const [token, other] of [
        [maya.accessToken, jonas.account.displayName],
        [jonas.accessToken, maya.account.displayName],
      ] as const) {
        const read = await app.inject({
          method: "GET",
          url: `/friendships/${friendship.id}`,
          headers: auth(token),
        });
        expect(body<FriendshipProjection>(read).counterpartDisplayName).toBe(
          other,
        );
      }

      // C-011 consent: invitee responds and sees the inviter's name.
      const accepted = await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/consent-response`,
        headers: auth(jonas.accessToken),
        payload: { consentStatus: "consented" },
      });
      expect(
        body<FriendshipProjection>(accepted).counterpartDisplayName,
      ).toBe(maya.account.displayName);

      // C-012 block: blocker sees the other's name on both the first
      // block and the idempotent repeat by the other party.
      const blocked = await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/block`,
        headers: auth(maya.accessToken),
      });
      expect(body<FriendshipProjection>(blocked).counterpartDisplayName).toBe(
        jonas.account.displayName,
      );
      const blockedAgain = await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/block`,
        headers: auth(jonas.accessToken),
      });
      expect(
        body<FriendshipProjection>(blockedAgain).counterpartDisplayName,
      ).toBe(maya.account.displayName);
    });

    it("unknown email is 404 with no friendship, self-invite is 400", async () => {
      const maya = await signIn("maya@example.com");

      const unknown = await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "ghost@example.com" },
      });
      expect(unknown.statusCode).toBe(404);
      expect([...store.friendships.values()]).toHaveLength(0);

      const self = await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "maya@example.com" },
      });
      expect(self.statusCode).toBe(400);
    });

    it("consent changes only the acting side; activation and withdrawal derive status", async () => {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");
      const elena = await signIn("elena@example.com");

      const invited = await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "jonas@example.com" },
      });
      const friendship = body<FriendshipProjection>(invited);

      const outsider = await app.inject({
        method: "GET",
        url: `/friendships/${friendship.id}`,
        headers: auth(elena.accessToken),
      });
      expect(outsider.statusCode).toBe(404);

      const pendingValue = await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/consent-response`,
        headers: auth(jonas.accessToken),
        payload: { consentStatus: "pending" },
      });
      expect(pendingValue.statusCode).toBe(400);

      const accepted = await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/consent-response`,
        headers: auth(jonas.accessToken),
        payload: { consentStatus: "consented" },
      });
      expect(accepted.statusCode).toBe(200);
      const active = body<FriendshipProjection>(accepted);
      expect(active.status).toBe("active");
      expect(active.accountAConsentStatus).toBe("consented");
      expect(active.accountBConsentStatus).toBe("consented");

      const withdrawn = await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/consent-response`,
        headers: auth(maya.accessToken),
        payload: { consentStatus: "withdrawn" },
      });
      const afterWithdrawal = body<FriendshipProjection>(withdrawn);
      expect(afterWithdrawal.status).toBe("withdrawn");
      expect(afterWithdrawal.accountAConsentStatus).toBe("withdrawn");
      expect(afterWithdrawal.accountBConsentStatus).toBe("consented");
    });

    it("block records the blocker, is idempotent, and freezes consent", async () => {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");
      const invited = await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "jonas@example.com" },
      });
      const friendship = body<FriendshipProjection>(invited);

      const blocked = await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/block`,
        headers: auth(jonas.accessToken),
      });
      expect(blocked.statusCode).toBe(200);
      const blockedBody = body<FriendshipProjection>(blocked);
      expect(blockedBody.status).toBe("blocked");
      expect(blockedBody.blockedByAccountId).toBe(jonas.account.id);

      const again = await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/block`,
        headers: auth(maya.accessToken),
      });
      expect(body<FriendshipProjection>(again).blockedByAccountId).toBe(
        jonas.account.id,
      );

      const consent = await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/consent-response`,
        headers: auth(maya.accessToken),
        payload: { consentStatus: "consented" },
      });
      expect(consent.statusCode).toBe(409);
    });

    it("emits EVT-001/002/003 with id-only properties", async () => {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");
      const invited = await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "jonas@example.com" },
      });
      const friendship = body<FriendshipProjection>(invited);
      await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/consent-response`,
        headers: auth(jonas.accessToken),
        payload: { consentStatus: "consented" },
      });

      const events = telemetry.map(
        (row) => (row["telemetry"] as Record<string, unknown>) ?? {},
      );
      const names = events.map((event) => event["event_name"]);
      expect(names).toContain("account_created");
      expect(names).toContain("friendship_invited");
      expect(names).toContain("friendship_activated");
      for (const event of events) {
        expect(JSON.stringify(event)).not.toContain("@example.com");
        expect(JSON.stringify(event)).not.toContain("jonas");
      }
    });
  });

  describe("friend groups (C-013..C-016)", () => {
    async function activePair() {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");
      const invited = await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "jonas@example.com" },
      });
      const friendship = body<FriendshipProjection>(invited);
      await app.inject({
        method: "POST",
        url: `/friendships/${friendship.id}/consent-response`,
        headers: auth(jonas.accessToken),
        payload: { consentStatus: "consented" },
      });
      return { maya, jonas };
    }

    it("creates, lists, reads, and replaces members for consenting friends", async () => {
      const { maya, jonas } = await activePair();
      const created = await app.inject({
        method: "POST",
        url: "/friend-groups",
        headers: auth(maya.accessToken),
        payload: { name: "Climbing", memberAccountIds: [jonas.account.id] },
      });
      expect(created.statusCode).toBe(201);
      const group = body<FriendGroupProjection>(created);
      expect(group.ownerAccountId).toBe(maya.account.id);
      expect(group.memberAccountIds).toEqual([jonas.account.id]);

      const listed = await app.inject({
        method: "GET",
        url: "/friend-groups",
        headers: auth(maya.accessToken),
      });
      expect(body<FriendGroupProjection[]>(listed)).toHaveLength(1);

      const updated = await app.inject({
        method: "PATCH",
        url: `/friend-groups/${group.id}`,
        headers: auth(maya.accessToken),
        payload: { name: "Climbing crew", memberAccountIds: [] },
      });
      expect(updated.statusCode).toBe(200);
      const updatedGroup = body<FriendGroupProjection>(updated);
      expect(updatedGroup.name).toBe("Climbing crew");
      expect(updatedGroup.memberAccountIds).toEqual([]);

      const asOther = await app.inject({
        method: "GET",
        url: `/friend-groups/${group.id}`,
        headers: auth(jonas.accessToken),
      });
      expect(asOther.statusCode).toBe(404);
    });

    it("rejects pending, unknown, and self members with 409 and creates nothing", async () => {
      const { maya, jonas } = await activePair();
      const elena = await signIn("elena@example.com");
      await app.inject({
        method: "POST",
        url: "/friendships",
        headers: auth(maya.accessToken),
        payload: { email: "elena@example.com" },
      });

      for (const memberAccountIds of [
        [elena.account.id],
        ["no-such-account"],
        [maya.account.id],
      ]) {
        const response = await app.inject({
          method: "POST",
          url: "/friend-groups",
          headers: auth(maya.accessToken),
          payload: { name: "Bad group", memberAccountIds },
        });
        expect(response.statusCode).toBe(409);
      }
      expect([...store.friendGroups.values()]).toHaveLength(0);
      expect(jonas.account.email).toBe("jonas@example.com");

      const longName = await app.inject({
        method: "POST",
        url: "/friend-groups",
        headers: auth(maya.accessToken),
        payload: { name: "x".repeat(51) },
      });
      expect(longName.statusCode).toBe(400);
    });

    it("member replacement that fails eligibility leaves the group unchanged", async () => {
      const { maya, jonas } = await activePair();
      const created = await app.inject({
        method: "POST",
        url: "/friend-groups",
        headers: auth(maya.accessToken),
        payload: { name: "Crew", memberAccountIds: [jonas.account.id] },
      });
      const group = body<FriendGroupProjection>(created);

      const failed = await app.inject({
        method: "PATCH",
        url: `/friend-groups/${group.id}`,
        headers: auth(maya.accessToken),
        payload: { memberAccountIds: ["no-such-account"] },
      });
      expect(failed.statusCode).toBe(409);

      const read = await app.inject({
        method: "GET",
        url: `/friend-groups/${group.id}`,
        headers: auth(maya.accessToken),
      });
      expect(body<FriendGroupProjection>(read).memberAccountIds).toEqual([
        jonas.account.id,
      ]);
    });
  });

  describe("safety reports (C-052, FEAT-011)", () => {
    it("files without a reason as other and writes a categorical audit entry", async () => {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");
      const auditsBefore = store.actionLogEntries.size;

      const filed = await app.inject({
        method: "POST",
        url: "/safety-reports",
        headers: auth(maya.accessToken),
        payload: {
          reportedAccountId: jonas.account.id,
          descriptionText: "he sent threats at midnight",
        },
      });
      expect(filed.statusCode).toBe(201);
      const report = body<SafetyReportProjection>(filed);
      expect(report.reasonCode).toBe("other");
      expect(report.status).toBe("open");
      expect(report.reporterAccountId).toBe(maya.account.id);

      expect(store.actionLogEntries.size).toBe(auditsBefore + 1);
      const audit = [...store.actionLogEntries.values()].at(-1);
      expect(audit?.actorKind).toBe("owner");
      expect(audit?.summary).toContain("other");
      expect(audit?.summary).not.toContain("threats");
    });

    it("keeps a supplied reason and rejects empty or unknown targets", async () => {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");

      const empty = await app.inject({
        method: "POST",
        url: "/safety-reports",
        headers: auth(maya.accessToken),
        payload: {},
      });
      expect(empty.statusCode).toBe(400);

      const unknown = await app.inject({
        method: "POST",
        url: "/safety-reports",
        headers: auth(maya.accessToken),
        payload: { reportedAccountId: "no-such-account" },
      });
      expect(unknown.statusCode).toBe(404);

      const spam = await app.inject({
        method: "POST",
        url: "/safety-reports",
        headers: auth(maya.accessToken),
        payload: { reportedAccountId: jonas.account.id, reasonCode: "spam" },
      });
      expect(body<SafetyReportProjection>(spam).reasonCode).toBe("spam");
    });

    it("thread and message reports require reporter participation", async () => {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");
      const elena = await signIn("elena@example.com");
      store.seedThread("thread-1", [maya.account.id, jonas.account.id]);
      store.seedThreadMessage("message-1", "thread-1");

      const byParticipant = await app.inject({
        method: "POST",
        url: "/safety-reports",
        headers: auth(maya.accessToken),
        payload: {
          reportedFriendThreadId: "thread-1",
          reportedThreadMessageId: "message-1",
          reasonCode: "harmfulContent",
        },
      });
      expect(byParticipant.statusCode).toBe(201);
      expect(body<SafetyReportProjection>(byParticipant)).toMatchObject({
        reportedFriendThreadId: "thread-1",
        reportedThreadMessageId: "message-1",
      });

      const byOutsider = await app.inject({
        method: "POST",
        url: "/safety-reports",
        headers: auth(elena.accessToken),
        payload: { reportedFriendThreadId: "thread-1" },
      });
      expect(byOutsider.statusCode).toBe(404);
    });

    it("rejects an agent reported under the wrong account", async () => {
      const maya = await signIn("maya@example.com");
      const jonas = await signIn("jonas@example.com");
      const agentResponse = await app.inject({
        method: "GET",
        url: "/me/personal-agent",
        headers: auth(maya.accessToken),
      });
      const herAgent = body<PersonalAgentProjection>(agentResponse);

      const mismatched = await app.inject({
        method: "POST",
        url: "/safety-reports",
        headers: auth(jonas.accessToken),
        payload: {
          reportedAccountId: jonas.account.id,
          reportedPersonalAgentId: herAgent.id,
        },
      });
      expect(mismatched.statusCode).toBe(400);
    });
  });
});
