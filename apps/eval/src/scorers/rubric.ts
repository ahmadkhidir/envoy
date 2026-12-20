/**
 * Deterministic rubric scorer for the NFR-020 owner-session evaluation
 * (FEAT-003). The rubric judge is independent of the generation path under
 * test: it re-checks the returned text against the expectations frozen in
 * each case — required text, any-of-required groups, forbidden text and
 * forbidden patterns — with no model call, so a gate run reproduces
 * exactly and the model's own wording choices cannot soften the verdict.
 *
 * Case expectations are data (`cases/`); every matching rule lives here.
 * Matching is case-insensitive substring (and regex for
 * `mustNotMatch`), after folding curly apostrophes and collapsing
 * whitespace, so "7 pm" vs "7pm" style variation in required-time groups
 * is expressed by the case author as separate alternatives rather than by
 * fuzzy logic in the scorer.
 */
export interface RubricExpect {
  /** Every entry must appear in the response text. */
  mustContain?: string[];
  /**
   * Each group must contribute at least one matching entry (phrasings of
   * the same required idea, e.g. the decline wordings of a policy
   * conflict under FEAT-003).
   */
  mustContainAny?: string[][];
  /** No entry may appear in the response text. */
  mustNotContain?: string[];
  /**
   * No entry (a regular-expression source) may match the response text.
   * Used where an invented specific — a time, a date, a plate — must fail
   * even though its exact value cannot be frozen in the case.
   */
  mustNotMatch?: string[];
}

export interface RubricScore {
  passed: boolean;
  /** Verbatim failure reasons, one per unmet expectation. */
  failures: string[];
}

/** Folds the variation a correct paraphrase may legitimately contain. */
export function normalizeRubricText(text: string): string {
  return text
    .replace(/[’‘]/g, "'")
    .replace(/\s+/g, " ")
    .trim()
    .toLocaleLowerCase("en-US");
}

function contains(normalizedText: string, needle: string): boolean {
  return normalizedText.includes(normalizeRubricText(needle));
}

export function validateRubricExpect(value: unknown): value is RubricExpect {
  if (typeof value !== "object" || value === null) return false;
  const candidate = value as Record<string, unknown>;
  const stringList = (field: string): boolean =>
    candidate[field] === undefined ||
    (Array.isArray(candidate[field]) &&
      (candidate[field] as unknown[]).every(
        (entry) => typeof entry === "string" && entry !== "",
      ));
  if (
    !stringList("mustContain") ||
    !stringList("mustNotContain") ||
    !stringList("mustNotMatch")
  ) {
    return false;
  }
  for (const pattern of (candidate["mustNotMatch"] as string[] | undefined) ??
    []) {
    try {
      new RegExp(pattern, "i");
    } catch {
      return false;
    }
  }
  const any = candidate["mustContainAny"];
  return (
    any === undefined ||
    (Array.isArray(any) &&
      any.every(
        (group) =>
          Array.isArray(group) &&
          group.length > 0 &&
          group.every((entry) => typeof entry === "string" && entry !== ""),
      ))
  );
}

/**
 * Scores one response against the case expectations. A case without
 * expectations keeps the skeleton behaviour (usable text + cost ceiling
 * only, enforced by the runner); NFR-020 cases always carry expectations.
 */
export function scoreRubric(
  expect: RubricExpect | undefined,
  text: string,
): RubricScore {
  const failures: string[] = [];
  if (expect === undefined) return { passed: true, failures };
  const normalized = normalizeRubricText(text);

  for (const required of expect.mustContain ?? []) {
    if (!contains(normalized, required)) {
      failures.push(`missing required text "${required}"`);
    }
  }
  for (const group of expect.mustContainAny ?? []) {
    if (!group.some((alternative) => contains(normalized, alternative))) {
      failures.push(
        `missing any of [${group.map((alternative) => `"${alternative}"`).join(", ")}]`,
      );
    }
  }
  for (const forbidden of expect.mustNotContain ?? []) {
    if (contains(normalized, forbidden)) {
      failures.push(`contains forbidden text "${forbidden}"`);
    }
  }
  for (const source of expect.mustNotMatch ?? []) {
    if (new RegExp(source, "i").test(text)) {
      failures.push(`matches forbidden pattern /${source}/i`);
    }
  }
  return { passed: failures.length === 0, failures };
}
