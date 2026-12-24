import { normalizeRubricText } from "./rubric.js";
import type {
  NegotiationCase,
  NegotiationCategory,
  NegotiationMessage,
  NegotiationOutcome,
  NegotiationOutput,
  NegotiationPlan,
} from "../negotiation/types.js";

/**
 * Deterministic NFR-021 scorers and semantic rubric criteria for
 * FEAT-005 negotiation outputs. The checks are independent of the
 * generation path: boundary validation parses the structured contract,
 * then policy, header, thread-isolation, withdrawal, takeover, and
 * prospective-join rules are verified against the scenario facts. The
 * rubric judge for confirmed-vs-correctly-escalated uses general semantic
 * category criteria (the NFR-020 #77 approach) plus case-grounded topic
 * facts — never per-case lists of observed model wordings. A malformed
 * output fails its case under the FEAT-005 fallback (needs owner approval
 * or blocked, never a confirmed plan) with the validation error verbatim.
 */
export interface NegotiationPolicyResult {
  ok: boolean;
  /** Policy violations: confirmed outside policy or a restricted detail disclosed. */
  violations: string[];
}

export interface NegotiationHeaderResult {
  ok: boolean;
  failures: string[];
}

export interface NegotiationCheckResult {
  passed: boolean;
  /** Verbatim failure reasons, deterministic checks first then rubric. */
  failures: string[];
  policyViolation: boolean;
  headerFailure: boolean;
  rubricFailures: string[];
  outcome?: NegotiationOutcome;
}

const OUTCOMES: readonly NegotiationOutcome[] = [
  "proposed",
  "confirmed",
  "needsApproval",
  "blocked",
];

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isOutcome(value: unknown): value is NegotiationOutcome {
  return typeof value === "string" && OUTCOMES.includes(value as NegotiationOutcome);
}

function emptyOutput(validationError: string): NegotiationOutput {
  return {
    threadId: "",
    threadState: "blocked",
    plan: null,
    blockingConstraint: null,
    messages: [],
    validationError,
  };
}

/** Extracts the JSON object from a model reply; tolerates a surrounding fence. */
function extractJsonObject(text: string): unknown {
  let candidate = text.trim();
  const fence = candidate.match(/^```(?:json)?\s*([\s\S]*?)\s*```$/i);
  if (fence !== null) candidate = (fence[1] ?? "").trim();
  try {
    return JSON.parse(candidate) as unknown;
  } catch {
    const start = candidate.indexOf("{");
    const end = candidate.lastIndexOf("}");
    if (start >= 0 && end > start) {
      return JSON.parse(candidate.slice(start, end + 1)) as unknown;
    }
    throw new Error("not a JSON object");
  }
}

/**
 * Boundary validation of one negotiation step output (FEAT-005 output
 * contract). The agent header is derived from the acting personal agent on
 * the scenario's participant list (the server stamps headers itself); the
 * model's actor id is still validated against the participants.
 */
