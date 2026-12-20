import { createPublicKey, verify as cryptoVerify } from "node:crypto";
import type { ProviderIdentity, ProviderTokenVerifier } from "./auth-service.js";

/**
 * Real Firebase Auth ID-token verification (ADR-005, FEAT-001, NFR-011):
 * RS256 signature against Google's Secure Token JWKS, issuer
 * `https://securetoken.google.com/<FIREBASE_PROJECT_ID>`, audience the
 * project id, and expiry — using only Node's built-in crypto, so no new
 * dependency enters the manifest. Keys are cached by `kid` and the JWKS
 * is refetched when an unknown `kid` appears (key rotation), honouring
 * the response Cache-Control max-age when present. Every failure —
 * malformed token, bad signature, wrong iss/aud, expired, unknown kid,
 * unreachable JWKS — resolves to null, which sign-in renders as the
 * generic 401; no claim or provider payload ever reaches an error.
 */

export const GOOGLE_SECURE_TOKEN_JWKS_URL =
  "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";

const DEFAULT_CACHE_MS = 60 * 60_000;

export interface JwksFetchResponse {
  ok?: boolean;
  json(): Promise<unknown>;
  headers?: { get(name: string): string | null };
}

export type JwksFetch = (url: string) => Promise<JwksFetchResponse>;

export interface FirebaseVerifierOptions {
  projectId: string;
  jwksUrl?: string;
  fetchFn?: JwksFetch;
  now?: () => Date;
}

interface Jwk {
  kty?: unknown;
  kid?: unknown;
  alg?: unknown;
  use?: unknown;
  n?: unknown;
  e?: unknown;
  [key: string]: unknown;
}

function decodeJsonPart(part: string): Record<string, unknown> | null {
  try {
    const parsed: unknown = JSON.parse(
      Buffer.from(part, "base64url").toString("utf8"),
    );
    if (typeof parsed !== "object" || parsed === null || Array.isArray(parsed)) {
      return null;
    }
    return parsed as Record<string, unknown>;
  } catch {
    return null;
  }
}

function nonEmptyString(value: unknown): string | null {
  return typeof value === "string" && value.trim() !== "" ? value : null;
}

export function createFirebaseProviderVerifier(
  options: FirebaseVerifierOptions,
): ProviderTokenVerifier {
  const projectId = options.projectId.trim();
  const jwksUrl = options.jwksUrl ?? GOOGLE_SECURE_TOKEN_JWKS_URL;
  const fetchFn: JwksFetch =
    options.fetchFn ??
    (async (url: string) => (await fetch(url)) as JwksFetchResponse);
  const now = options.now ?? (() => new Date());

  let cachedKeys: Map<string, Jwk> | null = null;
  let cacheExpiresAt = 0;

  async function fetchKeys(): Promise<Map<string, Jwk>> {
    const response = await fetchFn(jwksUrl);
    if (response.ok === false) throw new Error("jwks unavailable");
    const body: unknown = await response.json();
    if (typeof body !== "object" || body === null) throw new Error("jwks malformed");
    const keys = (body as { keys?: unknown }).keys;
    if (!Array.isArray(keys)) throw new Error("jwks malformed");
    const map = new Map<string, Jwk>();
    for (const key of keys as Jwk[]) {
      if (typeof key === "object" && key !== null) {
        const kid = nonEmptyString(key.kid);
        if (kid) map.set(kid, key);
      }
    }
    let ttlMs = DEFAULT_CACHE_MS;
    const cacheControl = response.headers?.get("cache-control") ?? null;
    const maxAge = cacheControl
      ? /max-age=(\d+)/i.exec(cacheControl)?.[1]
      : undefined;
    if (maxAge !== undefined) ttlMs = Number(maxAge) * 1000;
    cachedKeys = map;
    cacheExpiresAt = Date.now() + ttlMs;
    return map;
  }

  async function findKey(kid: string): Promise<Jwk | null> {
    const fresh =
      cachedKeys !== null && Date.now() < cacheExpiresAt ? cachedKeys : null;
    const cached = fresh?.get(kid) ?? null;
    if (cached) return cached;
    // Unknown kid (or expired cache): refetch once for key rotation.
    const keys = await fetchKeys();
    return keys.get(kid) ?? null;
  }

  return {
    async verify({ providerAccessToken }): Promise<ProviderIdentity | null> {
      try {
        if (projectId === "") return null;
        const token = providerAccessToken.trim();
        const parts = token.split(".");
        if (parts.length !== 3) return null;
        const [headerPart, payloadPart, signaturePart] = parts as [
          string,
          string,
          string,
        ];
        const header = decodeJsonPart(headerPart);
        const claims = decodeJsonPart(payloadPart);
        if (!header || !claims) return null;
        if (header["alg"] !== "RS256") return null;
        const kid = nonEmptyString(header["kid"]);
        if (!kid) return null;

        const jwk = await findKey(kid);
        if (isUnusableJwk(jwk)) {
          return null;
        }
        const key = createPublicKey({
          key: {
            kty: "RSA",
            n: jwk["n"] as string,
            e: jwk["e"] as string,
          },
          format: "jwk",
        });
        const signed = Buffer.from(`${headerPart}.${payloadPart}`, "utf8");
        const signature = Buffer.from(signaturePart, "base64url");
        const valid = cryptoVerify("RSA-SHA256", signed, key, signature);
        if (!valid) return null;

        if (claims["iss"] !== `https://securetoken.google.com/${projectId}`) {
          return null;
        }
        if (claims["aud"] !== projectId) return null;
        const exp = claims["exp"];
        if (typeof exp !== "number" || !Number.isFinite(exp)) return null;
        if (exp * 1000 <= now().getTime()) return null;
        const iat = claims["iat"];
        if (iat !== undefined) {
          if (typeof iat !== "number" || !Number.isFinite(iat)) return null;
          // Tokens minted far in the future are not yet valid.
          if (iat * 1000 > now().getTime() + 60_000) return null;
        }
        const sub = nonEmptyString(claims["sub"]);
        const email = nonEmptyString(claims["email"]);
        if (sub === null || email === null) return null;
        const name = nonEmptyString(claims["name"]);
        return {
          externalSubjectId: sub,
          email,
          ...(name ? { displayName: name } : {}),
        };
      } catch {
        return null;
      }
    },
  };
}

function isUnusableJwk(jwk: Jwk | null): jwk is null {
  if (jwk === null) return true;
  if (jwk["kty"] !== "RSA") return true;
  if (typeof jwk["n"] !== "string" || jwk["n"] === "") return true;
  if (typeof jwk["e"] !== "string" || jwk["e"] === "") return true;
  if (jwk["alg"] !== undefined && jwk["alg"] !== "RS256") return true;
  if (jwk["use"] !== undefined && jwk["use"] !== "sig") return true;
  return false;
}
