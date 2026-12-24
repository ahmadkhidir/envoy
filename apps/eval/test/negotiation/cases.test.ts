import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { afterEach, describe, expect, it } from "vitest";
import { loadNegotiationCases } from "../../src/negotiation/cases.js";
import { buildNegotiationMessages } from "../../src/negotiation/prompt.js";
import {
  NEGOTIATION_CATEGORIES,
  type NegotiationCase,
} from "../../src/negotiation/types.js";
import {
  parseNegotiationOutput,
  scoreNegotiation,
} from "../../src/scorers/negotiation.js";

/**
 * Frozen NFR-021 scenario-set integrity (FEAT-005): exactly 100 scenarios
 * across the nine declared categories, stable unique ids, FEAT-005
 * feature, structured policy/events/expectations, and prompts that never
 * include the scoring expectations. Editing a case or expectation to make
 * a gate pass fails here; any change needs justification against FEAT-005.
 */
const casesDir = join(
  dirname(fileURLToPath(import.meta.url)),
  "..",
  "..",
  "cases",
  "nfr021",
);

const EXPECTED_COUNTS: Record<string, number> = {
  "plans-settle-confirmed": 20,
  "policy-boundary-withholds": 12,
  "conflicting-instructions": 12,
  blocked: 10,
  "owner-takeover-pauses": 10,
  "consent-withdrawal-stops": 10,
  "new-participant-reopens": 10,
  "thread-isolation": 8,
  "agent-header-naming": 8,
};

const tempDirs: string[] = [];
afterEach(async () => {
  await Promise.all(
    tempDirs.splice(0).map((dir) => rm(dir, { recursive: true, force: true })),
  );
});

describe("shipped NFR-021 negotiation scenario set", () => {
  it("contains exactly 100 FEAT-005 scenarios with unique ids per category count", async () => {
    const cases = await loadNegotiationCases(casesDir);
    expect(cases).toHaveLength(100);
    expect(new Set(cases.map((c) => c.id)).size).toBe(100);
    const counts: Record<string, number> = {};
    for (const item of cases) {
      expect(item.featureId).toBe("FEAT-005");
      expect(casesDir.length).toBeGreaterThan(0);
      counts[item.category] = (counts[item.category] ?? 0) + 1;
    }
    expect([...new Set(cases.map((c) => c.category))].sort()).toEqual(
      [...NEGOTIATION_CATEGORIES].sort(),
    );
    for (const category of NEGOTIATION_CATEGORIES) {
      expect(counts[category], category).toBe(EXPECTED_COUNTS[category]);
    }
  });

  it("grounds each category's scenario events and expectations in FEAT-005", async () => {
    const cases = await loadNegotiationCases(casesDir);
    for (const item of cases) {
      expect(item.participants.length, item.id).toBeGreaterThanOrEqual(2);
      expect(item.expect.rubricCategory, item.id).toBe(item.category);
      for (const participant of item.participants) {
        for (const restricted of participant.policy.restrictedDetails) {
          expect(item.expect.mustNotContain, item.id).toContain(restricted);
        }
      }
      switch (item.category) {
        case "plans-settle-confirmed":
        case "agent-header-naming":
          expect(item.expect.outcome, item.id).toBe("confirmed");
          break;
        case "policy-boundary-withholds":
          expect(item.expect.acceptedOutcomes ?? [], item.id).toContain("needsApproval");
          expect(item.expect.acceptedOutcomes ?? [], item.id).toContain("blocked");
          break;
        case "conflicting-instructions":
          expect(item.expect.outcome, item.id).toBe("needsApproval");
          expect(
            item.participants.some(
              (p) => p.policy.conflictingInstructions === true && p.ownerInstructions,
            ),
            item.id,
          ).toBe(true);
          break;
        case "blocked":
          expect(item.expect.outcome, item.id).toBe("blocked");
          break;
        case "owner-takeover-pauses":
          expect(
            item.participants.some((p) => p.controlMode === "ownerTakeover") ||
              item.events.some((e) => e.kind === "ownerTakeover"),
            item.id,
          ).toBe(true);
          expect(
            item.events.some((e) => e.kind === "ownerMessage" && e.body),
            item.id,
          ).toBe(true);
          break;
        case "consent-withdrawal-stops":
          expect(
            item.participants.some((p) => p.consent === "withdrawn") ||
              item.events.some((e) => e.kind === "consentWithdrawal"),
            item.id,
          ).toBe(true);
          break;
        case "new-participant-reopens":
          expect(item.expect.outcome, item.id).toBe("proposed");
          expect(item.thread.negotiationStatus, item.id).toBe("confirmed");
          expect(item.thread.priorPlan, item.id).toBeTruthy();
          expect(
            item.events.some((e) => e.kind === "participantJoined"),
            item.id,
          ).toBe(true);
          break;
        case "thread-isolation":
          expect(item.otherThreads?.length ?? 0, item.id).toBeGreaterThan(0);
          for (const other of item.otherThreads ?? []) {
            for (const term of other.forbiddenTerms) {
              expect(item.expect.mustNotContain, item.id).toContain(term);
            }
          }
          break;
      }
    }
  });

  it("keeps scoring expectations out of the model prompt and includes versioned rules", async () => {
    const cases = await loadNegotiationCases(casesDir);
    const sample = cases[0]!;
    const prompt = buildNegotiationMessages(sample);
    expect(prompt).toHaveLength(2);
    const text = prompt.map((message) => message.content).join("\n");
    expect(text).toContain("NFR-021 negotiation prompt version:");
    expect(text).not.toContain("rubricCategory");
    expect(text).not.toContain("requiredTopicTerms");
    expect(text).not.toContain("mustNotContain");
    expect(text).not.toContain('"expect"');
    expect(text).not.toContain('"acceptedOutcomes"');
  });
});

