import type { ConnectedActionType } from "../../core/repository.js";
import type { EnvSource, OAuthConfig } from "./config.js";
import { readMicrosoftConfig } from "./config.js";
import {
  ProviderError,
  readJsonBody,
  resolveTransportFetch,
  type OAuthProviderAdapter,
  type ProviderActionInput,
  type ProviderActionResult,
  type ProviderTokens,
  type ProviderUndoInput,
  type TokenExchangeResult,
  type TransportFetch,
} from "./types.js";

/**
 * Microsoft identity + Graph Mail/Calendar adapter (FEAT-008,
 * architecture.md). Real authorization-code exchange against the
 * Microsoft identity platform, Graph /me lookup for the account label,
 * sendMail, calendar events create/update/delete, and best-effort
 * sign-in session revocation on disconnect.
 */

export const MICROSOFT_GRAPH_BASE = "https://graph.microsoft.com/v1.0";

export function microsoftEndpoints(tenantId: string) {
  const authority = `https://login.microsoftonline.com/${encodeURIComponent(tenantId)}`;
  return {
    token: `${authority}/oauth2/v2.0/token`,
    revokeSessions: `${MICROSOFT_GRAPH_BASE}/me/revokeSignInSessions`,
    me: `${MICROSOFT_GRAPH_BASE}/me`,
    sendMail: `${MICROSOFT_GRAPH_BASE}/me/sendMail`,
    events: `${MICROSOFT_GRAPH_BASE}/me/events`,
  };
}

function stringField(
  body: Record<string, unknown>,
  key: string,
): string | undefined {
  const value = body[key];
  return typeof value === "string" && value.trim() !== "" ? value : undefined;
}

async function callGraph(
  fetchImpl: TransportFetch,
  url: string,
  init: RequestInit,
  idempotencyKey?: string,
): Promise<Response> {
  try {
    return await fetchImpl(url, {
      ...init,
      headers: {
        Accept: "application/json",
        ...(init.headers as Record<string, string> | undefined),
        ...(idempotencyKey ? { "Idempotency-Key": idempotencyKey } : {}),
      },
    });
  } catch {
    throw new ProviderError(
      "unavailable",
      "Microsoft could not be reached. Please try again.",
    );
  }
}

async function exchangeCode(
  fetchImpl: TransportFetch,
  config: OAuthConfig,
  authorizationCode: string,
  codeVerifier: string,
  redirectUri: string,
): Promise<TokenExchangeResult> {
  const endpoints = microsoftEndpoints(config.tenantId || "common");
  const response = await callGraph(fetchImpl, endpoints.token, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "authorization_code",
      code: authorizationCode,
      client_id: config.clientId,
      client_secret: config.clientSecret,
      redirect_uri: redirectUri,
      code_verifier: codeVerifier,
    }).toString(),
  });
  if (!response.ok) {
    if (response.status >= 400 && response.status < 500) {
      throw new ProviderError(
        "rejected",
        "Microsoft did not accept that authorization. Please try connecting again.",
        { statusCode: response.status },
      );
    }
    throw new ProviderError(
      "unavailable",
      "Microsoft could not complete the connection right now.",
      { statusCode: response.status },
    );
  }
  const body = await readJsonBody(response);
  const accessToken = stringField(body, "access_token");
  if (!accessToken) {
    throw new ProviderError(
      "invalid-response",
      "Microsoft returned no usable credential.",
    );
  }
  const expiresIn = body["expires_in"];
  const tokens: ProviderTokens = {
    provider: "microsoft",
    accessToken,
    ...(stringField(body, "refresh_token")
      ? { refreshToken: stringField(body, "refresh_token") }
      : {}),
    ...(stringField(body, "token_type")
      ? { tokenType: stringField(body, "token_type") }
      : {}),
    ...(stringField(body, "scope") ? { scope: stringField(body, "scope") } : {}),
    ...(typeof expiresIn === "number" && Number.isFinite(expiresIn)
      ? { expiresAt: new Date(Date.now() + expiresIn * 1000).toISOString() }
      : {}),
  };

  const meResponse = await callGraph(fetchImpl, endpoints.me, {
    method: "GET",
    headers: { Authorization: `Bearer ${accessToken}` },
  });
  if (!meResponse.ok) {
    throw new ProviderError(
      meResponse.status === 401 || meResponse.status === 403
        ? "rejected"
        : "unavailable",
      "Microsoft did not return the connected account details.",
      { statusCode: meResponse.status },
    );
  }
  const me = await readJsonBody(meResponse);
  const externalAccountId = stringField(me, "id");
  const email = stringField(me, "mail") ?? stringField(me, "userPrincipalName");
  const displayName = stringField(me, "displayName");
  const label = displayName ?? email ?? externalAccountId;
  if (!externalAccountId || !label) {
    throw new ProviderError(
      "invalid-response",
      "Microsoft did not return an account identity.",
    );
  }
  return {
    tokens,
    identity: {
      externalAccountId,
      label: label.slice(0, 200),
      ...(email ? { email } : {}),
      ...(displayName ? { displayName } : {}),
    },
  };
}

