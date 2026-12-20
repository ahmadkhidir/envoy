import { describe, expect, it } from "vitest";
import { ApiError } from "../../shared/errors.js";
import { createTestFirebase } from "../../../test/helpers/firebase.js";
import { createCoreService } from "./core-service.js";
import { InMemoryCoreStore } from "./in-memory-repository.js";

/**
 * Auth lifecycle boundaries with real locally signed Firebase tokens
 * (ADR-005): the verified email claim must match the submitted email,
 * token expiry under an injected clock (NFR-017), deactivated
 * provisioning refusal (FEAT-001), and email/subject takeover refusal.
 * Verifier accept/reject crypto cases live in firebase-verifier.test.
 */

const START = new Date("2026-12-20T12:00:00.000Z");

function makeCore(clock: { current: Date }) {
  const firebase = createTestFirebase();
  const store = new InMemoryCoreStore();
  let sequence = 0;
  const core = createCoreService({
    store,
    providerVerifier: firebase.verifier,
    logger: { info: () => undefined, error: () => undefined },
    now: () => clock.current,
    createId: () => `id-${++sequence}`,
  });
  return { store, core, firebase };
}

describe("firebase email binding (ADR-005)", () => {
  it("a verified email claim that mismatches the submitted email is rejected", async () => {
    const clock = { current: START };
    const { store, core, firebase } = makeCore(clock);
    const failure = await core.auth
      .signIn({
        email: "maya@example.com",
        providerAccessToken: firebase.tokenFor("other@example.com"),
      })
      .catch((error: unknown) => error);
    expect(failure).toBeInstanceOf(ApiError);
    expect((failure as ApiError).statusCode).toBe(401);
    expect([...store.accounts.values()]).toHaveLength(0);
  });

  it("the account keys off the verified sub, so repeat sign-in is the same account", async () => {
    const clock = { current: START };
    const { store, core, firebase } = makeCore(clock);
    const first = await core.auth.signIn({
      email: "Maya@Example.com",
      providerAccessToken: firebase.tokenFor("maya@example.com", {
        sub: "firebase-subject-1",
      }),
    });
    const second = await core.auth.signIn({
      email: "maya@example.com",
      providerAccessToken: firebase.tokenFor("maya@example.com", {
        sub: "firebase-subject-1",
      }),
    });
    expect(second.account.id).toBe(first.account.id);
    expect([...store.accounts.values()]).toHaveLength(1);
    expect([...store.accounts.values()][0]?.externalSubjectId).toBe(
      "firebase-subject-1",
    );
  });

  it("an email held under another subject cannot be taken over", async () => {
    const clock = { current: START };
    const { store, core, firebase } = makeCore(clock);
    await core.auth.signIn({
      email: "maya@example.com",
      providerAccessToken: firebase.tokenFor("maya@example.com", {
        sub: "subject-1",
      }),
    });
    const failure = await core.auth
      .signIn({
        email: "maya@example.com",
        providerAccessToken: firebase.tokenFor("maya@example.com", {
          sub: "subject-2",
        }),
      })
      .catch((error: unknown) => error);
    expect(failure).toBeInstanceOf(ApiError);
    expect((failure as ApiError).statusCode).toBe(401);
    expect([...store.accounts.values()]).toHaveLength(1);
    expect([...store.accounts.values()][0]?.externalSubjectId).toBe("subject-1");
  });
});

describe("session expiry (NFR-017)", () => {
  it("access tokens expire on their short lifetime", async () => {
    const clock = { current: START };
    // Envoy session clocks use the injected now(); Firebase exp claims
    // use wall-clock seconds from the fixture, far in the fixture's
    // present relative to START-independent sign-in — sign-in happens
    // at START, then the injected clock advances past the TTL.
    const { core, firebase } = makeCore(clock);
    const signedIn = await core.auth.signIn({
      email: "maya@example.com",
      providerAccessToken: firebase.tokenFor("maya@example.com"),
    });

    await expect(
      core.auth.authenticate(`Bearer ${signedIn.accessToken}`),
    ).resolves.toMatchObject({ account: { email: "maya@example.com" } });

    clock.current = new Date(START.getTime() + 16 * 60_000);
    await expect(
      core.auth.authenticate(`Bearer ${signedIn.accessToken}`),
    ).rejects.toMatchObject({ statusCode: 401 });
  });

  it("refresh tokens expire after the 30-day idle window", async () => {
    const clock = { current: START };
    const { core, firebase } = makeCore(clock);
    const signedIn = await core.auth.signIn({
      email: "maya@example.com",
      providerAccessToken: firebase.tokenFor("maya@example.com"),
    });

    clock.current = new Date(START.getTime() + 31 * 24 * 60 * 60_000);
    await expect(
      core.auth.refresh({ refreshToken: signedIn.refreshToken as string }),
    ).rejects.toMatchObject({ statusCode: 401 });
  });
});

describe("account state boundaries", () => {
  it("deactivated accounts are refused provisioning with 403", async () => {
    const clock = { current: START };
    const { store, core, firebase } = makeCore(clock);
    const signedIn = await core.auth.signIn({
      email: "maya@example.com",
      providerAccessToken: firebase.tokenFor("maya@example.com"),
    });
    const actor = await core.auth.authenticate(
      `Bearer ${signedIn.accessToken}`,
    );
    const stored = store.accounts.get(actor.account.id);
    expect(stored).toBeDefined();
    if (stored) stored.status = "deactivated";

    await expect(core.accounts.provisionPersonalAgent(actor)).rejects.toMatchObject(
      { statusCode: 403 },
    );
  });
});
