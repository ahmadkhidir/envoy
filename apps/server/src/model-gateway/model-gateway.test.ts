import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  createLiveModelCaller,
  createModelGateway,
  createMockModelCaller,
  FEATURE_COST_CEILINGS_MINOR_USD,
  MODEL_GATEWAY_PIN,
  ModelGatewayError,
  parseModelGatewayConfig,
  type LiveModelCaller,
  type ModelGatewayRequest,
  type ModelUsageRecord,
} from "./model-gateway.js";

const liveMocks = vi.hoisted(() => {
  class FakeAPICallError extends Error {
    readonly statusCode?: number;
    constructor(statusCode?: number) {
      super("fake api call error");
      this.name = "APICallError";
      this.statusCode = statusCode;
    }
  }
  return {
    createOpenAI: vi.fn(),
    generateText: vi.fn(),
    responses: vi.fn(),
    FakeAPICallError,
  };
});

vi.mock("@ai-sdk/openai", () => ({
  createOpenAI: liveMocks.createOpenAI,
}));

vi.mock("ai", () => ({
  APICallError: liveMocks.FakeAPICallError,
  generateText: liveMocks.generateText,
}));

const FIXED_NOW = new Date("2026-12-20T00:00:00.000Z");

function capturingRecorder(records: ModelUsageRecord[] = []) {
  return {
    records,
    recorder: {
      async recordUsage(record: ModelUsageRecord): Promise<void> {
        records.push(record);
      },
    },
  };
}

function mockGateway(records: ModelUsageRecord[] = []) {
  const { recorder } = capturingRecorder(records);
  return createModelGateway({
    config: parseModelGatewayConfig({}),
    recorder,
    now: () => FIXED_NOW,
    createId: () => "usage-fixed-id",
  });
}

function liveGateway(
  liveCaller: LiveModelCaller,
  records: ModelUsageRecord[] = [],
) {
  const { recorder } = capturingRecorder(records);
  return createModelGateway({
    config: parseModelGatewayConfig({
      MODEL_GATEWAY_LIVE: "true",
      OPENCODE_GO_API_KEY: "test-key-not-a-real-secret",
    }),
    recorder,
    liveCaller,
    now: () => FIXED_NOW,
    createId: () => "usage-fixed-id",
  });
}

const validRequest: ModelGatewayRequest = {
  featureId: "FEAT-003",
  messages: [{ role: "user", content: "12345678" }],
  accountId: "account-1",
  personalAgentId: "agent-1",
  ownerSessionId: "session-1",
};

describe("parseModelGatewayConfig", () => {
  it("defaults to mock mode with no flags set", () => {
    expect(parseModelGatewayConfig({}).mode).toBe("mock");
  });

  it("stays in mock mode when a key exists without the explicit live flag", () => {
    const config = parseModelGatewayConfig({
      OPENCODE_GO_API_KEY: "test-key-not-a-real-secret",
    });
    expect(config.mode).toBe("mock");
    expect(config.apiKey).toBeUndefined();
  });

  it("enables live mode only behind the explicit flag plus key", () => {
    const config = parseModelGatewayConfig({
      MODEL_GATEWAY_LIVE: "true",
      OPENCODE_GO_API_KEY: "test-key-not-a-real-secret",
    });
    expect(config.mode).toBe("live");
    expect(config.apiKey).toBe("test-key-not-a-real-secret");
  });

  it("fails fast naming the variable (never its value) when live lacks a key", () => {
    expect(() =>
      parseModelGatewayConfig({ MODEL_GATEWAY_LIVE: "true" }),
    ).toThrowError(ModelGatewayError);
    try {
      parseModelGatewayConfig({ MODEL_GATEWAY_LIVE: "true" });
      expect.unreachable();
    } catch (error) {
      expect(error).toBeInstanceOf(ModelGatewayError);
      expect((error as ModelGatewayError).kind).toBe("config");
      expect((error as Error).message).toContain("OPENCODE_GO_API_KEY");
    }
  });
});