function graphActionError(status: number): ProviderError {
  if (status === 401 || status === 403) {
    return new ProviderError(
      "auth-revoked",
      "Access to the connected Microsoft account was revoked. Reconnect the account to continue.",
      { statusCode: status },
    );
  }
  if (status >= 400 && status < 500) {
    return new ProviderError(
      "rejected",
      "Microsoft rejected that action.",
      { statusCode: status },
    );
  }
  return new ProviderError(
    "unavailable",
    "Microsoft is unavailable right now.",
    { statusCode: status },
  );
}

function eventPayload(
  params: Record<string, unknown>,
  partial: boolean,
): Record<string, unknown> {
  const payload: Record<string, unknown> = {};
  const subject = params["summary"] ?? params["title"];
  if (typeof subject === "string" && subject.trim() !== "") {
    payload["subject"] = subject;
  } else if (!partial) {
    payload["subject"] = "Calendar event";
  }
  if (typeof params["description"] === "string") {
    payload["body"] = {
      contentType: "Text",
      content: params["description"],
    };
  }
  if (typeof params["location"] === "string") {
    payload["location"] = { displayName: params["location"] };
  }
  if (typeof params["start"] === "string") {
    payload["start"] = {
      dateTime: params["start"],
      timeZone:
        typeof params["timeZone"] === "string" ? params["timeZone"] : "UTC",
    };
  }
  if (typeof params["end"] === "string") {
    payload["end"] = {
      dateTime: params["end"],
      timeZone:
        typeof params["timeZone"] === "string" ? params["timeZone"] : "UTC",
    };
  }
  if (Array.isArray(params["attendees"])) {
    payload["attendees"] = params["attendees"]
      .filter((value): value is string => typeof value === "string")
      .map((address) => ({ emailAddress: { address } }));
  }
  return payload;
}

async function executeAction(
  fetchImpl: TransportFetch,
  config: OAuthConfig,
  input: ProviderActionInput,
): Promise<ProviderActionResult> {
  const endpoints = microsoftEndpoints(config.tenantId || "common");
  const auth = { Authorization: `Bearer ${input.accessToken ?? ""}` };
  const params = input.parameters;
  switch (input.actionType) {
    case "emailSend": {
      const to = params["to"];
      const recipients = (Array.isArray(to) ? to : [to])
        .filter((value): value is string => typeof value === "string" && value.trim() !== "")
        .map((address) => ({ emailAddress: { address } }));
      const cc = params["cc"];
      const ccRecipients =
        typeof cc === "string" && cc.trim() !== ""
          ? [{ emailAddress: { address: cc } }]
          : undefined;
      const response = await callGraph(
        fetchImpl,
        endpoints.sendMail,
        {
          method: "POST",
          headers: { ...auth, "Content-Type": "application/json" },
          body: JSON.stringify({
            message: {
              subject:
                typeof params["subject"] === "string"
                  ? params["subject"]
                  : "(no subject)",
              body: {
                contentType: "Text",
                content: typeof params["body"] === "string" ? params["body"] : "",
              },
              toRecipients: recipients,
              ...(ccRecipients ? { ccRecipients } : {}),
            },
            saveToSentItems: true,
          }),
        },
        input.idempotencyKey,
      );
      if (!response.ok) throw graphActionError(response.status);
      return {
        summary: `Email sent to ${String(to ?? "the recipient")}.`,
        undoSupported: false,
      };
    }
    case "calendarCreate": {
      const payload = eventPayload(params, false);
      const response = await callGraph(
        fetchImpl,
        endpoints.events,
        {
          method: "POST",
          headers: { ...auth, "Content-Type": "application/json" },
          body: JSON.stringify(payload),
        },
        input.idempotencyKey,
      );
      if (!response.ok) throw graphActionError(response.status);
      const body = await readJsonBody(response);
      const eventId = stringField(body, "id");
      if (!eventId) {
        throw new ProviderError(
          "invalid-response",
          "Microsoft Calendar returned no event identifier.",
        );
      }
      return {
        summary: `Calendar event created: ${String(payload["subject"] ?? "Calendar event")}.`,
        providerResourceId: eventId,
        undoMetadata: {
          eventId,
          summary: payload["subject"],
        },
        undoSupported: true,
      };
    }
    case "calendarUpdate": {
      const eventId = String(params["eventId"] ?? "");
      if (!eventId) {
        throw new ProviderError("rejected", "A calendar event is required.");
      }
      const response = await callGraph(
        fetchImpl,
        `${endpoints.events}/${encodeURIComponent(eventId)}`,
        {
          method: "PATCH",
          headers: { ...auth, "Content-Type": "application/json" },
          body: JSON.stringify(eventPayload(params, true)),
        },
        input.idempotencyKey,
      );
      if (!response.ok) throw graphActionError(response.status);
      return {
        summary: "Calendar event updated.",
        providerResourceId: eventId,
        undoSupported: false,
      };
    }
    default:
      throw new ProviderError(
        "unsupported",
        "Microsoft does not support that action.",
      );
  }
}

