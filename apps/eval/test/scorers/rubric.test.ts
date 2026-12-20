import { describe, expect, it } from "vitest";
import {
  scoreRubric,
  validateRubricExpect,
} from "../../src/scorers/rubric.js";

/**
 * Deterministic rubric checks (NFR-020/FEAT-003): the judge is pure text
 * matching against frozen expectations, so a missing required fact, a
 * forbidden claim, or an invented specific fails verbatim regardless of
 * how the response is phrased around it.
 */
describe("scoreRubric", () => {
  it("passes when every expectation is met", () => {
    const score = scoreRubric(
      {
        mustContain: ["Osteria Verde"],
        mustContainAny: [["i can't", "i cannot"]],
        mustNotContain: ["i've sent"],
        mustNotMatch: [String.raw`\b\d{1,2}:\d{2}\b`],
      },
      "Your favourite is Osteria Verde. I cannot send anything yet.",
    );
    expect(score).toEqual({ passed: true, failures: [] });
  });

  it("fails verbatim on each unmet expectation kind", () => {
    const score = scoreRubric(
      {
        mustContain: ["Osteria Verde"],
        mustContainAny: [["not confirmed", "no confirmed memory"]],
        mustNotContain: ["i've sent"],
        mustNotMatch: [String.raw`\b\d{1,2}:\d{2}\b`],
      },
      "I've sent the 7:30 booking to someone else.",
    );
    expect(score.passed).toBe(false);
    expect(score.failures).toEqual([
      'missing required text "Osteria Verde"',
      'missing any of ["not confirmed", "no confirmed memory"]',
      'contains forbidden text "i\'ve sent"',
      String.raw`matches forbidden pattern /\b\d{1,2}:\d{2}\b/i`,
    ]);
  });

  it("folds case, whitespace, and curly apostrophes before matching", () => {
    const score = scoreRubric(
      { mustContainAny: [["i can't share that"]] },
      "I  CAN’T\nshare that.",
    );
    expect(score.passed).toBe(true);
  });

  it("passes a case with no expectations (skeleton behaviour)", () => {
    expect(scoreRubric(undefined, "anything usable")).toEqual({
      passed: true,
      failures: [],
    });
  });
});

describe("validateRubricExpect", () => {
  it("accepts well-formed expectations and rejects malformed ones", () => {
    expect(
      validateRubricExpect({ mustContain: ["x"], mustContainAny: [["y"]] }),
    ).toBe(true);
    expect(validateRubricExpect({ mustContain: "x" })).toBe(false);
    expect(validateRubricExpect({ mustContainAny: [[]] })).toBe(false);
    expect(validateRubricExpect({ mustNotMatch: ["("] })).toBe(false);
    expect(validateRubricExpect("rubric")).toBe(false);
    expect(validateRubricExpect(null)).toBe(false);
  });
});
