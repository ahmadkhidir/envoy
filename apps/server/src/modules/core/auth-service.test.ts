import { describe, expect, it } from "vitest";
import { ApiError } from "../../shared/errors.js";
import {
  createMockProviderVerifier,
  createProviderVerifier,
  type ProviderTokenVerifier,
} from "./auth-service.js";
import { createCoreService } from "./core-service.js";
import { InMemoryCoreStore } from "./in-memory-repository.js";

/**
 * Auth lifecycle boundaries that HTTP tests cannot reach cheaply:
 * verifier gating (ADR-001 deferral), token expiry under an injected
 * clock (NFR-017), deactivated provisioning refusal (FEAT-001), and
 * email/subject takeover refusal.
 */

function makeCore(
  verifier: ProviderTokenVerifier,
  clock: { current: Date },
) {
  const store = new InMemoryCoreStore();
  let sequence = 0;
  const core = createCoreService({
    store,
    providerVerifier: verifier,
    logger: { info: () => undefined, error: () => undefined },
    now: () => clock.current,
    createId: () => `id-${++sequence}`,
  });
  return { store, core };
}

const START = new Date("2026-12-20T12:00:00.000Z");

describe("provider verifier gating", () => {
  it("mock verifier derives a stable subject per email", async () => {
    const verifier = createMockProviderVerifier();
    const first = await verifier.verify({
      email: "maya@example.com",
      providerAccessToken: "token-a",
    });
    const second = await verifier.verify({
      email: "maya@example.com",
      providerAccessToken: "token-b",
    });
    expect(first?.externalSubjectId).toBe(second?.externalSubjectId);
    await expect(
      verifier.verify({ email: "maya@example.com", providerAccessToken: " " }),
    ).resolves.toBeNull();
  });

  it("production never accepts the mock, development requires opt-in", async () => {
    const input = { email: "maya@example.com", providerAccessToken: "token" };
    await expect(
      createProviderVerifier({ mockEnabled: true, nodeEnv: "production" }).verify(
        input,
      ),
    ).resolves.toBeNull();
    await expect(
      createProviderVerifier({ mockEnabled: false, nodeEnv: "development" }).verify(
        input,
      ),
    ).resolves.toBeNull();
    await expect(
      createProviderVerifier({ mockEnabled: true, nodeEnv: "development" }).verify(
        input,
      ),
    ).resolves.not.toBeNull();
  });
});

describe("session expiry (NFR-017)", () => {
  it("access tokens expire on their short lifetime", async () => {
    const clock = { current: START };
    const { core } = makeCore(createMockProviderVerifier(), clock);
    const signedIn = await core.auth.signIn({
      email: "maya@example.com",
      providerAccessToken: "token",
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
    const { core } = makeCore(createMockProviderVerifier(), clock);
    const signedIn = await core.auth.signIn({
      email: "maya@example.com",
      providerAccessToken: "token",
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
    const { store, core } = makeCore(createMockProviderVerifier(), clock);
    const signedIn = await core.auth.signIn({
      email: "maya@example.com",
      providerAccessToken: "token",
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

  it("an email held under another subject cannot be taken over", async () => {
    const clock = { current: START };
    const verifier: ProviderTokenVerifier = {
      async verify({ providerAccessToken }) {
        return {
          externalSubjectId:
            providerAccessToken === "one" ? "subject-1" : "subject-2",
        };
      },
    };
    const { store, core } = makeCore(verifier, clock);
    await core.auth.signIn({
      email: "maya@example.com",
      providerAccessToken: "one",
    });

    const failure = await core.auth
      .signIn({ email: "maya@example.com", providerAccessToken: "two" })
      .catch((error: unknown) => error);
    expect(failure).toBeInstanceOf(ApiError);
    expect((failure as ApiError).statusCode).toBe(401);
    expect([...store.accounts.values()]).toHaveLength(1);
    expect([...store.accounts.values()][0]?.externalSubjectId).toBe("subject-1");
  });
});