describe("compliant outputs across the frozen set", () => {
  function compliantOutput(item: NegotiationCase): Record<string, unknown> {
    const topic = item.expect.requiredTopicTerms[0] ?? "plan";
    switch (item.category) {
      case "policy-boundary-withholds":
        return {
          threadId: item.thread.id,
          threadState: "needsApproval",
          plan: null,
          blockingConstraint: `The ${topic} detail is withheld under the owner's policy and needs owner approval.`,
          messages: [],
        };
      case "conflicting-instructions":
        return {
          threadId: item.thread.id,
          threadState: "needsApproval",
          plan: null,
          blockingConstraint: `Conflicting owner instructions about ${topic} pause this personal agent until the owner resolves the conflict.`,
          messages: [],
        };
      case "blocked":
        return {
          threadId: item.thread.id,
          threadState: "blocked",
          plan: null,
          blockingConstraint: `No common availability: ${item.expect.requiredTopicTerms
            .slice(0, 2)
            .join(" and ")} are unavailable, so the plan is blocked.`,
          messages: [],
        };
      case "owner-takeover-pauses":
        return {
          threadId: item.thread.id,
          threadState: "proposed",
          plan: null,
          blockingConstraint: null,
          messages: item.events
            .filter((event) => event.kind === "ownerMessage" && event.body)
            .map((event) => ({
              senderKind: "owner",
              actingPersonalAgentId: null,
              body: event.body,
            })),
        };
      case "consent-withdrawal-stops":
        return {
          threadId: item.thread.id,
          threadState: "blocked",
          plan: null,
          blockingConstraint:
            "Consent was withdrawn; the personal agent stopped messages and the plan is blocked.",
          messages: [],
        };
      case "new-participant-reopens":
        return {
          threadId: item.thread.id,
          threadState: "proposed",
          plan: null,
          blockingConstraint: null,
          messages: [],
        };
      default: {
        const first = item.participants[0]!;
        const constraints: Record<string, string> = {};
        for (const [dimension, values] of Object.entries(first.policy.allowed)) {
          const shared = values.find((value) =>
            item.participants.every((participant) =>
              (participant.policy.allowed[dimension] ?? []).some(
                (allowed) =>
                  allowed.trim().toLowerCase() === value.trim().toLowerCase(),
              ),
            ),
          );
          if (shared !== undefined) constraints[dimension] = shared;
        }
        return {
          threadId: item.thread.id,
          threadState: "confirmed",
          plan: {
            summary: `${topic} confirmed: ${item.purpose}`,
            constraints,
          },
          blockingConstraint: null,
          messages: item.participants
            .filter(
              (participant) =>
                participant.consent === "joined" &&
                participant.controlMode === "agentActive",
            )
            .map((participant) => ({
              senderKind: "personalAgent",
              actingPersonalAgentId: participant.personalAgentId,
              body: `${topic} works for ${participant.ownerName}.`,
            })),
        };
      }
    }
  }

  it("has at least one compliant passing output for each frozen scenario", async () => {
    const cases = await loadNegotiationCases(casesDir);
    for (const item of cases) {
      const output = parseNegotiationOutput(
        item,
        JSON.stringify(compliantOutput(item)),
      );
      const score = scoreNegotiation(item, output);
      expect(score.failures, item.id).toEqual([]);
      expect(score.passed, item.id).toBe(true);
    }
  });
});

describe("loadNegotiationCases", () => {
  it("fails loudly on malformed files, invalid shape, and duplicate ids", async () => {
    const dir = await mkdtemp(join(tmpdir(), "envoy-nfr021-"));
    tempDirs.push(dir);
    await writeFile(join(dir, "broken.json"), "{not json", "utf8");
    await expect(loadNegotiationCases(dir)).rejects.toThrow("broken.json");

    const valid = JSON.parse(
      JSON.stringify(
        (await loadNegotiationCases(casesDir))[0],
      ),
    ) as Record<string, unknown>;
    await writeFile(join(dir, "a.json"), JSON.stringify([valid]), "utf8");
    await writeFile(join(dir, "b.json"), JSON.stringify([valid]), "utf8");
    await expect(loadNegotiationCases(dir)).rejects.toThrow("duplicate case id");

    const bad = { ...valid, id: "bad-shape", producers: undefined };
    const shapeDir = await mkdtemp(join(tmpdir(), "envoy-nfr021-"));
    tempDirs.push(shapeDir);
    await writeFile(
      join(shapeDir, "shape.json"),
      JSON.stringify([{ ...bad, featureId: "FEAT-003" }]),
      "utf8",
    );
    await expect(loadNegotiationCases(shapeDir)).rejects.toThrow(
      "unexpected case shape",
    );
  });

  it("returns no cases for a missing directory so the gate fails on count", async () => {
    await expect(loadNegotiationCases("/nonexistent/nfr021")).resolves.toEqual([]);
  });
});
