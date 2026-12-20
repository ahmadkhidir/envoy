import { describe, expect, it } from "vitest";
import {
  createTestFirebase,
  createTestSigner,
  tamperToken,
} from "../../../test/helpers/firebase.js";

/**
 * Real Firebase ID-token verification (ADR-005, NFR-011): locally
 * signed RS256 JWTs against a local JWKS fixture. Accept/reject cases
 * cover tampered signature, wrong audience, wrong issuer, expiry,
 * missing email claim, and JWKS refresh on an unknown kid (rotation).
 * Every rejection resolves to null (sign-in renders a generic 401).
 */

const EMAIL = "maya@example.com";

describe("firebase verifier accept/reject (real signatures)", () => {
  it("accepts a valid token and derives subject and email from verified claims", async () => {
    const harness = createTestFirebase();
    const identity = await harness.verifier.verify({
      email: EMAIL,
      providerAccessToken: harness.tokenFor(EMAIL, { sub: "sub-1" }),
    });
    expect(identity).toEqual({
      externalSubjectId: "sub-1",
      email: EMAIL,
    });
  });

  it("rejects a tampered signature", async () => {
    const harness = createTestFirebase();
    const token = tamperToken(harness.tokenFor(EMAIL));
    await expect(
      harness.verifier.verify({ email: EMAIL, providerAccessToken: token }),
    ).resolves.toBeNull();
  });

  it("rejects a wrong audience and a wrong issuer", async () => {
    const harness = createTestFirebase();
    await expect(
      harness.verifier.verify({
        email: EMAIL,
        providerAccessToken: harness.tokenFor(EMAIL, { aud: "other-project" }),
      }),
    ).resolves.toBeNull();
    await expect(
      harness.verifier.verify({
        email: EMAIL,
        providerAccessToken: harness.tokenFor(EMAIL, {
          iss: "https://securetoken.google.com/other-project",
        }),
      }),
    ).resolves.toBeNull();
  });

  it("rejects an expired token", async () => {
    const harness = createTestFirebase();
    const past = Math.floor(Date.now() / 1000) - 3600;
    await expect(
      harness.verifier.verify({
        email: EMAIL,
        providerAccessToken: harness.tokenFor(EMAIL, { exp: past, iat: past - 60 }),
      }),
    ).resolves.toBeNull();
  });

  it("rejects a token without an email claim and a non-JWT value", async () => {
    const harness = createTestFirebase();
    await expect(
      harness.verifier.verify({
        email: EMAIL,
        providerAccessToken: harness.tokenFor(EMAIL, { omitEmail: true }),
      }),
    ).resolves.toBeNull();
    await expect(
      harness.verifier.verify({ email: EMAIL, providerAccessToken: "anything" }),
    ).resolves.toBeNull();
    await expect(
      harness.verifier.verify({ email: EMAIL, providerAccessToken: "a.b.c" }),
    ).resolves.toBeNull();
  });

  it("refetches the JWKS when an unknown kid appears (key rotation) and then accepts", async () => {
    const harness = createTestFirebase();
    const first = harness.tokenFor(EMAIL);
    await expect(
      harness.verifier.verify({ email: EMAIL, providerAccessToken: first }),
    ).resolves.not.toBeNull();
    const callsAfterFirst = harness.fetchCalls.count;

    const rotated = createTestSigner("test-kid-2", harness.projectId);
    harness.jwksKeys.push(rotated.publicJwk);
    const rotatedToken = rotated.mint(EMAIL);
    await expect(
      harness.verifier.verify({ email: EMAIL, providerAccessToken: rotatedToken }),
    ).resolves.toMatchObject({ email: EMAIL });
    expect(harness.fetchCalls.count).toBeGreaterThan(callsAfterFirst);
  });

  it("still rejects an unknown kid after the JWKS refresh", async () => {
    const harness = createTestFirebase();
    const stranger = createTestSigner("stranger-kid", harness.projectId);
    // The stranger's key is never published in the fixture JWKS.
    await expect(
      harness.verifier.verify({
        email: EMAIL,
        providerAccessToken: stranger.mint(EMAIL),
      }),
    ).resolves.toBeNull();
    expect(harness.fetchCalls.count).toBeGreaterThanOrEqual(1);
  });
});
