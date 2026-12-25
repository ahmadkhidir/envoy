import type { ConnectedActionType } from "../../core/repository.js";
import type { EnvSource, OAuthConfig } from "./config.js";
import { readGoogleConfig } from "./config.js";
import {
  ProviderError,
  providerErrorCode,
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
 * Google OAuth + Gmail + Calendar adapter (FEAT-008, architecture.md).
 *
 * Real authorization-code exchange at Google's token endpoint, userinfo
 * lookup for the visible account label, Gmail send, Calendar create/
 * update, token revocation, and Calendar delete for undo. Only the
 * transport fetch boundary is injectable for tests; no fake success
 * path exists in application wiring.
 */

export const GOOGLE_ENDPOINTS = Object.freeze({
  token: "https://oauth2.googleapis.com/token",
  userInfo: "https://openidconnect.googleapis.com/v1/userinfo",
  revoke: "https://oauth2.googleapis.com/revoke",
  gmailSend: "https://gmail.googleapis.com/gmail/v1/users/me/messages/send",
  calendarEvents:
    "https://www.googleapis.com/calendar/v3/calendars/primary/events",
});

function stringField(
  body: Record<string, unknown>,
  key: string,
): string | undefined {
  const value = body[key];
  return typeof value === "string" && value.trim() !== "" ? value : undefined;
}

function decodeJwtPayload(token: string): Record<string, unknown> {
  const parts = token.split(".");
  if (parts.length < 2) return {};
  try {
    const parsed: unknown = JSON.parse(
      Buffer.from(parts[1] as string, "base64url").toString("utf8"),
    );
    return typeof parsed === "object" && parsed !== null && !Array.isArray(parsed)
      ? (parsed as Record<string, unknown>)
      : {};
  } catch {
    return {};
  }
}

function buildRawEmail(parameters: Record<string, unknown>): string {
  const to = parameters["to"];
  const recipient = Array.isArray(to) ? to.join(", ") : String(to ?? "");
  const cc = parameters["cc"];
  const bcc = parameters["bcc"];
  const subject =
    typeof parameters["subject"] === "string"
      ? parameters["subject"].replace(/[\r\n]+/g, " ")
      : "(no subject)";
  const body =
    typeof parameters["body"] === "string" ? parameters["body"] : "";
  const headers = [`To: ${recipient}`];
  if (typeof cc === "string" && cc.trim() !== "") headers.push(`Cc: ${cc}`);
  if (typeof bcc === "string" && bcc.trim() !== "")
    headers.push(`Bcc: ${bcc}`);
  headers.push(`Subject: ${subject}`);
  headers.push('Content-Type: text/plain; charset="UTF-8"');
  return `${headers.join("\r\n")}\r\n\r\n${body}`;
}

async function callGoogle(
  fetchImpl: TransportFetch,
  url: string,
  init: RequestInit,
  idempotencyKey?: string,
): Promise<Response> {
  let response: Response;
  try {
    response = await fetchImpl(url, {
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
      "Google could not be reached. Please try again.",
    );
  }
  return response;
}

async function exchangeCode(
  fetchImpl: TransportFetch,
  config: OAuthConfig,
  authorizationCode: string,
  codeVerifier: string,
  redirectUri: string,
): Promise<TokenExchangeResult> {
  const response = await callGoogle(fetchImpl, GOOGLE_ENDPOINTS.token, {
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
      await providerErrorCode(response);
      throw new ProviderError(
        "rejected",
        "Google did not accept that authorization. Please try connecting again.",
        { statusCode: response.status },
      );
    }
    throw new ProviderError(
      "unavailable",
      "Google could not complete the connection right now.",
      { statusCode: response.status },
    );
  }
  const body = await readJsonBody(response);
  const accessToken = stringField(body, "access_token");
  if (!accessToken) {
    throw new ProviderError(
      "invalid-response",
      "Google returned no usable credential.",
    );
  }
  const expiresIn = body["expires_in"];
  const tokens: ProviderTokens = {
    provider: "google",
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
    ...(stringField(body, "id_token")
      ? { idToken: stringField(body, "id_token") }
      : {}),
  };

  let externalAccountId: string | undefined;
  let label: string | undefined;
  let email: string | undefined;
  let displayName: string | undefined;
  try {
    const userInfoResponse = await callGoogle(
      fetchImpl,
      GOOGLE_ENDPOINTS.userInfo,
      {
        method: "GET",
        headers: { Authorization: `Bearer ${tokens.accessToken}` },
      },
    );
    if (userInfoResponse.ok) {
      const info = await readJsonBody(userInfoResponse);
      externalAccountId = stringField(info, "sub");
      email = stringField(info, "email");
      displayName = stringField(info, "name");
      label = email ?? displayName ?? externalAccountId;
    }
  } catch {
    // Fall through to id_token claims; the token itself is still valid.
  }
  if (!externalAccountId && tokens.idToken) {
    const claims = decodeJwtPayload(tokens.idToken);
    externalAccountId = stringField(claims, "sub");
    email = stringField(claims, "email") ?? email;
    displayName = stringField(claims, "name") ?? displayName;
    label = label ?? email ?? displayName ?? externalAccountId;
  }
  if (!externalAccountId) {
    throw new ProviderError(
      "invalid-response",
      "Google returned no account identity.",
    );
  }
  return {
    tokens,
    identity: {
      externalAccountId,
      label: (label ?? email ?? externalAccountId).slice(0, 200),
      ...(email ? { email } : {}),
      ...(displayName ? { displayName } : {}),
    },
  };
}

async function executeAction(
  fetchImpl: TransportFetch,
  input: ProviderActionInput,
): Promise<ProviderActionResult> {
  const params = input.parameters;
  switch (input.actionType) {
    case "emailSend": {
      const raw = buildRawEmail(params);
      const response = await callGoogle(
        fetchImpl,
        GOOGLE_ENDPOINTS.gmailSend,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${input.accessToken ?? ""}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            raw: Buffer.from(raw, "utf8").toString("base64url"),
          }),
        },
        input.idempotencyKey,
      );
      if (!response.ok) throw actionError("Google Mail", response.status);
      const body = await readJsonBody(response);
      const id = stringField(body, "id");
      const recipient = String(params["to"] ?? "the recipient");
      return {
        summary: `Email sent to ${recipient}.`,
        ...(id ? { providerResourceId: id } : {}),
        undoSupported: false,
      };
    }
    case "calendarCreate": {
      const payload = calendarPayload(params, false);
      const response = await callGoogle(
        fetchImpl,
        GOOGLE_ENDPOINTS.calendarEvents,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${input.accessToken ?? ""}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify(payload),
        },
        input.idempotencyKey,
      );
      if (!response.ok) throw actionError("Google Calendar", response.status);
      const body = await readJsonBody(response);
      const eventId = stringField(body, "id");
      const summary = stringField(payload as Record<string, unknown>, "summary") ?? "Calendar event";
      if (!eventId) {
        throw new ProviderError(
          "invalid-response",
          "Google Calendar returned no event identifier.",
        );
      }
      return {
        summary: `Calendar event created: ${summary}.`,
        providerResourceId: eventId,
        undoMetadata: { eventId, calendarId: "primary", summary },
        undoSupported: true,
      };
    }
    case "calendarUpdate": {
      const eventId = String(params["eventId"] ?? "");
      if (!eventId) {
        throw new ProviderError("rejected", "A calendar event is required.");
      }
      const payload = calendarPayload(params, true);
      const response = await callGoogle(
        fetchImpl,
        `${GOOGLE_ENDPOINTS.calendarEvents}/${encodeURIComponent(eventId)}`,
        {
          method: "PATCH",
          headers: {
            Authorization: `Bearer ${input.accessToken ?? ""}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify(payload),
        },
        input.idempotencyKey,
      );
      if (!response.ok) throw actionError("Google Calendar", response.status);
      const summary = stringField(payload as Record<string, unknown>, "summary");
      return {
        summary: `Calendar event updated${summary ? `: ${summary}` : ""}.`,
        providerResourceId: eventId,
        undoSupported: false,
      };
    }
    default:
      throw new ProviderError(
        "unsupported",
        "Google does not support that action.",
      );
  }
}

function calendarPayload(
  params: Record<string, unknown>,
  partial: boolean,
): Record<string, unknown> {
  const payload: Record<string, unknown> = {};
  const summary = params["summary"] ?? params["title"];
  if (typeof summary === "string" && summary.trim() !== "") {
    payload["summary"] = summary;
  }
  if (typeof params["description"] === "string") {
    payload["description"] = params["description"];
  }
  if (typeof params["location"] === "string") {
    payload["location"] = params["location"];
  }
  if (typeof params["start"] === "string") {
    payload["start"] = {
      dateTime: params["start"],
      ...(typeof params["timeZone"] === "string"
        ? { timeZone: params["timeZone"] }
        : {}),
    };
  }
  if (typeof params["end"] === "string") {
    payload["end"] = {
      dateTime: params["end"],
      ...(typeof params["timeZone"] === "string"
        ? { timeZone: params["timeZone"] }
        : {}),
    };
  }
  if (Array.isArray(params["attendees"])) {
    payload["attendees"] = params["attendees"]
      .filter((value): value is string => typeof value === "string")
      .map((email) => ({ email }));
  }
  if (!partial && payload["summary"] === undefined) payload["summary"] = "Calendar event";
  return payload;
}

function actionError(service: string, status: number): ProviderError {
  if (status === 401 || status === 403) {
    return new ProviderError(
      "auth-revoked",
      "Access to the connected Google account was revoked. Reconnect the account to continue.",
      { statusCode: status },
    );
  }
  if (status >= 400 && status < 500) {
    return new ProviderError(
      "rejected",
      `${service} rejected that action.`,
      { statusCode: status },
    );
  }
  return new ProviderError(
    "unavailable",
    `${service} is unavailable right now.`,
    { statusCode: status },
  );
}

async function undoAction(
  fetchImpl: TransportFetch,
  input: ProviderUndoInput,
): Promise<{ summary: string }> {
  switch (input.actionType) {
    case "calendarCreate": {
      const eventId = String(input.undoMetadata["eventId"] ?? "");
      const calendarId = String(input.undoMetadata["calendarId"] ?? "primary");
      if (!eventId) {
        throw new ProviderError("unsupported", "Undo is unavailable for this action.");
      }
      const response = await callGoogle(
        fetchImpl,
        `https://www.googleapis.com/calendar/v3/calendars/${encodeURIComponent(calendarId)}/events/${encodeURIComponent(eventId)}`,
        {
          method: "DELETE",
          headers: {
            Authorization: `Bearer ${input.accessToken ?? ""}`,
          },
        },
        input.idempotencyKey,
      );
      if (!response.ok && response.status !== 404) {
        throw actionError("Google Calendar", response.status);
      }
      return { summary: "Calendar event undone." };
    }
    default:
      throw new ProviderError("unsupported", "Undo is unavailable for this action.");
  }
}