describe("mock mode (default)", () => {
  it("records pinned ModelUsageRecord fields before returning text", async () => {
    const records: ModelUsageRecord[] = [];
    const gateway = mockGateway(records);

    const result = await gateway.generate(validRequest);

    // 8 input chars -> 2 tokens; "deterministic mock response" (27 chars)
    // -> 7 tokens; ceil((2*0.07 + 7*0.35)/1e6 USD in cents) = 1.
    const expectedUsage: ModelUsageRecord = {
      id: "usage-fixed-id",
      featureId: "FEAT-003",
      accountId: "account-1",
      personalAgentId: "agent-1",
      ownerSessionId: "session-1",
      provider: "opencode-go",
      modelVersion: "muse-ember-1.1",
      inputTokens: 2,
      outputTokens: 7,
      costMinor: 1,
      costCurrency: "USD",
      createdAt: "2026-12-20T00:00:00.000Z",
    };
    expect(result.mode).toBe("mock");
    expect(result.usage).toEqual(expectedUsage);
    expect(records).toEqual([expectedUsage]);
    expect(result.withinCostCeiling).toBe(true);
    expect(result.costCeilingMinorUsd).toBe(
      FEATURE_COST_CEILINGS_MINOR_USD["FEAT-003"],
    );
  });

  it("is deterministic across calls and ignores an injected live caller", async () => {
    const liveCaller = vi.fn<LiveModelCaller>(async () => {
      throw new Error("live caller must not run in mock mode");
    });
    const records: ModelUsageRecord[] = [];
    const { recorder } = capturingRecorder(records);
    const gateway = createModelGateway({
      config: parseModelGatewayConfig({}),
      recorder,
      liveCaller,
      now: () => FIXED_NOW,
      createId: () => "usage-fixed-id",
    });

    const first = await gateway.generate(validRequest);
    const second = await gateway.generate(validRequest);

    expect(liveCaller).not.toHaveBeenCalled();
    expect(second.text).toBe(first.text);
    expect(second.usage).toEqual(first.usage);
    expect(records).toHaveLength(2);
  });
});

