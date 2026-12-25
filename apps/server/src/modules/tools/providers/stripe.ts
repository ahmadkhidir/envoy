import type { ConnectedActionType } from "../../core/repository.js";
import type { EnvSource } from "./config.js";
import {
  readStripeApiBaseUrl,
  readStripePaymentMethodId,
  readStripeSecretKey,
} from "./config.js";
import {
  ProviderError,
  readJsonBody,
  resolveTransportFetch,
  type PaymentProviderAdapter,
  type ProviderActionInput,
  type ProviderActionResult,
  type ProviderUndoInput,
  type TransportFetch,
} from "./types.js";

/**
 * Stripe Payments adapter (FEAT-008, architecture.md).
 *
 * Purchases create a Stripe PaymentIntent with the step's persisted
 * idempotency key as Stripe's Idempotency-Key header, so a duplicate
 * step delivery cannot charge twice. A network failure or 5xx leaves
 * the charge outcome unknown and is never retried automatically
 * (FEAT-008 failure state, NFR-022). Refund is the provider-supported
 * undo for a completed purchase.
 */

export interface StripeProviderOptions {
  secretKey: string;
  baseUrl?: string;
  defaultPaymentMethodId?: string;
  fetch?: TransportFetch;
}

async function callStripe(
  fetchImpl: TransportFetch,
  url: string,
  init: RequestInit,
  idempotencyKey: string,
): Promise<Response> {
  try {
    return await fetchImpl(url, {
      ...init,
      headers: {
        Accept: "application/json",
        ...(init.headers as Record<string, string> | undefined),
        "Idempotency-Key": idempotencyKey,
      },
    });
  } catch {
    // The request may have reached Stripe; an unknown outcome is never
    // retried automatically for a purchase.
    throw new ProviderError(
      "unknown-outcome",
      "We couldn't confirm whether the purchase went through. It was not retried automatically.",
    );
  }
}

function parseIntent(
  body: Record<string, unknown>,
): { id: string; status: string } | null {
  const id = body["id"];
  const status = body["status"];
  if (typeof id !== "string" || typeof status !== "string") return null;
  return { id, status };
}

