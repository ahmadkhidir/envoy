import { describe, expect, it } from "vitest";
import { createModelGateway, type ModelUsageRecord } from "../../model-gateway/model-gateway.js";
import { createLogger } from "../../shared/logger.js";
import { InMemoryCoreStore } from "../core/in-memory-repository.js";
import type {
  AccountRecord,
  FriendshipRecord,
  ThreadParticipantRecord,
} from "../core/repository.js";
import { addParticipantInvitationAuditId } from "../core/thread-participant-invitation.js";
import {
  createFriendThreadNegotiationProcessor,
  parseFriendThreadNegotiationOutput,
} from "./friend-thread-negotiation.js";

/**
 * FEAT-005 structured negotiation output validation and participant
 * consent eligibility in the queued negotiation step.
 */
describe("parseFriendThreadNegotiationOutput", () => {
  it("accepts the documented structured output and fenced JSON", () => {
    const parsed = parseFriendThreadNegotiationOutput(
      '```json\n{"negotiationStatus":"confirmed","messages":["Saturday works"],"actionCategory":"scheduling","actionType":"calendar","actionSummary":"Dinner Saturday"}\n```',
    );
    expect(parsed).toEqual({
      state: "confirmed",
      messages: ["Saturday works"],
      actionCategory: "scheduling",
      actionType: "calendar",
      actionSummary: "Dinner Saturday",
      conflict: false,
    });
  });

  it("accepts field aliases and needs-approval spellings with a blocking constraint and amount", () => {
    const parsed = parseFriendThreadNegotiationOutput(
      JSON.stringify({
        state: "needs_owner_approval",
        body: "This costs more than the limit.",
        category: "purchases",
        type: "purchase",
        amount_minor: 2500,
        amount_currency: "usd",
        blocking_constraint: "Spend limit exceeded",
        approval_account_ids: ["acct-1"],
        conflict: false,
      }),
    );
    expect(parsed).toMatchObject({
      state: "needsApproval",
      messages: ["This costs more than the limit."],
      actionCategory: "purchases",
      actionType: "purchase",
      amountMinor: 2500,
      amountCurrency: "USD",
      blockingConstraint: "Spend limit exceeded",
      approvalAccountIds: ["acct-1"],
    });
  });

  it("rejects unusable or unpermitted output instead of ever confirming it", () => {
    expect(parseFriendThreadNegotiationOutput("Saturday works for me.")).toBeNull();
    expect(
      parseFriendThreadNegotiationOutput('{"negotiationStatus":"unknown"}'),
    ).toBeNull();
    expect(
      parseFriendThreadNegotiationOutput(
        '{"negotiationStatus":"confirmed","actionCategory":"teleportation"}',
      ),
    ).toBeNull();
    expect(
      parseFriendThreadNegotiationOutput(
        '{"negotiationStatus":"confirmed","amountMinor":100}',
      ),
    ).toBeNull();
    expect(
      parseFriendThreadNegotiationOutput(
        `{"negotiationStatus":"confirmed","messages":["${"x".repeat(10001)}"]}`,
      ),
    ).toBeNull();
    expect(parseFriendThreadNegotiationOutput("")).toBeNull();
  });
});