export interface GoogleProviderOptions {
  config: OAuthConfig;
  fetch?: TransportFetch;
  now?: () => Date;
}

export function createGoogleProvider(
  options: GoogleProviderOptions,
): OAuthProviderAdapter {
  const fetchImpl = resolveTransportFetch(options.fetch);
  return {
    provider: "google",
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
      const token = tokens.refreshToken ?? tokens.accessToken;
      const response = await callGoogle(fetchImpl, GOOGLE_ENDPOINTS.revoke, {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({ token }).toString(),
      });
      if (!response.ok && response.status !== 400) {
        throw new ProviderError(
          "unavailable",
          "Google credential revocation failed.",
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
      return executeAction(fetchImpl, input);
    },
    undoAction(input) {
      return undoAction(fetchImpl, input);
    },
  };
}

export function createGoogleProviderFromEnv(
  env: EnvSource,
  options: { fetch?: TransportFetch } = {},
): OAuthProviderAdapter {
  // Defer config validation to the call so boot stays green while
  // connect fails fast naming the missing variables.
  let config: OAuthConfig | null = null;
  const fetchImpl = resolveTransportFetch(options.fetch);
  return {
    provider: "google",
    async exchangeAuthorizationCode(
      authorizationCode,
      codeVerifier,
      redirectUri,
    ) {
      config ??= readGoogleConfig(env);
      return exchangeCode(
        fetchImpl,
        config,
        authorizationCode,
        codeVerifier,
        redirectUri,
      );
    },
    revoke(tokens) {
      const response = callGoogle(fetchImpl, GOOGLE_ENDPOINTS.revoke, {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({ token: tokens.refreshToken ?? tokens.accessToken }).toString(),
      });
      return response.then((res) => {
        if (!res.ok && res.status !== 400) {
          throw new ProviderError(
            "unavailable",
            "Google credential revocation failed.",
            { statusCode: res.status },
          );
        }
      });
    },
    supportsAction(actionType) {
      return (
        actionType === "emailSend" ||
        actionType === "calendarCreate" ||
        actionType === "calendarUpdate"
      );
    },
    executeAction(input) {
      return executeAction(fetchImpl, input);
    },
    undoAction(input) {
      return undoAction(fetchImpl, input);
    },
  };
}