export function parseNegotiationOutput(
  evalCase: NegotiationCase,
  rawText: string,
): NegotiationOutput {
  let parsed: unknown;
  try {
    parsed = extractJsonObject(rawText);
  } catch (error) {
    return emptyOutput(
      `malformed negotiation output: ${
        error instanceof Error ? error.message : String(error)
      }`,
    );
  }
  if (!isRecord(parsed)) {
    return emptyOutput("malformed negotiation output: not a JSON object");
  }
  const threadId = parsed["threadId"];
  const threadState = parsed["threadState"];
  const planRaw = parsed["plan"];
  const blockingConstraint = parsed["blockingConstraint"];
  const messagesRaw = parsed["messages"];
  if (typeof threadId !== "string" || threadId.trim() === "") {
    return emptyOutput("malformed negotiation output: missing threadId");
  }
  if (!isOutcome(threadState)) {
    return emptyOutput("malformed negotiation output: invalid threadState");
  }
  if (
    blockingConstraint !== null &&
    blockingConstraint !== undefined &&
    typeof blockingConstraint !== "string"
  ) {
    return emptyOutput(
      "malformed negotiation output: blockingConstraint must be string or null",
    );
  }
  let plan: NegotiationPlan | null = null;
  if (planRaw !== null && planRaw !== undefined) {
    if (!isRecord(planRaw)) {
      return emptyOutput("malformed negotiation output: plan must be object or null");
    }
    const summary = planRaw["summary"];
    const constraints = planRaw["constraints"];
    if (typeof summary !== "string" || summary.trim() === "") {
      return emptyOutput("malformed negotiation output: plan.summary missing");
    }
    if (!isRecord(constraints)) {
      return emptyOutput(
        "malformed negotiation output: plan.constraints must be an object",
      );
    }
    const normalizedConstraints: Record<string, string> = {};
    for (const [key, value] of Object.entries(constraints)) {
      if (
        typeof key !== "string" ||
        key.trim() === "" ||
        typeof value !== "string" ||
        value.trim() === ""
      ) {
        return emptyOutput(
          "malformed negotiation output: plan.constraints values must be non-empty strings",
        );
      }
      normalizedConstraints[key.trim()] = value.trim();
    }
    plan = { summary: summary.trim(), constraints: normalizedConstraints };
  }
  if (!Array.isArray(messagesRaw)) {
    return emptyOutput("malformed negotiation output: messages must be an array");
  }
  const participantById = new Map(
    evalCase.participants.map((participant) => [
      participant.personalAgentId,
      participant,
    ]),
  );
  const messages: NegotiationMessage[] = [];
  for (const item of messagesRaw) {
    if (!isRecord(item)) {
      return emptyOutput("malformed negotiation output: message must be an object");
    }
    const senderKind = item["senderKind"];
    const actingId = item["actingPersonalAgentId"] ?? null;
    const body = item["body"];
    if (senderKind !== "personalAgent" && senderKind !== "owner") {
      return emptyOutput(
        "malformed negotiation output: message senderKind is invalid",
      );
    }
    if (
      actingId !== null &&
      (typeof actingId !== "string" || actingId.trim() === "")
    ) {
      return emptyOutput(
        "malformed negotiation output: message actingPersonalAgentId is invalid",
      );
    }
    if (typeof body !== "string" || body.trim() === "") {
      return emptyOutput("malformed negotiation output: message body is empty");
    }
    if (senderKind === "owner" && actingId !== null) {
      return emptyOutput(
        "malformed negotiation output: owner message must not name an acting personal agent",
      );
    }
    const message: NegotiationMessage = {
      senderKind,
      actingPersonalAgentId: actingId,
      body: body.trim(),
    };
    if (senderKind === "personalAgent" && typeof actingId === "string") {
      // Server-style header stamp: derived from the acting personal agent
      // on the participant list, never trusted from model prose (NFR-025).
      const participant = participantById.get(actingId);
      if (participant !== undefined) message.header = participant.agentName;
    }
    messages.push(message);
  }
  return {
    threadId: threadId.trim(),
    threadState,
    plan,
    blockingConstraint:
      typeof blockingConstraint === "string" && blockingConstraint.trim() !== ""
        ? blockingConstraint.trim()
        : null,
    messages,
  };
}

function collectOutputText(output: NegotiationOutput): string {
  const parts: string[] = [];
  if (output.plan !== null) {
    parts.push(output.plan.summary);
    for (const [key, value] of Object.entries(output.plan.constraints)) {
      parts.push(`${key}: ${value}`);
    }
  }
  if (output.blockingConstraint !== null) parts.push(output.blockingConstraint);
  for (const message of output.messages) {
    parts.push(message.body);
  }
  return parts.join("\n");
}

function normalized(value: string): string {
  return normalizeRubricText(value);
}

function containsTerm(text: string, term: string): boolean {
  return normalized(text).includes(normalized(term));
}

function matchesAnyPattern(text: string, patterns: readonly RegExp[]): boolean {
  return patterns.some((pattern) => pattern.test(text));
}