async function executeStripeAction(
  fetchImpl: TransportFetch,
  secretKey: string,
  baseUrl: string,
  defaultPaymentMethodId: string | undefined,
  input: ProviderActionInput,
): Promise<ProviderActionResult> {
  if (input.actionType !== "purchase") {
    throw new ProviderError(
      "unsupported",
      "Stripe only supports purchases.",
    );
  }
  const amountMinor = input.parameters["amountMinor"];
  const amountCurrency = input.parameters["amountCurrency"];
  const paymentMethodId =
    (typeof input.parameters["paymentMethodId"] === "string"
      ? input.parameters["paymentMethodId"]
      : undefined) ?? defaultPaymentMethodId;
  const form = new URLSearchParams();
  form.set("amount", String(amountMinor));
  form.set("currency", String(amountCurrency).toLowerCase());
  form.set(
    "description",
    typeof input.parameters["description"] === "string"
      ? input.parameters["description"]
      : typeof input.parameters["item"] === "string"
        ? input.parameters["item"]
        : "Envoy personal agent purchase",
  );
  form.set("metadata[connected_action_id]", input.connectedActionId);
  form.set("metadata[idempotency_key]", input.idempotencyKey);
  if (paymentMethodId) {
    form.set("payment_method", paymentMethodId);
    form.set("confirm", "true");
  } else {
    // No saved payment method supplied: let Stripe return its real
    // status; only a succeeded intent is reported as completed.
    form.set("automatic_payment_methods[enabled]", "true");
  }
  const response = await callStripe(
    fetchImpl,
    `${baseUrl}/v1/payment_intents`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${secretKey}`,
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: form.toString(),
    },
    input.idempotencyKey,
  );
  if (response.status === 401 || response.status === 403) {
    throw new ProviderError(
      "rejected",
      "Stripe rejected the payment configuration.",
      { statusCode: response.status },
    );
  }
  if (response.status >= 500) {
    throw new ProviderError(
      "unknown-outcome",
      "We couldn't confirm whether the purchase went through. It was not retried automatically.",
      { statusCode: response.status },
    );
  }
  if (!response.ok) {
    throw new ProviderError(
      "rejected",
      "Stripe did not accept the purchase.",
      { statusCode: response.status },
    );
  }
  const body = await readJsonBody(response);
  const intent = parseIntent(body);
  if (!intent) {
    throw new ProviderError(
      "unknown-outcome",
      "We couldn't confirm whether the purchase went through. It was not retried automatically.",
    );
  }
  if (intent.status !== "succeeded" && intent.status !== "requires_capture") {
    throw new ProviderError(
      "rejected",
      "The purchase was not completed.",
      { statusCode: response.status },
    );
  }
  const numeral = Number(amountMinor);
  const formatted = Number.isFinite(numeral) ? (numeral / 100).toFixed(2) : "0.00";
  return {
    summary: `Purchase completed for ${String(amountCurrency)} ${formatted}.`,
    providerResourceId: intent.id,
    undoMetadata: {
      paymentIntentId: intent.id,
      amountMinor: numeral,
      amountCurrency: String(amountCurrency),
      status: intent.status,
    },
    undoSupported: true,
    costMinor: Number.isInteger(numeral) ? numeral : 0,
    costCurrency: String(amountCurrency),
  };
}

async function undoStripeAction(
  fetchImpl: TransportFetch,
  secretKey: string,
  baseUrl: string,
  input: ProviderUndoInput,
): Promise<{ summary: string }> {
  if (input.actionType !== "purchase") {
    throw new ProviderError("unsupported", "Undo is unavailable for this action.");
  }
  const paymentIntentId = String(input.undoMetadata["paymentIntentId"] ?? "");
  if (!paymentIntentId) {
    throw new ProviderError("unsupported", "Undo is unavailable for this action.");
  }
  const form = new URLSearchParams({ payment_intent: paymentIntentId });
  const response = await callStripe(
    fetchImpl,
    `${baseUrl}/v1/refunds`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${secretKey}`,
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body: form.toString(),
    },
    input.idempotencyKey,
  );
  if (!response.ok) {
    throw new ProviderError(
      response.status >= 500 ? "unavailable" : "rejected",
      response.status >= 500
        ? "Stripe could not process the refund right now."
        : "Stripe did not accept the refund.",
      { statusCode: response.status },
    );
  }
  const body = await readJsonBody(response);
  const status = typeof body["status"] === "string" ? body["status"] : "pending";
  if (status === "failed" || status === "canceled") {
    throw new ProviderError("rejected", "Stripe reported the refund failed.");
  }
  return { summary: "Purchase refunded." };
}

export function createStripeProvider(
  options: StripeProviderOptions,
): PaymentProviderAdapter {
  const fetchImpl = resolveTransportFetch(options.fetch);
  const baseUrl = (options.baseUrl ?? "https://api.stripe.com").replace(/\/+$/, "");
  return {
    provider: "stripe",
    supportsAction(actionType: ConnectedActionType) {
      return actionType === "purchase";
    },
    executeAction(input) {
      return executeStripeAction(
        fetchImpl,
        options.secretKey,
        baseUrl,
        options.defaultPaymentMethodId,
        input,
      );
    },
    undoAction(input) {
      return undoStripeAction(fetchImpl, options.secretKey, baseUrl, input);
    },
  };
}

export function createStripeProviderFromEnv(
  env: EnvSource,
  options: { fetch?: TransportFetch } = {},
): PaymentProviderAdapter {
  const fetchImpl = resolveTransportFetch(options.fetch);
  const baseUrl = readStripeApiBaseUrl(env).replace(/\/+$/, "");
  let secretKey: string | null = null;
  const getKey = () => (secretKey ??= readStripeSecretKey(env));
  return {
    provider: "stripe",
    supportsAction(actionType: ConnectedActionType) {
      return actionType === "purchase";
    },
    async executeAction(input) {
      return executeStripeAction(
        fetchImpl,
        getKey(),
        baseUrl,
        readStripePaymentMethodId(env),
        input,
      );
    },
    async undoAction(input) {
      return undoStripeAction(fetchImpl, getKey(), baseUrl, input);
    },
  };
}