describe("friend-thread negotiation consent eligibility (FEAT-004/FEAT-005)", () => {
  const baseTime = Date.parse("2026-12-20T10:00:00.000Z");
  const CONFIRMED_JSON = JSON.stringify({
    negotiationStatus: "confirmed",
    messages: ["Saturday afternoon works for me."],
    actionCategory: "scheduling",
    actionType: "calendar",
    actionSummary: "Dinner on Saturday afternoon",
  });

  interface SeedAccount {
    id: string;
    name: string;
  }

  function seedAccount(store: InMemoryCoreStore, seed: SeedAccount, index: number) {
    const at = new Date(baseTime - 10_000 + index);
    const account: AccountRecord = {
      id: seed.id,
      externalSubjectId: `sub-${seed.id}`,
      email: `${seed.id}@example.com`,
      displayName: seed.name,
      status: "active",
      locale: "en-US",
      spendLimitMinor: null,
      spendCurrency: null,
      createdAt: at,
      updatedAt: at,
    };
    store.accounts.set(seed.id, account);
    store.personalAgents.set(`agent-${seed.id}`, {
      id: `agent-${seed.id}`,
      accountId: seed.id,
      status: "active",
      createdAt: at,
      updatedAt: at,
    });
    for (const actionCategory of ["messaging", "scheduling"] as const) {
      const ruleId = `rule-${seed.id}-${actionCategory}`;
      store.policyRules.set(ruleId, {
        id: ruleId,
        accountId: seed.id,
        personalAgentId: `agent-${seed.id}`,
        actionCategory,
        scopeType: "allFriends",
        scopeAccountId: null,
        scopeFriendGroupId: null,
        effect: "allow",
        createdAt: at,
        updatedAt: at,
      });
    }
  }

  function seedFriendship(
    store: InMemoryCoreStore,
    id: string,
    accountAId: string,
    accountBId: string,
    status: "active" | "withdrawn",
    withdrawnBy?: string,
  ) {
    const at = new Date(baseTime - 5_000);
    const friendship: FriendshipRecord = {
      id,
      accountAId,
      accountBId,
      accountAConsentStatus:
        status === "withdrawn" && withdrawnBy === accountAId
          ? "withdrawn"
          : "consented",
      accountBConsentStatus:
        status === "withdrawn" && withdrawnBy === accountBId
          ? "withdrawn"
          : "consented",
      blockedByAccountId: null,
      status,
      createdAt: at,
      updatedAt: status === "withdrawn" ? new Date(baseTime - 1_000) : at,
    };
    store.friendships.set(id, friendship);
  }

  function seedParticipant(
    store: InMemoryCoreStore,
    friendThreadId: string,
    accountId: string,
    createdAt: Date,
    confirmedAt: Date,
  ) {
    const row: ThreadParticipantRecord = {
      id: `participant-${friendThreadId}-${accountId}`,
      friendThreadId,
      accountId,
      personalAgentId: `agent-${accountId}`,
      joiningStatus: "confirmed",
      controlMode: "agentActive",
      confirmedAt,
      createdAt,
      updatedAt: confirmedAt,
    };
    store.threadParticipants.push(row);
  }

  async function runNegotiation(
    store: InMemoryCoreStore,
    friendThreadId: string,
    idempotencyKey: string,
  ) {
    const usageRecords: ModelUsageRecord[] = [];
    const createId = (() => {
      let n = 0;
      return () => `neg-${++n}`;
    })();
    let tick = baseTime + 30_000;
    const now = () => new Date((tick += 1_000));
    const gateway = createModelGateway({
      config: { mode: "live", apiKey: "test-key", timeoutMs: 5000 },
      recorder: {
        recordUsage: async (record) => {
          usageRecords.push(record);
        },
      },
      liveCaller: async () => ({
        text: CONFIRMED_JSON,
        finishReason: "stop",
        usage: { inputTokens: 10, outputTokens: 5 },
      }),
      createId,
      now,
    });
    const processor = createFriendThreadNegotiationProcessor({
      store,
      gateway,
      telemetryLogger: { info: () => undefined },
      createId,
      now,
      logger: createLogger("silent"),
    });
    const outcome = await processor.processFriendThreadNegotiation({
      friendThreadId,
      idempotencyKey,
      trigger: "join",
    });
    return { outcome, usageRecords };
  }

  it("includes a non-initiator-added participant consenting with its inviter, and excludes an unconsented one", async () => {
    const store = new InMemoryCoreStore();
    const accounts = [
      { id: "maya", name: "Maya" },
      { id: "jonas", name: "Jonas" },
      { id: "elena", name: "Elena" },
      { id: "sofia", name: "Sofia" },
    ];
    accounts.forEach((account, index) => seedAccount(store, account, index));
    seedFriendship(store, "f-maya-jonas", "maya", "jonas", "active");
    // Elena is Jonas's mutual friend only (not Maya's); Sofia's
    // friendship with Jonas was withdrawn before she joined even though
    // she is still Maya's friend, because Jonas invited her.
    seedFriendship(store, "f-jonas-elena", "jonas", "elena", "active");
    seedFriendship(store, "f-jonas-sofia", "jonas", "sofia", "withdrawn", "sofia");
    seedFriendship(store, "f-maya-sofia", "maya", "sofia", "active");

    const threadCreatedAt = new Date(baseTime);
    store.friendThreads.set("thread-1", {
      id: "thread-1",
      purpose: "Dinner on Saturday",
      status: "active",
      negotiationStatus: "proposed",
      createdAt: threadCreatedAt,
      updatedAt: threadCreatedAt,
    });
    seedParticipant(
      store,
      "thread-1",
      "maya",
      new Date(baseTime - 1),
      threadCreatedAt,
    );
    seedParticipant(store, "thread-1", "jonas", threadCreatedAt, new Date(baseTime + 1_000));
    seedParticipant(
      store,
      "thread-1",
      "elena",
      new Date(baseTime + 2_000),
      new Date(baseTime + 3_000),
    );
    seedParticipant(
      store,
      "thread-1",
      "sofia",
      new Date(baseTime + 4_000),
      new Date(baseTime + 5_000),
    );
    for (const accountId of ["elena", "sofia"]) {
      const auditId = addParticipantInvitationAuditId(
        "thread-1",
        "jonas",
        `participant-thread-1-${accountId}`,
      );
      store.actionLogEntries.set(auditId, {
        id: auditId,
        accountId: "jonas",
        personalAgentId: "agent-jonas",
        actorKind: "personalAgent",
        ownerSessionId: null,
        friendThreadId: "thread-1",
        approvalRequestId: null,
        connectedActionId: null,
        summary: "Invited a friend to the thread.",
        outcome: "recorded",
        undoStatus: "notApplicable",
        relatedEntryId: null,
        createdAt: new Date(baseTime + 2_000),
      });
    }

    const { outcome, usageRecords } = await runNegotiation(
      store,
      "thread-1",
      "join-1",
    );
    expect(outcome.outcome).toBe("confirmed");
    expect(new Set(usageRecords.map((record) => record.accountId))).toEqual(
      new Set(["maya", "jonas", "elena"]),
    );
    const messages = await store.listThreadMessages("thread-1");
    expect(new Set(messages.map((message) => message.senderAccountId))).toEqual(
      new Set(["maya", "jonas", "elena"]),
    );
    expect(
      messages.some((message) => message.senderAccountId === "sofia"),
    ).toBe(false);
  });

  it("excludes only the participant whose consent was withdrawn from a 3-participant negotiation", async () => {
    const store = new InMemoryCoreStore();
    const accounts = [
      { id: "maya", name: "Maya" },
      { id: "jonas", name: "Jonas" },
      { id: "elena", name: "Elena" },
    ];
    accounts.forEach((account, index) => seedAccount(store, account, index));
    seedFriendship(store, "f-maya-jonas", "maya", "jonas", "withdrawn", "jonas");
    seedFriendship(store, "f-maya-elena", "maya", "elena", "active");

    const threadCreatedAt = new Date(baseTime);
    store.friendThreads.set("thread-2", {
      id: "thread-2",
      purpose: "Dinner on Saturday",
      status: "active",
      negotiationStatus: "confirmed",
      createdAt: threadCreatedAt,
      updatedAt: threadCreatedAt,
    });
    seedParticipant(
      store,
      "thread-2",
      "maya",
      new Date(baseTime - 1),
      threadCreatedAt,
    );
    seedParticipant(store, "thread-2", "jonas", threadCreatedAt, new Date(baseTime + 1_000));
    seedParticipant(store, "thread-2", "elena", threadCreatedAt, new Date(baseTime + 2_000));

    const { outcome, usageRecords } = await runNegotiation(
      store,
      "thread-2",
      "after-withdrawal",
    );
    expect(outcome.outcome).toBe("confirmed");
    expect(new Set(usageRecords.map((record) => record.accountId))).toEqual(
      new Set(["maya", "elena"]),
    );
    const messages = await store.listThreadMessages("thread-2");
    expect(
      new Set(messages.map((message) => message.senderAccountId)),
    ).toEqual(new Set(["maya", "elena"]));
  });
});