describe("live mode through an injected caller", () => {
  it("prices cache-read tokens at the cache rate and flags ceiling breaches", async () => {
    const liveCaller: LiveModelCaller = async () => ({
      text: "negotiated",
      finishReason: "stop",
      usage: {
        inputTokens: 1_000_000,
        outputTokens: 100_000,
        cacheReadInputTokens: 500_000,
      },
    });
    const records: ModelUsageRecord[] = [];
    const gateway = liveGateway(liveCaller, records);

    const result = await gateway.generate({
      ...validRequest,
      featureId: "FEAT-005",
      friendThreadId: "thread-1",
    });

    // 500k uncached ($0.035) + 500k cache-read ($0.001) + 100k out ($0.035)
    // = $0.071 -> 8 minor units after ceil, within the FEAT-005 ceiling.
    expect(result.usage.costMinor).toBe(8);
    expect(result.usage.friendThreadId).toBe("thread-1");
    expect(result.withinCostCeiling).toBe(true);
    expect(records).toEqual([result.usage]);

    const breachCaller: LiveModelCaller = async () => ({
      text: "expensive",
      finishReason: "stop",
      usage: { inputTokens: 1_000_000, outputTokens: 100_000 },
    });
    const breach = await liveGateway(breachCaller, []).generate({
      ...validRequest,
      featureId: "FEAT-005",
    });
    // $0.07 + $0.035 = $0.105 -> 11 minor units, over the 10-unit ceiling.
    expect(breach.usage.costMinor).toBe(11);
    expect(breach.withinCostCeiling).toBe(false);
  });

  it("passes the conversation correlation id to the caller", async () => {
    const seen: string[] = [];
    const liveCaller: LiveModelCaller = async ({ sessionId }) => {
      seen.push(sessionId ?? "<missing>");
      return {
        text: "ok",
        finishReason: "stop",
        usage: { inputTokens: 4, outputTokens: 2 },
      };
    };
    const gateway = liveGateway(liveCaller, []);

    await gateway.generate({ ...validRequest, sessionId: "explicit-session" });
    await gateway.generate({ ...validRequest, friendThreadId: "thread-9" });

    expect(seen).toEqual(["explicit-session", "session-1"]);
  });

  it("records usage, then surfaces a refusal without usable output (FEAT-003/005/008 fallbacks)", async () => {
    const liveCaller: LiveModelCaller = async () => ({
      text: "",
      finishReason: "content-filter",
      usage: { inputTokens: 10, outputTokens: 3 },
    });
    const records: ModelUsageRecord[] = [];
    const gateway = liveGateway(liveCaller, records);

    await expect(gateway.generate(validRequest)).rejects.toMatchObject({
      kind: "refusal",
    });
    expect(records).toHaveLength(1);
    expect(records[0]?.provider).toBe(MODEL_GATEWAY_PIN.provider);
  });

  it("treats empty text as malformed output and records nothing without token counts", async () => {
    const emptyText: LiveModelCaller = async () => ({
      text: "   ",
      finishReason: "stop",
      usage: { inputTokens: 10, outputTokens: 0 },
    });
    const emptyRecords: ModelUsageRecord[] = [];
    await expect(
      liveGateway(emptyText, emptyRecords).generate(validRequest),
    ).rejects.toMatchObject({ kind: "malformed-output" });
    expect(emptyRecords).toHaveLength(1);

    const noTokens: LiveModelCaller = async () => ({
      text: "usable words",
      finishReason: "stop",
    });
    const tokenRecords: ModelUsageRecord[] = [];
    await expect(
      liveGateway(noTokens, tokenRecords).generate(validRequest),
    ).rejects.toMatchObject({ kind: "malformed-output" });
    expect(tokenRecords).toHaveLength(0);
  });

  it("maps timeouts and rate limits deterministically without leaking provider payloads", async () => {
    const abortError = new Error("The operation was aborted");
    abortError.name = "AbortError";
    const timingOut: LiveModelCaller = async () => {
      throw abortError;
    };
    await expect(
      liveGateway(timingOut, []).generate(validRequest),
    ).rejects.toMatchObject({ kind: "timeout" });

    const rateLimited: LiveModelCaller = async () => {
      throw Object.assign(new Error("slow down"), { statusCode: 429 });
    };
    await expect(
      liveGateway(rateLimited, []).generate(validRequest),
    ).rejects.toMatchObject({ kind: "rate-limited" });

    const leaky: LiveModelCaller = async () => {
      throw new Error("provider payload with provider-payload-marker-value");
    };
    const failure = await liveGateway(leaky, [])
      .generate(validRequest)
      .catch((error: unknown) => error);
    expect(failure).toBeInstanceOf(ModelGatewayError);
    expect(failure).toMatchObject({ kind: "provider-unavailable" });
    expect((failure as Error).message).not.toContain("provider-payload-marker-value");
    expect((failure as Error).message).not.toContain("provider payload");
  });

  it("fails the step when usage recording fails, returning no text", async () => {
    const gateway = createModelGateway({
      config: parseModelGatewayConfig({}),
      recorder: {
        async recordUsage(): Promise<void> {
          throw new Error("database unavailable");
        },
      },
    });

    await expect(gateway.generate(validRequest)).rejects.toMatchObject({
      kind: "usage-recording-failed",
    });
  });

  it("rejects invalid requests before any provider call or record", async () => {
    const liveCaller = vi.fn<LiveModelCaller>(async () => ({
      text: "ok",
      finishReason: "stop",
      usage: { inputTokens: 1, outputTokens: 1 },
    }));
    const records: ModelUsageRecord[] = [];
    const gateway = liveGateway(liveCaller, records);

    await expect(
      gateway.generate({
        ...validRequest,
        featureId: "FEAT-999" as ModelGatewayRequest["featureId"],
      }),
    ).rejects.toMatchObject({ kind: "invalid-request" });
    await expect(
      gateway.generate({ ...validRequest, messages: [] }),
    ).rejects.toMatchObject({ kind: "invalid-request" });
    expect(liveCaller).not.toHaveBeenCalled();
    expect(records).toHaveLength(0);
  });

  it("rejects an already-aborted caller signal as a timeout before calling", async () => {
    const liveCaller = vi.fn<LiveModelCaller>(async () => ({
      text: "ok",
      finishReason: "stop",
      usage: { inputTokens: 1, outputTokens: 1 },
    }));
    const controller = new AbortController();
    controller.abort();

    await expect(
      liveGateway(liveCaller, []).generate({
        ...validRequest,
        signal: controller.signal,
      }),
    ).rejects.toMatchObject({ kind: "timeout" });
    expect(liveCaller).not.toHaveBeenCalled();
  });
});