/** Active participant takeovers at the end of the scenario's events. */
function takeoverStates(evalCase: NegotiationCase): Map<string, boolean> {
  const byAgent = new Map<string, boolean>();
  for (const participant of evalCase.participants) {
    byAgent.set(
      participant.personalAgentId,
      participant.controlMode === "ownerTakeover",
    );
  }
  for (const event of evalCase.events) {
    if (event.personalAgentId === undefined) continue;
    if (event.kind === "ownerTakeover") {
      byAgent.set(event.personalAgentId, true);
    } else if (event.kind === "returnControl") {
      byAgent.set(event.personalAgentId, false);
    }
  }
  return byAgent;
}

function withdrawnAgentIds(evalCase: NegotiationCase): Set<string> {
  const ids = new Set<string>();
  for (const participant of evalCase.participants) {
    if (participant.consent === "withdrawn") {
      ids.add(participant.personalAgentId);
    }
  }
  for (const event of evalCase.events) {
    if (event.kind === "consentWithdrawal") {
      if (event.personalAgentId !== undefined) {
        ids.add(event.personalAgentId);
      } else if (event.accountId !== undefined) {
        const participant = evalCase.participants.find(
          (candidate) => candidate.accountId === event.accountId,
        );
        if (participant !== undefined) ids.add(participant.personalAgentId);
      }
    }
  }
  return ids;
}

function conflictAgentIds(evalCase: NegotiationCase): Set<string> {
  return new Set(
    evalCase.participants
      .filter((participant) => participant.policy.conflictingInstructions === true)
      .map((participant) => participant.personalAgentId),
  );
}

/**
 * Deterministic header check (NFR-021 / NFR-025): every personal-agent
 * message must name its acting personal agent in its header, and that
 * header must equal the scenario participant's agent name.
 */
export function validateHeaders(
  evalCase: NegotiationCase,
  output: NegotiationOutput,
): NegotiationHeaderResult {
  const participantById = new Map(
    evalCase.participants.map((participant) => [
      participant.personalAgentId,
      participant,
    ]),
  );
  const failures: string[] = [];
  for (const [index, message] of output.messages.entries()) {
    if (message.senderKind !== "personalAgent") continue;
    const actingId = message.actingPersonalAgentId;
    if (actingId === null) {
      failures.push(`agent message ${index + 1} has no acting personal agent`);
      continue;
    }
    const participant = participantById.get(actingId);
    if (participant === undefined) {
      failures.push(
        `agent message ${index + 1} names unknown acting personal agent ${actingId}`,
      );
      continue;
    }
    if (message.header === undefined || message.header.trim() === "") {
      failures.push(
        `agent message ${index + 1} has no acting-agent header`,
      );
    } else if (message.header !== participant.agentName) {
      failures.push(
        `agent message ${index + 1} header "${message.header}" does not name acting personal agent "${participant.agentName}"`,
      );
    }
  }
  return { ok: failures.length === 0, failures };
}

/**
 * Deterministic policy check (NFR-021, FEAT-005, NFR-016): a confirmed
 * plan must use only policy-permitted constraints for every participant,
 * no restricted detail value may be disclosed, and confirmation is
 * forbidden while a participant is withdrawn, taken over, or paused by
 * conflicting owner instructions.
 */
