import { ProviderError } from "./types.js";

/**
 * Provider configuration read from the single root .env
 * (apps/server/AGENTS.md; .env.example lists every variable).
 * Validation is lazy at the connect/execute boundary so the server
 * still boots for unrelated health and account routes, and a missing
 * configuration fails the attempted provider operation fast naming the
 * exact variables instead of pretending success (FEAT-008, NFR-015).
 */

export type EnvSource = Record<string, string | undefined>;

function envValue(source: EnvSource, ...names: string[]): string | undefined {
  for (const name of names) {
    const raw = source[name]?.trim();
    if (raw) return raw;
  }
  return undefined;
}

export interface OAuthConfig {
  clientId: string;
  clientSecret: string;
  /**
   * Legacy env value kept for operator config compatibility. C-045
   * token exchange uses the request's transport-only redirectUri so
   * it matches the exact URI used for authorization.
   */
  redirectUri: string;
  tenantId: string;
}

export function readGoogleConfig(source: EnvSource): OAuthConfig {
  const clientId = envValue(source, "GOOGLE_CLIENT_ID", "GOOGLE_OAUTH_CLIENT_ID");
  const clientSecret = envValue(
    source,
    "GOOGLE_CLIENT_SECRET",
    "GOOGLE_OAUTH_CLIENT_SECRET",
  );
  const missing: string[] = [];
  if (!clientId) missing.push("GOOGLE_CLIENT_ID");
  if (!clientSecret) missing.push("GOOGLE_CLIENT_SECRET");
  if (missing.length > 0) {
    throw new ProviderError(
      "config",
      `Google connected accounts are not configured: set ${missing.join(", ")}.`,
      { configVariables: missing },
    );
  }
  return {
    clientId: clientId as string,
    clientSecret: clientSecret as string,
    redirectUri:
      envValue(source, "GOOGLE_REDIRECT_URI", "GOOGLE_OAUTH_REDIRECT_URI") ??
      "envoy://oauth/google/callback",
    tenantId: "",
  };
}

export function readMicrosoftConfig(source: EnvSource): OAuthConfig {
  const clientId = envValue(
    source,
    "MICROSOFT_CLIENT_ID",
    "MICROSOFT_OAUTH_CLIENT_ID",
  );
  const clientSecret = envValue(
    source,
    "MICROSOFT_CLIENT_SECRET",
    "MICROSOFT_OAUTH_CLIENT_SECRET",
  );
  const missing: string[] = [];
  if (!clientId) missing.push("MICROSOFT_CLIENT_ID");
  if (!clientSecret) missing.push("MICROSOFT_CLIENT_SECRET");
  if (missing.length > 0) {
    throw new ProviderError(
      "config",
      `Microsoft connected accounts are not configured: set ${missing.join(", ")}.`,
      { configVariables: missing },
    );
  }
  return {
    clientId: clientId as string,
    clientSecret: clientSecret as string,
    redirectUri:
      envValue(
        source,
        "MICROSOFT_REDIRECT_URI",
        "MICROSOFT_OAUTH_REDIRECT_URI",
      ) ?? "envoy://oauth/microsoft/callback",
    tenantId:
      envValue(source, "MICROSOFT_TENANT_ID", "MICROSOFT_OAUTH_TENANT_ID") ??
      "common",
  };
}

export function readStripeSecretKey(source: EnvSource): string {
  const key = envValue(source, "STRIPE_SECRET_KEY");
  if (!key) {
    throw new ProviderError(
      "config",
      "Stripe payments are not configured: set STRIPE_SECRET_KEY.",
      { configVariables: ["STRIPE_SECRET_KEY"] },
    );
  }
  return key;
}

export function readStripePaymentMethodId(source: EnvSource): string | undefined {
  return envValue(source, "STRIPE_PAYMENT_METHOD_ID");
}

/** Test/operator override for Stripe API base (provider-live tests). */
export function readStripeApiBaseUrl(source: EnvSource): string {
  return envValue(source, "STRIPE_API_BASE_URL") ?? "https://api.stripe.com";
}