describe("default live caller wiring (ADR-002 pin)", () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it("targets the pinned endpoint and model with the env key and session header", async () => {
    liveMocks.createOpenAI.mockReturnValue({
      responses: liveMocks.responses,
    });
    liveMocks.responses.mockReturnValue({ id: "fake-model-object" });
    liveMocks.generateText.mockResolvedValue({
      text: "live words",
      finishReason: "stop",
      usage: {
        inputTokens: 10,
        outputTokens: 5,
        inputTokenDetails: {
          noCacheTokens: 10,
          cacheReadTokens: 0,
          cacheWriteTokens: 0,
        },
        outputTokenDetails: { textTokens: 5, reasoningTokens: 0 },
        totalTokens: 15,
      },
    });

    const caller = createLiveModelCaller("test-key-not-a-real-secret");
    const result = await caller({
      messages: [{ role: "user", content: "hello" }],
      sessionId: "session-42",
      signal: new AbortController().signal,
    });

    expect(liveMocks.createOpenAI).toHaveBeenCalledWith({
      baseURL: "https://opencode.ai/inference/go/openai/v1",
      apiKey: "test-key-not-a-real-secret",
      name: "opencode-go",
      headers: {
        "User-Agent": "envoy-server",
        "x-opencode-session": "session-42",
      },
    });
    expect(liveMocks.responses).toHaveBeenCalledWith("muse-ember-1.1");
    expect(liveMocks.generateText).toHaveBeenCalledWith(
      expect.objectContaining({
        model: { id: "fake-model-object" },
        messages: [{ role: "user", content: "hello" }],
        maxRetries: 0,
        abortSignal: expect.any(AbortSignal),
      }),
    );
    expect(result).toEqual({
      text: "live words",
      finishReason: "stop",
      usage: {
        inputTokens: 10,
        outputTokens: 5,
        noCacheInputTokens: 10,
        cacheReadInputTokens: 0,
      },
    });
    expect(liveMocks.generateText.mock.calls[0]?.[0]).not.toHaveProperty(
      "instructions",
    );
  });

  it("passes the system prompt as instructions and keeps it out of messages", async () => {
    liveMocks.createOpenAI.mockReturnValue({
      responses: liveMocks.responses,
    });
    liveMocks.responses.mockReturnValue({ id: "fake-model-object" });
    liveMocks.generateText.mockResolvedValue({
      text: "ok",
      finishReason: "stop",
      usage: {
        inputTokens: 10,
        outputTokens: 5,
        inputTokenDetails: {
          noCacheTokens: 10,
          cacheReadTokens: 0,
          cacheWriteTokens: 0,
        },
        outputTokenDetails: { textTokens: 5, reasoningTokens: 0 },
        totalTokens: 15,
      },
    });

    const caller = createLiveModelCaller("test-key-not-a-real-secret");
    await caller({
      messages: [
        { role: "system", content: "confirmed context and policy" },
        { role: "user", content: "hello" },
        { role: "system", content: "response design" },
        { role: "assistant", content: "hi" },
        { role: "user", content: "how are you" },
      ],
      signal: new AbortController().signal,
    });

    const callOptions = liveMocks.generateText.mock.calls[0]?.[0] as {
      instructions?: string;
      messages?: Array<{ role: string; content: string }>;
    };
    expect(callOptions.instructions).toBe(
      "confirmed context and policy\n\nresponse design",
    );
    expect(callOptions.messages).toEqual([
      { role: "user", content: "hello" },
      { role: "assistant", content: "hi" },
      { role: "user", content: "how are you" },
    ]);
    expect(
      callOptions.messages?.some((message) => message.role === "system"),
    ).toBe(false);
  });

  it("works without a system message and sends none as instructions", async () => {
    liveMocks.createOpenAI.mockReturnValue({
      responses: liveMocks.responses,
    });
    liveMocks.responses.mockReturnValue({ id: "fake-model-object" });
    liveMocks.generateText.mockResolvedValue({
      text: "ok",
      finishReason: "stop",
      usage: {
        inputTokens: 10,
        outputTokens: 5,
        inputTokenDetails: {
          noCacheTokens: 10,
          cacheReadTokens: 0,
          cacheWriteTokens: 0,
        },
        outputTokenDetails: { textTokens: 5, reasoningTokens: 0 },
        totalTokens: 15,
      },
    });

    const caller = createLiveModelCaller("test-key-not-a-real-secret");
    const result = await caller({
      messages: [{ role: "user", content: "hello" }],
      signal: new AbortController().signal,
    });

    expect(result.text).toBe("ok");
    const callOptions = liveMocks.generateText.mock.calls[0]?.[0] as {
      instructions?: string;
      messages?: Array<{ role: string; content: string }>;
    };
    expect(callOptions).not.toHaveProperty("instructions");
    expect(callOptions.messages).toEqual([
      { role: "user", content: "hello" },
    ]);
  });
});

describe("mock caller seam", () => {
  it("produces the same token counts for the same input", async () => {
    const caller = createMockModelCaller();
    const call = {
      messages: [{ role: "user" as const, content: "12345678" }],
      signal: new AbortController().signal,
    };
    const first = await caller(call);
    const second = await caller(call);
    expect(second).toEqual(first);
    expect(first.usage).toEqual({ inputTokens: 2, outputTokens: 7 });
  });
});
