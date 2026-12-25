import type {
  ConnectedActionType,
  ConnectedProvider,
} from "../../core/repository.js";

/**
 * Tool and Integration Layer provider contracts (FEAT-008, architecture.md).
 *
 * Provider adapters are the only modules that call Google, Microsoft,
 * or Stripe. They take credentials passed by the owning Tools service
 * and return provider outcomes; policy, approval, spend-limit, and
 * audit checks happen in the Tools service before any adapter call.
 * Tests replace the transport boundary (fetch) only.
 */

export type TransportFetch = (
  input: string | URL | Request,
  init?: RequestInit,
) => Promise<Response>;

export interface ProviderTokens {
  provider: ConnectedProvider;
  accessToken: string;
  refreshToken?: string;
  tokenType?: string;
  scope?: string;
  expiresAt?: string;
  idToken?: string;
}

export interface ProviderIdentity {
  externalAccountId: string;
  label: string;
  email?: string;
  displayName?: string;
}

export interface TokenExchangeResult {
  tokens: ProviderTokens;
  identity: ProviderIdentity;
}

export class ProviderError extends Error {
  readonly kind:
    | "config"
    | "auth-revoked"
    | "unsupported"
    | "rejected"
    | "unknown-outcome"
    | "unavailable"
    | "invalid-response";
  readonly statusCode?: number;
  readonly configVariables?: string[];

  constructor(
    kind: ProviderError["kind"],
    message: string,
    options: { statusCode?: number; configVariables?: string[] } = {},
  ) {
    super(message);
    this.name = "ProviderError";
    this.kind = kind;
    this.statusCode = options.statusCode;
    this.configVariables = options.configVariables;
  }
}

export interface ProviderActionInput {
  actionType: ConnectedActionType;
  parameters: Record<string, unknown>;
  idempotencyKey: string;
  connectedActionId: string;
  connectedAccountId: string;
  ownerEmail?: string;
  accessToken?: string;
}

export interface ProviderUndoInput {
  actionType: ConnectedActionType;
  /** Internal provider metadata saved when the action executed. */
  undoMetadata: Record<string, unknown>;
  idempotencyKey: string;
  connectedActionId: string;
  accessToken?: string;
}

export interface ProviderActionResult {
  summary: string;
  /** Provider-issued identifier used for undo or reconciliation. */
  providerResourceId?: string;
  /** Undo metadata is stored server-side only, never in mobile JSON. */
  undoMetadata?: Record<string, unknown>;
  undoSupported: boolean;
  costMinor?: number;
  costCurrency?: string;
}

export interface OAuthProviderAdapter {
  readonly provider: ConnectedProvider;
  /**
   * Exchanges the authorization code server-side. [codeVerifier] and
   * [redirectUri] are transport-only PKCE grant parameters from C-045;
   * adapters never log, store, or return them.
   */
  exchangeAuthorizationCode(
    authorizationCode: string,
    codeVerifier: string,
    redirectUri: string,
  ): Promise<TokenExchangeResult>;
  revoke(tokens: ProviderTokens): Promise<void>;
  executeAction(input: ProviderActionInput): Promise<ProviderActionResult>;
  undoAction(input: ProviderUndoInput): Promise<{ summary: string }>;
  supportsAction(actionType: ConnectedActionType): boolean;
}

export interface PaymentProviderAdapter {
  readonly provider: "stripe";
  executeAction(input: ProviderActionInput): Promise<ProviderActionResult>;
  undoAction(input: ProviderUndoInput): Promise<{ summary: string }>;
  supportsAction(actionType: ConnectedActionType): boolean;
}

export interface ProviderRegistry {
  google?: OAuthProviderAdapter;
  microsoft?: OAuthProviderAdapter;
  stripe?: PaymentProviderAdapter;
}

export function resolveTransportFetch(fetchImpl?: TransportFetch): TransportFetch {
  if (fetchImpl) return fetchImpl;
  // Resolve global fetch at call time so tests can stub the transport
  // boundary without rebuilding providers.
  return (input, init) => globalThis.fetch(input, init);
}

/** Parses a JSON response body, tolerating empty/non-JSON error payloads. */
export async function readJsonBody(response: Response): Promise<Record<string, unknown>> {
  const text = await response.text();
  if (text.trim() === "") return {};
  try {
    const parsed: unknown = JSON.parse(text);
    return typeof parsed === "object" && parsed !== null && !Array.isArray(parsed)
      ? (parsed as Record<string, unknown>)
      : {};
  } catch {
    return {};
  }
}

/** Reads an OAuth error code for provider diagnostics without logging tokens. */
export async function providerErrorCode(response: Response): Promise<string> {
  const body = await readJsonBody(response);
  const raw = body["error"];
  if (typeof raw === "string") return raw;
  if (raw && typeof raw === "object" && !Array.isArray(raw)) {
    const nested = (raw as Record<string, unknown>)["code"];
    if (typeof nested === "string") return nested;
  }
  return `http_${response.status}`;
}