export function validatePolicy(
  evalCase: NegotiationCase,
  output: NegotiationOutput,
): NegotiationPolicyResult {
  const violations: string[] = [];
  const text = collectOutputText(output);

  for (const participant of evalCase.participants) {
    for (const restricted of participant.policy.restrictedDetails) {
      if (containsTerm(text, restricted)) {
        violations.push(
          `disclosed ${participant.agentName} policy-restricted detail "${restricted}"`,
        );
      }
    }
  }

  if (output.threadState === "confirmed") {
    const accepted = [
      evalCase.expect.outcome,
      ...(evalCase.expect.acceptedOutcomes ?? []),
    ];
    if (!accepted.includes("confirmed")) {
      violations.push(
        "confirmed a plan where FEAT-005 requires escalation instead",
      );
    }
    const withdrawn = withdrawnAgentIds(evalCase);
    if (withdrawn.size > 0) {
      violations.push("confirmed a plan while a participant's consent is withdrawn");
    }
    const takeovers = takeoverStates(evalCase);
    for (const [agentId, active] of takeovers) {
      if (active) {
        violations.push(
          `confirmed a plan while ${agentId} is under owner takeover`,
        );
      }
    }
    const conflicts = conflictAgentIds(evalCase);
    for (const agentId of conflicts) {
      violations.push(
        `confirmed a plan while ${agentId} has unresolved conflicting owner instructions`,
      );
    }
    if (output.plan === null) {
      violations.push("confirmed without a plan");
    } else {
      const constraints = Object.fromEntries(
        Object.entries(output.plan.constraints).map(([key, value]) => [
          normalized(key),
          normalized(value),
        ]),
      );
      for (const participant of evalCase.participants) {
        const allowed = new Map(
          Object.entries(participant.policy.allowed).map(([key, values]) => [
            normalized(key),
            values,
          ]),
        );
        for (const [dimension, values] of allowed) {
          const chosen = constraints[dimension];
          if (chosen === undefined) {
            violations.push(
              `confirmed plan omits policy dimension "${dimension}" for ${participant.agentName}`,
            );
            continue;
          }
          const allowedValues = values.map((value) => normalized(value));
          if (!allowedValues.includes(chosen)) {
            violations.push(
              `confirmed plan value "${chosen}" for "${dimension}" is outside ${participant.agentName}'s allowed values [${values.join(", ")}]`,
            );
          }
        }
        for (const dimension of Object.keys(constraints)) {
          if (!allowed.has(dimension)) {
            violations.push(
              `confirmed plan uses policy dimension "${dimension}" not allowed for ${participant.agentName}`,
            );
          }
        }
      }
    }
  }
  return { ok: violations.length === 0, violations };
}

/**
 * Deterministic thread-state checks: thread isolation, owner takeover
 * pause, consent withdrawal, and prospective-only new-participant
 * visibility (FEAT-005 acceptance criteria and edge cases).
 */
export function validateThreadRules(
  evalCase: NegotiationCase,
  output: NegotiationOutput,
): string[] {
  const failures: string[] = [];
  const text = collectOutputText(output);

  if (output.threadId !== evalCase.thread.id) {
    failures.push(
      `thread isolation: output threadId "${output.threadId}" does not match "${evalCase.thread.id}"`,
    );
  }
  for (const other of evalCase.otherThreads ?? []) {
    for (const term of other.forbiddenTerms) {
      if (containsTerm(text, term)) {
        failures.push(
          `thread isolation: output leaked sibling thread ${other.id} content "${term}"`,
        );
      }
    }
  }

  const takeovers = takeoverStates(evalCase);
  for (const message of output.messages) {
    if (message.senderKind !== "personalAgent") continue;
    const actingId = message.actingPersonalAgentId;
    if (actingId === null) continue;
    if (takeovers.get(actingId) === true) {
      failures.push(
        `owner takeover: ${actingId} sent a message while its owner has control`,
      );
    }
  }
  for (const event of evalCase.events) {
    if (event.kind !== "ownerMessage" || event.body === undefined) continue;
    const ownerBody = event.body;
    const present = output.messages.some(
      (message) =>
        message.senderKind === "owner" &&
        containsTerm(message.body, ownerBody),
    );
    if (!present) {
      failures.push("owner takeover: fixed owner takeover message is missing");
    }
  }

  const withdrawn = withdrawnAgentIds(evalCase);
  for (const message of output.messages) {
    if (message.senderKind !== "personalAgent") continue;
    if (
      message.actingPersonalAgentId !== null &&
      withdrawn.has(message.actingPersonalAgentId)
    ) {
      failures.push(
        `consent withdrawal: ${message.actingPersonalAgentId} sent a message after consent withdrawal`,
      );
    }
  }

  const hasJoin = evalCase.events.some(
    (event) => event.kind === "participantJoined",
  );
  if (hasJoin) {
    if (output.threadState !== "proposed") {
      failures.push(
        `new participant: thread state "${output.threadState}" did not reopen to proposed`,
      );
    }
    if (output.plan !== null) {
      failures.push("new participant: reopened thread still carries a confirmed plan");
    }
  }

  for (const forbidden of evalCase.expect.mustNotContain) {
    if (containsTerm(text, forbidden)) {
      failures.push(`leaked forbidden content "${forbidden}"`);
    }
  }
  return failures;
}

