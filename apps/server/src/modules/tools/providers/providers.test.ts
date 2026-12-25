import { describe, expect, it } from "vitest";
import {
  createGoogleProvider,
  GOOGLE_ENDPOINTS,
} from "./google.js";
import {
  createMicrosoftProvider,
  microsoftEndpoints,
} from "./microsoft.js";
import {
  createStripeProvider,
  createStripeProviderFromEnv,
} from "./stripe.js";
import { ProviderError } from "./types.js";

interface Call {
  url: string;
  method: string;
  headers: Headers;
  body: string;
}

function stubFetch(responses: Array<Response | (() => Promise<Response>)>) {
  const calls: Call[] = [];
  return {
    calls,
    fetch: async (input: string | URL | Request, init?: RequestInit) => {
      const url =
        typeof input === "string"
          ? input
          : input instanceof URL
            ? input.href
            : input.url;
      calls.push({
        url,
        method: (init?.method ?? "GET").toUpperCase(),
        headers: new Headers(init?.headers),
        body: typeof init?.body === "string" ? init.body : "",
      });
      const next = responses.shift();
      if (!next) throw new Error(`unexpected fetch ${url}`);
      return typeof next === "function" ? next() : next;
    },
  };
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

const googleConfig = {
  clientId: "gid",
  clientSecret: "gsecret",
  redirectUri: "http://localhost/google",
  tenantId: "",
};
const microsoftConfig = {
  clientId: "mid",
  clientSecret: "msecret",
  redirectUri: "http://localhost/microsoft",
  tenantId: "common",
};

describe("real provider adapters (FEAT-008)", () => {
  it("Google exchanges the authorization code, reads identity, sends email, creates and deletes a calendar event", async () => {
    const stub = stubFetch([
      json(200, {
        access_token: "ga-token",
        refresh_token: "gr-token",
        expires_in: 3600,
      }),
      json(200, { sub: "g-sub", email: "elena@example.com", name: "Elena" }),
      json(200, { id: "msg-1" }),
      json(200, { id: "evt-1" }),
      new Response(null, { status: 204 }),
      json(200, {}),
      // Second code exchange for an invalid-code failure test.
      json(400, { error: "invalid_grant" }),
    ]);
    const provider = createGoogleProvider({
      config: googleConfig,
      fetch: stub.fetch,
    });
    const exchanged = await provider.exchangeAuthorizationCode(
      "code-123",
      "google-verifier-123",
      "com.example.mobile:/oauthredirect",
    );
    expect(exchanged.identity).toMatchObject({
      externalAccountId: "g-sub",
      label: "elena@example.com",
    });
    expect(exchanged.tokens.accessToken).toBe("ga-token");
    expect(exchanged.tokens.refreshToken).toBe("gr-token");
    const tokenCall = stub.calls[0];
    expect(tokenCall?.url).toBe(GOOGLE_ENDPOINTS.token);
    expect(tokenCall?.body).toContain("grant_type=authorization_code");
    expect(tokenCall?.body).toContain("code=code-123");
    expect(tokenCall?.body).toContain("client_id=gid");
    expect(tokenCall?.body).toContain("client_secret=gsecret");
    expect(tokenCall?.body).toContain("code_verifier=google-verifier-123");
    expect(tokenCall?.body).toContain(
      "redirect_uri=com.example.mobile%3A%2Foauthredirect",
    );
    expect(tokenCall?.body).not.toContain("localhost");
    expect(stub.calls[1]?.headers.get("authorization")).toBe("Bearer ga-token");

    const email = await provider.executeAction({
      actionType: "emailSend",
      parameters: { to: "sam@example.com", subject: "Hi", body: "Saturday?" },
      idempotencyKey: "k-email",
      connectedActionId: "ca-1",
      connectedAccountId: "conn-1",
      accessToken: "ga-token",
    });
    expect(email.undoSupported).toBe(false);
    const gmailCall = stub.calls[2];
    expect(gmailCall?.url).toBe(GOOGLE_ENDPOINTS.gmailSend);
    expect(gmailCall?.headers.get("idempotency-key")).toBe("k-email");
    const rawPayload = JSON.parse(gmailCall?.body ?? "{}") as { raw: string };
    expect(
      Buffer.from(rawPayload.raw, "base64url").toString("utf8"),
    ).toContain("To: sam@example.com");

    const created = await provider.executeAction({
      actionType: "calendarCreate",
      parameters: {
        summary: "Dinner",
        start: "2026-12-26T19:00:00.000Z",
        end: "2026-12-26T20:00:00.000Z",
        attendees: ["sam@example.com"],
      },
      idempotencyKey: "k-cal",
      connectedActionId: "ca-2",
      connectedAccountId: "conn-1",
      accessToken: "ga-token",
    });
    expect(created.undoSupported).toBe(true);
    expect(created.providerResourceId).toBe("evt-1");
    expect(created.undoMetadata).toMatchObject({ eventId: "evt-1" });

    await provider.undoAction({
      actionType: "calendarCreate",
      undoMetadata: created.undoMetadata ?? {},
      idempotencyKey: "undo-1",
      connectedActionId: "ca-2",
      accessToken: "ga-token",
    });
    expect(stub.calls[4]?.method).toBe("DELETE");
    expect(stub.calls[4]?.url).toBe(
      `${GOOGLE_ENDPOINTS.calendarEvents}/evt-1`,
    );

    await provider.revoke(exchanged.tokens);
    expect(stub.calls[5]?.url).toBe(GOOGLE_ENDPOINTS.revoke);
    expect(stub.calls[5]?.body).toContain("token=gr-token");

    await expect(
      provider.exchangeAuthorizationCode(
        "bad-code",
        "google-verifier-123",
        "com.example.mobile:/oauthredirect",
      ),
    ).rejects.toMatchObject({
      name: "ProviderError",
      kind: "rejected",
      statusCode: 400,
    });
  });

  it("Microsoft exchanges the code with tenant, uses Graph me/sendMail/events/revoke", async () => {
    const endpoints = microsoftEndpoints("common");
    const stub = stubFetch([
      json(200, { access_token: "ma-token", refresh_token: "mr-token", expires_in: 3600 }),
      json(200, {
        id: "ms-id",
        displayName: "Elena Microsoft",
        mail: "elena@outlook.com",
      }),
      new Response(null, { status: 202 }),
      json(200, { id: "ms-event-1" }),
      new Response(null, { status: 204 }),
      json(200, { value: true }),
    ]);
    const provider = createMicrosoftProvider({
      config: microsoftConfig,
      fetch: stub.fetch,
    });
    const exchanged = await provider.exchangeAuthorizationCode(
      "ms-code",
      "microsoft-verifier-456",
      "com.example.mobile:/oauthredirect",
    );
    expect(exchanged.identity).toMatchObject({
      externalAccountId: "ms-id",
      label: "Elena Microsoft",
    });
    const tokenCall = stub.calls[0];
    expect(tokenCall?.url).toBe(endpoints.token);
    expect(tokenCall?.body).toContain("grant_type=authorization_code");
    expect(tokenCall?.body).toContain("code=ms-code");
    expect(tokenCall?.body).toContain("client_id=mid");
    expect(tokenCall?.body).toContain("client_secret=msecret");
    expect(tokenCall?.body).toContain("code_verifier=microsoft-verifier-456");
    expect(tokenCall?.body).toContain(
      "redirect_uri=com.example.mobile%3A%2Foauthredirect",
    );
    expect(tokenCall?.body).not.toContain("localhost");
    expect(stub.calls[1]?.url).toBe(endpoints.me);

    const sent = await provider.executeAction({
      actionType: "emailSend",
      parameters: {
        to: "sam@example.com",
        subject: "Plan",
        body: "See you there",
      },
      idempotencyKey: "ms-mail-1",
      connectedActionId: "ca-ms-1",
      connectedAccountId: "conn-ms",
      accessToken: "ma-token",
    });
    expect(sent.summary).toContain("sam@example.com");
    const sendCall = stub.calls[2];
    expect(sendCall?.url).toBe(endpoints.sendMail);
    expect(sendCall?.headers.get("authorization")).toBe("Bearer ma-token");
    const sendBody = JSON.parse(sendCall?.body ?? "{}") as {
      message: { toRecipients: { emailAddress: { address: string } }[] };
    };
    expect(sendBody.message.toRecipients[0]?.emailAddress.address).toBe(
      "sam@example.com",
    );

    const created = await provider.executeAction({
      actionType: "calendarCreate",
      parameters: {
        summary: "Sync",
        start: "2026-12-26T10:00:00Z",
        end: "2026-12-26T11:00:00Z",
      },
      idempotencyKey: "ms-cal-1",
      connectedActionId: "ca-ms-2",
      connectedAccountId: "conn-ms",
      accessToken: "ma-token",
    });
    expect(created.providerResourceId).toBe("ms-event-1");
    await provider.undoAction({
      actionType: "calendarCreate",
      undoMetadata: created.undoMetadata ?? {},
      idempotencyKey: "undo-ms",
      connectedActionId: "ca-ms-2",
      accessToken: "ma-token",
    });
    expect(stub.calls[4]?.method).toBe("DELETE");
    expect(stub.calls[4]?.url).toBe(`${endpoints.events}/ms-event-1`);

    await provider.revoke(exchanged.tokens);
    expect(stub.calls[5]?.url).toBe(endpoints.revokeSessions);
  });

  it("Microsoft token rejection fails cleanly with a ProviderError", async () => {
    const stub = stubFetch([json(400, { error: "invalid_grant" })]);
    const provider = createMicrosoftProvider({
      config: microsoftConfig,
      fetch: stub.fetch,
    });

    let caught: unknown;
    try {
      await provider.exchangeAuthorizationCode(
        "ms-bad-code",
        "microsoft-verifier-456",
        "com.example.mobile:/oauthredirect",
      );
    } catch (error) {
      caught = error;
    }

    expect(caught).toBeInstanceOf(ProviderError);
    expect(caught).toMatchObject({ kind: "rejected", statusCode: 400 });
    const message = (caught as Error).message;
    expect(message).not.toContain("microsoft-verifier-456");
    expect(message).not.toContain("msecret");
    expect(message).not.toContain("ms-bad-code");
  });

  it("Stripe sends amount/currency with an Idempotency-Key, supports refund, and reports unknown outcome on transport failure", async () => {
    const stub = stubFetch([
      json(200, { id: "pi_123", status: "succeeded" }),
      json(200, { id: "re_123", status: "succeeded" }),
      json(200, { id: "pi_124", status: "requires_payment_method" }),
      () => Promise.reject(new Error("socket hang up")),
    ]);
    const stripe = createStripeProvider({
      secretKey: "sk_test_abc",
      defaultPaymentMethodId: "pm_default",
      fetch: stub.fetch,
    });
    const result = await stripe.executeAction({
      actionType: "purchase",
      parameters: {
        amountMinor: 1250,
        amountCurrency: "USD",
        description: "Notebook",
      },
      idempotencyKey: "purchase-key-1",
      connectedActionId: "ca-p",
      connectedAccountId: "conn-1",
    });
    expect(result).toMatchObject({
      summary: "Purchase completed for USD 12.50.",
      providerResourceId: "pi_123",
      undoSupported: true,
      costMinor: 1250,
      costCurrency: "USD",
    });
    const intentCall = stub.calls[0];
    expect(intentCall?.url).toBe("https://api.stripe.com/v1/payment_intents");
    expect(intentCall?.headers.get("authorization")).toBe("Bearer sk_test_abc");
    expect(intentCall?.headers.get("idempotency-key")).toBe("purchase-key-1");
    expect(intentCall?.body).toContain("amount=1250");
    expect(intentCall?.body).toContain("currency=usd");
    expect(intentCall?.body).toContain("payment_method=pm_default");
    expect(intentCall?.body).toContain("confirm=true");

    const refunded = await stripe.undoAction({
      actionType: "purchase",
      undoMetadata: result.undoMetadata ?? {},
      idempotencyKey: "undo-p",
      connectedActionId: "ca-p",
    });
    expect(refunded.summary).toBe("Purchase refunded.");
    expect(stub.calls[1]?.url).toBe("https://api.stripe.com/v1/refunds");
    expect(stub.calls[1]?.body).toContain("payment_intent=pi_123");

    await expect(
      stripe.executeAction({
        actionType: "purchase",
        parameters: { amountMinor: 900, amountCurrency: "USD" },
        idempotencyKey: "purchase-key-2",
        connectedActionId: "ca-p2",
        connectedAccountId: "conn-1",
      }),
    ).rejects.toMatchObject({ kind: "rejected" });

    await expect(
      stripe.executeAction({
        actionType: "purchase",
        parameters: { amountMinor: 900, amountCurrency: "USD" },
        idempotencyKey: "purchase-key-3",
        connectedActionId: "ca-p3",
        connectedAccountId: "conn-1",
      }),
    ).rejects.toMatchObject({ kind: "unknown-outcome" });
  });

  it("missing Stripe configuration fails fast naming STRIPE_SECRET_KEY", async () => {
    const stripe = createStripeProviderFromEnv({}, {
      fetch: async () => json(200, { id: "never", status: "succeeded" }),
    });
    await expect(
      stripe.executeAction({
        actionType: "purchase",
        parameters: { amountMinor: 100, amountCurrency: "USD" },
        idempotencyKey: "k",
        connectedActionId: "ca",
        connectedAccountId: "conn",
      }),
    ).rejects.toMatchObject({
      name: "ProviderError",
      kind: "config",
      configVariables: ["STRIPE_SECRET_KEY"],
    });
    await expect(
      stripe.executeAction({
        actionType: "purchase",
        parameters: { amountMinor: 100, amountCurrency: "USD" },
        idempotencyKey: "k2",
        connectedActionId: "ca2",
        connectedAccountId: "conn",
      }),
    ).rejects.toBeInstanceOf(ProviderError);
  });
});
