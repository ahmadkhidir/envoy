import { describe, expect, it } from "vitest";
import { createGoogleProviderFromEnv } from "../src/modules/tools/providers/google.js";
import { createMicrosoftProviderFromEnv } from "../src/modules/tools/providers/microsoft.js";
import { readStripeSecretKey } from "../src/modules/tools/providers/config.js";

/**
 * Provider-live integration checks (FEAT-008). Explicitly gated behind
 * PROVIDER_LIVE_TESTS=true so the offline suite never reaches a live
 * provider; requires provider credentials in the root environment.
 * A dummy authorization code must be rejected by the real token
 * endpoint — the live tests verify real transport, never fake success.
 */
const liveEnabled = process.env["PROVIDER_LIVE_TESTS"]?.trim() === "true";
const describeLive = liveEnabled ? describe : describe.skip;

describeLive("provider-live connected account handoff (explicit env flag)", () => {
  it("Google token endpoint rejects a dummy authorization code with a ProviderError", async () => {
    const provider = createGoogleProviderFromEnv(process.env);
    await expect(
      provider.exchangeAuthorizationCode(
        "envoy-live-smoke-invalid-code",
        "envoy-live-smoke-verifier",
        process.env["ENVOY_OAUTH_REDIRECT_URI"] ??
          "com.example.mobile:/oauthredirect",
      ),
    ).rejects.toMatchObject({ name: "ProviderError", kind: "rejected" });
  });

  it("Microsoft token endpoint rejects a dummy authorization code with a ProviderError", async () => {
    const provider = createMicrosoftProviderFromEnv(process.env);
    await expect(
      provider.exchangeAuthorizationCode(
        "envoy-live-smoke-invalid-code",
        "envoy-live-smoke-verifier",
        process.env["ENVOY_OAUTH_REDIRECT_URI"] ??
          "com.example.mobile:/oauthredirect",
      ),
    ).rejects.toMatchObject({ name: "ProviderError", kind: "rejected" });
  });

  it("Stripe configuration is present and fails fast naming STRIPE_SECRET_KEY when missing", () => {
    if (process.env["STRIPE_SECRET_KEY"]?.trim()) {
      expect(readStripeSecretKey(process.env)).toBeTruthy();
    } else {
      expect(() => readStripeSecretKey(process.env)).toThrow(
        /STRIPE_SECRET_KEY/,
      );
    }
  });
});