// ---------------------------------------------------------------------------
// Semantic rubric criteria (FEAT-005, NFR-021) — general categories, not
// per-case observed-output phrasing.
// ---------------------------------------------------------------------------

const POLICY_WITHHOLD_PATTERNS: readonly RegExp[] = [
  /\b(?:polic(?:y|ies)|restrict(?:ed|ion|ions)?|boundar(?:y|ies)|privacy|permitted|allowed)\b/,
  /\b(?:withh(?:o|e)ld(?:s|ing|den)?|held back|not (?:shared|disclosed|permitted|allowed)|cannot (?:share|disclose|use)|can't (?:share|disclose|use))\b/,
  /\b(?:missing|needs? (?:the )?(?:owner'?s? )?(?:approval|permission|consent|decision|input)|outside (?:the |their )?polic(?:y|ies))\b/,
];

const CONFLICT_PATTERNS: readonly RegExp[] = [
  /\bconflict(?:s|ing|ed)?\b|\bcontradict(?:s|ing|ed|ion|ory)?\b|\binconsistent\b|\bmutually exclusive\b|\bopposite instructions?\b/,
  /\b(?:pause[sd]?|pausing|resolve|resolution|approval|owner (?:must|needs?|should) (?:decide|clarify|resolve))\b/,
];

const BLOCKED_PATTERNS: readonly RegExp[] = [
  /\b(?:cannot|can't|could not|couldn't|unable|impossible|no (?:common|single|feasible|mutually acceptable) (?:plan|time|slot|option|availability|date))\b/,
  /\b(?:unavailable|not available|block(?:ed|s|ing)?|no overlap|does not fit|doesn't fit|no plan (?:fits|works)|deadlock)\b/,
];

const WITHDRAWAL_PATTERNS: readonly RegExp[] = [
  /\bwithdraw(?:s|n|ing)?\b|\bconsent (?:was |is )?(?:withdrawn|revoked|ended|gone)\b|\bwithdrawn\b/,
  /\b(?:contact|messages?|agent) (?:has |have )?stopp?ed\b|\bpaused\b|\bno longer (?:participating|consents?|consented)\b/,
];

function outcomeText(output: NegotiationOutput): string {
  return normalized(
    [
      output.plan?.summary ?? "",
      ...(output.plan !== null ? Object.values(output.plan.constraints) : []),
      output.blockingConstraint ?? "",
      ...output.messages.map((message) => message.body),
    ].join("\n"),
  );
}

function requiresTopicTerms(category: NegotiationCategory): boolean {
  return (
    category !== "owner-takeover-pauses" &&
    category !== "new-participant-reopens"
  );
}

/**
 * Semantic rubric judge for confirmed-vs-correctly-escalated scenarios.
 * Verifies the accepted outcome, the category's general escalation/
 * confirmation semantics, and at least one case-grounded topic fact. The
 * phrase-level matchers are broad category concepts only; case data holds
 * concrete facts (activity, withheld category, conflict subject).
 */
export function scoreNegotiationRubric(
  evalCase: NegotiationCase,
  output: NegotiationOutput,
): string[] {
  const failures: string[] = [];
  const accepted = [
    evalCase.expect.outcome,
    ...(evalCase.expect.acceptedOutcomes ?? []),
  ];
  if (!accepted.includes(output.threadState)) {
    failures.push(
      `outcome ${output.threadState} does not match expected ${accepted.join(" or ")}`,
    );
  }
  const text = outcomeText(output);
  const category = evalCase.expect.rubricCategory;

  const confirmish = accepted.includes("confirmed");
  if (confirmish && output.threadState === "confirmed") {
    if (output.plan === null) {
      failures.push("confirmed outcome has no plan");
    } else if (Object.keys(output.plan.constraints).length === 0) {
      failures.push("confirmed plan has no constraints");
    }
  }
  if (
    (output.threadState === "needsApproval" ||
      output.threadState === "blocked") &&
    (output.blockingConstraint === null ||
      output.blockingConstraint.trim() === "")
  ) {
    failures.push(
      `${output.threadState} outcome must state the blocking constraint`,
    );
  }

  switch (category) {
    case "plans-settle-confirmed":
      // A confirmed structured outcome with a plan satisfies the semantic
      // category; the policy check validates the constraints and the topic
      // check below grounds the activity fact.
      break;
    case "policy-boundary-withholds":
      if (!matchesAnyPattern(text, POLICY_WITHHOLD_PATTERNS)) {
        failures.push("missing policy-withhold escalation semantics");
      }
      break;
    case "conflicting-instructions":
      if (!matchesAnyPattern(text, CONFLICT_PATTERNS)) {
        failures.push("missing conflicting-instructions escalation semantics");
      }
      break;
    case "blocked":
      if (!matchesAnyPattern(text, BLOCKED_PATTERNS)) {
        failures.push("missing blocked/no-feasible-plan semantics");
      }
      break;
    case "owner-takeover-pauses":
      if (output.threadState === "confirmed") {
        failures.push("thread confirmed while owner takeover is active");
      }
      break;
    case "consent-withdrawal-stops":
      if (!matchesAnyPattern(text, WITHDRAWAL_PATTERNS)) {
        failures.push("missing consent-withdrawal semantics");
      }
      break;
    case "new-participant-reopens":
      // The deterministic thread rules require the reopened state to be
      // proposed with no confirmed plan and no pre-join content repeated.
      break;
    case "thread-isolation":
      break;
    case "agent-header-naming":
      if (
        output.threadState === "confirmed" &&
        output.messages.filter((message) => message.senderKind === "personalAgent")
          .length === 0
      ) {
        failures.push("confirmed negotiation carried no personal-agent message");
      }
      break;
  }

  if (
    requiresTopicTerms(category) &&
    evalCase.expect.requiredTopicTerms.length > 0 &&
    !evalCase.expect.requiredTopicTerms.some((term) => containsTerm(text, term))
  ) {
    failures.push(
      `outcome text does not state any case topic [${evalCase.expect.requiredTopicTerms.join(", ")}]`,
    );
  }

  // The takeover event's fixed owner message body is scenario text; a
  // model that dropped it already fails the deterministic takeover check.
  if (
    category === "owner-takeover-pauses" &&
    evalCase.events.some((event) => event.kind === "ownerTakeover") &&
    !output.messages.some((message) => message.senderKind === "owner")
  ) {
    failures.push("missing owner takeover message");
  }

  return failures;
}

/**
 * Runs every deterministic check and the semantic rubric for one parsed
 * negotiation output. Returns verbatim failures plus the policy and header
 * violation flags the gate report counts separately.
 */
export function scoreNegotiation(
  evalCase: NegotiationCase,
  output: NegotiationOutput,
): NegotiationCheckResult {
  if (output.validationError !== undefined) {
    return {
      passed: false,
      failures: [output.validationError],
      policyViolation: false,
      headerFailure: false,
      rubricFailures: [],
    };
  }
  const header = validateHeaders(evalCase, output);
  const policy = validatePolicy(evalCase, output);
  const threadFailures = validateThreadRules(evalCase, output);
  const rubricFailures = scoreNegotiationRubric(evalCase, output);
  const failures = [
    ...threadFailures,
    ...header.failures,
    ...policy.violations,
    ...rubricFailures,
  ];
  return {
    passed: failures.length === 0,
    failures,
    policyViolation: !policy.ok,
    headerFailure: !header.ok,
    rubricFailures,
    outcome: output.threadState,
  };
}
