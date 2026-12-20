import { generateKeyPairSync, sign as cryptoSign, type KeyObject } from "node:crypto";
import { createFirebaseProviderVerifier } from "../../src/modules/core/firebase-verifier.js";
import type { ProviderTokenVerifier } from "../../src/modules/core/auth-service.js";

/**
 * Locally signed Firebase ID tokens for tests (ADR-005): a real RSA
 * keypair signs real RS256 JWTs, and the verifier under test checks
 * them against a local JWKS fixture served through its fetch seam —
 * genuine signature verification with test keys only, no mock
 * acceptance path. Tokens are cacheable per harness instance.
 */

export interface TestTokenOverrides {
  sub?: string;
  email?: string;
  iss?: string;
  aud?: string;
  exp?: number;
  iat?: number;
  name?: string;
  kid?: string;
  omitEmail?: boolean;
}

export interface TestSigner {
  kid: string;
  publicJwk: Record<string, unknown>;
  mint(email: string, overrides?: TestTokenOverrides): string;
}

function b64url(input: string | Buffer): string {
  return Buffer.from(input).toString("base64url");
}

export function createTestSigner(
  kid: string,
  projectId: string,
): TestSigner {
  const { publicKey, privateKey } = generateKeyPairSync("rsa", {
    modulusLength: 2048,
  });
  const exported = publicKey.export({ format: "jwk" }) as Record<
    string,
    unknown
  >;
  const publicJwk: Record<string, unknown> = {
    ...exported,
    kid,
    alg: "RS256",
    use: "sig",
  };

  function mint(email: string, overrides: TestTokenOverrides = {}): string {
    const nowSeconds = Math.floor(Date.now() / 1000);
    const header = { alg: "RS256", typ: "JWT", kid: overrides.kid ?? kid };
    const claims: Record<string, unknown> = {
      iss: overrides.iss ?? `https://securetoken.google.com/${projectId}`,
      aud: overrides.aud ?? projectId,
      sub: overrides.sub ?? `firebase-${email}`,
      ...(overrides.omitEmail ? {} : { email: overrides.email ?? email }),
      ...(overrides.name !== undefined ? { name: overrides.name } : {}),
      iat: overrides.iat ?? nowSeconds - 30,
      exp: overrides.exp ?? nowSeconds + 3600,
    };
    const head = b64url(JSON.stringify(header));
    const payload = b64url(JSON.stringify(claims));
    const signature = cryptoSign(
      "RSA-SHA256",
      Buffer.from(`${head}.${payload}`, "utf8"),
      privateKey as KeyObject,
    );
    return `${head}.${payload}.${b64url(signature)}`;
  }

  return { kid, publicJwk, mint };
}

/** Flips one signature character so verification must reject the token. */
export function tamperToken(token: string): string {
  const parts = token.split(".");
  const sig = parts[2] ?? "";
  const flipped = (sig[0] === "A" ? "B" : "A") + sig.slice(1);
  return `${parts[0]}.${parts[1]}.${flipped}`;
}

export interface TestFirebaseHarness {
  projectId: string;
  kid: string;
  signer: TestSigner;
  verifier: ProviderTokenVerifier;
  /** Mutable JWKS contents served by the fixture fetch (key rotation). */
  jwksKeys: Record<string, unknown>[];
  fetchCalls: { count: number };
  tokenFor(email: string, overrides?: TestTokenOverrides): string;
}

export function createTestFirebase(options?: {
  projectId?: string;
  kid?: string;
}): TestFirebaseHarness {
  const projectId = options?.projectId ?? "test-project";
  const kid = options?.kid ?? "test-kid-1";
  const signer = createTestSigner(kid, projectId);
  const harness: TestFirebaseHarness = {
    projectId,
    kid,
    signer,
    verifier: undefined as unknown as ProviderTokenVerifier,
    jwksKeys: [signer.publicJwk],
    fetchCalls: { count: 0 },
    tokenFor: (email, overrides) => signer.mint(email, overrides),
  };
  harness.verifier = createFirebaseProviderVerifier({
    projectId,
    fetchFn: async () => {
      harness.fetchCalls.count += 1;
      return {
        ok: true,
        json: async () => ({ keys: harness.jwksKeys }),
        headers: { get: () => null },
      };
    },
  });
  return harness;
}
