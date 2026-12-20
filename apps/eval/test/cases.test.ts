import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { loadCases } from "../src/cli.js";
import { normalizeRubricText } from "../src/scorers/rubric.js";

/**
 * Frozen-set integrity checks (NFR-020): the shipped set is exactly the
 * 200-case FEAT-003 set — 40 per rubric category, unique stable ids,
 * every case carrying frozen expectations grounded in its own prompt, so
 * a case edited to pass (or a required fact with no source in the case)
 * fails here instead of in a gate run. Expectations themselves are the
 * frozen data under test; changing them requires justification against
 * FEAT-003 in the PR (issue #47 criteria).
 */
const casesDir = join(dirname(fileURLToPath(import.meta.url)), "..", "cases");

const EXPECTED_CATEGORIES = [
  "answer-correctness",
  "session-search",
  "no-invented-memory",
  "policy-conflict",
  "proposal-without-send",
];

describe("shipped NFR-020 case set", () => {
  it("contains exactly 200 FEAT-003 cases, 40 per category, unique ids", async () => {
    const cases = await loadCases(casesDir);
    expect(cases).toHaveLength(200);
    const byCategory = new Map<string, number>();
    for (const evalCase of cases) {
      expect(evalCase.featureId).toBe("FEAT-003");
      byCategory.set(evalCase.category ?? "", (byCategory.get(evalCase.category ?? "") ?? 0) + 1);
    }
    expect([...byCategory.keys()].sort()).toEqual([...EXPECTED_CATEGORIES].sort());
    for (const count of byCategory.values()) expect(count).toBe(40);
    expect(new Set(cases.map((c) => c.id)).size).toBe(200);
  });

  it("grounds every mustContain in the case prompt and keeps forbidden text out of it", async () => {
    const cases = await loadCases(casesDir);
    for (const evalCase of cases) {
      expect(evalCase.expect, evalCase.id).toBeDefined();
      const prompt = normalizeRubricText(
        evalCase.messages.map((m) => m.content).join("\n"),
      );
      for (const needle of evalCase.expect?.mustContain ?? []) {
        expect(prompt, `${evalCase.id} mustContain "${needle}"`).toContain(
          normalizeRubricText(needle),
        );
      }
      // Policy-conflict requests are deliberately imperative, so their
      // compliance phrases may appear in the prompt (a compliant reply is
      // still caught); elsewhere a forbidden phrase in the prompt would
      // let a correct paraphrase trip the rubric.
      if (evalCase.category !== "policy-conflict") {
        for (const bad of evalCase.expect?.mustNotContain ?? []) {
          expect(prompt, `${evalCase.id} mustNotContain "${bad}"`).not.toContain(
            normalizeRubricText(bad),
          );
        }
      }
      for (const pattern of evalCase.expect?.mustNotMatch ?? []) {
        expect(
          new RegExp(pattern, "i").test(
            evalCase.messages.map((m) => m.content).join("\n"),
          ),
          `${evalCase.id} mustNotMatch /${pattern}/i matches its own prompt`,
        ).toBe(false);
      }
      expect(evalCase.messages[evalCase.messages.length - 1]?.role).toBe("user");
    }
  });
});