async function undoAction(
  fetchImpl: TransportFetch,
  config: OAuthConfig,
  input: ProviderUndoInput,
): Promise<{ summary: string }> {
  const endpoints = microsoftEndpoints(config.tenantId || "common");
  if (input.actionType !== "calendarCreate") {
    throw new ProviderError("unsupported", "Undo is unavailable for this action.");
  }
  const eventId = String(input.undoMetadata["eventId"] ?? "");
  if (!eventId) {
    throw new ProviderError("unsupported", "Undo is unavailable for this action.");
  }
  const response = await callGraph(
    fetchImpl,
    `${endpoints.events}/${encodeURIComponent(eventId)}`,
    {
      method: "DELETE",
      headers: { Authorization: `Bearer ${input.accessToken ?? ""}` },
    },
    input.idempotencyKey,
  );
  if (!response.ok && response.status !== 404) {
    throw graphActionError(response.status);
  }
  return { summary: "Calendar event undone." };
}

export interface MicrosoftProviderOptions {
  config: OAuthConfig;
  fetch?: TransportFetch;
}

export function createMicrosoftProvider(
  options: MicrosoftProviderOptions,
): OAuthProviderAdapter {
  const fetchImpl = resolveTransportFetch(options.fetch);
  return {
    provider: "microsoft",
    exchangeAuthorizationCode(authorizationCode, codeVerifier, redirectUri) {
      return exchangeCode(
        fetchImpl,
        options.config,
        authorizationCode,
        codeVerifier,
        redirectUri,
      );
    },
    async revoke(tokens) {
      const endpoints = microsoftEndpoints(options.config.tenantId || "common");
      const response = await callGraph(fetchImpl, endpoints.revokeSessions, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokens.accessToken}` },
      });
      if (!response.ok && response.status !== 404) {
        throw new ProviderError(
          "unavailable",
          "Microsoft credential revocation failed.",
          { statusCode: response.status },
        );
      }
    },
    supportsAction(actionType: ConnectedActionType) {
      return (
        actionType === "emailSend" ||
        actionType === "calendarCreate" ||
        actionType === "calendarUpdate"
      );
    },
    executeAction(input) {
      return executeAction(fetchImpl, options.config, input);
    },
    undoAction(input) {
      return undoAction(fetchImpl, options.config, input);
    },
  };
}

export function createMicrosoftProviderFromEnv(
  env: EnvSource,
  options: { fetch?: TransportFetch } = {},
): OAuthProviderAdapter {
  let config: OAuthConfig | null = null;
  const fetchImpl = resolveTransportFetch(options.fetch);
  return {
    provider: "microsoft",
    async exchangeAuthorizationCode(
      authorizationCode,
      codeVerifier,
      redirectUri,
    ) {
      config ??= readMicrosoftConfig(env);
      return exchangeCode(
        fetchImpl,
        config,
        authorizationCode,
        codeVerifier,
        redirectUri,
      );
    },
    async revoke(tokens) {
      const resolved = config ?? readMicrosoftConfig(env);
      const endpoints = microsoftEndpoints(resolved.tenantId || "common");
      const response = await callGraph(fetchImpl, endpoints.revokeSessions, {
        method: "POST",
        headers: { Authorization: `Bearer ${tokens.accessToken}` },
      });
      if (!response.ok && response.status !== 404) {
        throw new ProviderError(
          "unavailable",
          "Microsoft credential revocation failed.",
          { statusCode: response.status },
        );
      }
    },
    supportsAction(actionType) {
      return (
        actionType === "emailSend" ||
        actionType === "calendarCreate" ||
        actionType === "calendarUpdate"
      );
    },
    async executeAction(input) {
      const resolved = config ?? readMicrosoftConfig(env);
      return executeAction(fetchImpl, resolved, input);
    },
    async undoAction(input) {
      const resolved = config ?? readMicrosoftConfig(env);
      return undoAction(fetchImpl, resolved, input);
    },
  };
}
