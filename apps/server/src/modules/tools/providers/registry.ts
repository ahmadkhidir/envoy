import { createGoogleProviderFromEnv } from "./google.js";
import { createMicrosoftProviderFromEnv } from "./microsoft.js";
import { createStripeProviderFromEnv } from "./stripe.js";
import type {
  PaymentProviderAdapter,
  OAuthProviderAdapter,
  ProviderRegistry,
  TransportFetch,
} from "./types.js";

/**
 * Builds the production provider registry from the root .env at call
 * time. Missing client id/secret or Stripe key surfaces as a ProviderError
 * `config` on the attempted connect/action and names the missing
 * variables; unrelated routes keep booting.
 */
export function createProviderRegistryFromEnv(
  env: Record<string, string | undefined> = process.env,
  options: {
    fetch?: TransportFetch;
    google?: OAuthProviderAdapter;
    microsoft?: OAuthProviderAdapter;
    stripe?: PaymentProviderAdapter;
  } = {},
): ProviderRegistry {
  return {
    google:
      options.google ?? createGoogleProviderFromEnv(env, { fetch: options.fetch }),
    microsoft:
      options.microsoft ??
      createMicrosoftProviderFromEnv(env, { fetch: options.fetch }),
    stripe:
      options.stripe ?? createStripeProviderFromEnv(env, { fetch: options.fetch }),
  };
}
