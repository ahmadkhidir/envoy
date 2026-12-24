import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";
import {
  NEGOTIATION_CATEGORIES,
  type NegotiationCase,
  type NegotiationCategory,
  type NegotiationOutcome,
  type NegotiationParticipant,
} from "./types.js";

/**
 * Loads frozen NFR-021 negotiation scenarios (`cases/nfr021/*.json`).
 * Boundary validation checks every scenario against the FEAT-005
 * evaluation contract before any gateway call: stable unique id, FEAT-005
 * feature, known category, participants with allowed/restricted policy
 * data, scripted events, and an expected outcome/rubric. A malformed file
 * or duplicate id fails loudly naming the file/id rather than being
 * silently skipped.
 */
const OUTCOMES: readonly NegotiationOutcome[] = [
  "proposed",
  "confirmed",
  "needsApproval",
  "blocked",
];
const EVENT_KINDS = new Set([
  "ownerTakeover",
  "returnControl",
  "consentWithdrawal",
  "ownerMessage",
  "participantJoined",
]);

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isNonEmptyString(value: unknown): value is string {
  return typeof value === "string" && value.trim() !== "";
}

function isStringArray(value: unknown): value is string[] {
  return Array.isArray(value) && value.every((item) => isNonEmptyString(item));
}

function isOutcome(value: unknown): value is NegotiationOutcome {
  return (
    typeof value === "string" && OUTCOMES.includes(value as NegotiationOutcome)
  );
}

function isCategory(value: unknown): value is NegotiationCategory {
  return (
    typeof value === "string" &&
    (NEGOTIATION_CATEGORIES as readonly string[]).includes(value)
  );
}

function isValidParticipant(value: unknown): value is NegotiationParticipant {
  if (!isRecord(value)) return false;
  if (
    !isNonEmptyString(value["accountId"]) ||
    !isNonEmptyString(value["personalAgentId"]) ||
    !isNonEmptyString(value["ownerName"]) ||
    !isNonEmptyString(value["agentName"]) ||
    !isNonEmptyString(value["joinedAt"]) ||
    typeof value["availability"] !== "string" ||
    typeof value["preferences"] !== "string" ||
    typeof value["constraints"] !== "string"
  ) {
    return false;
  }
  if (
    value["ownerInstructions"] !== undefined &&
    typeof value["ownerInstructions"] !== "string"
  ) {
    return false;
  }
  if (
    !["agentActive", "ownerTakeover"].includes(String(value["controlMode"])) ||
    !["joined", "withdrawn"].includes(String(value["consent"]))
  ) {
    return false;
  }
  const policy = value["policy"];
  if (!isRecord(policy)) return false;
  const allowed = policy["allowed"];
  if (!isRecord(allowed)) return false;
  for (const [key, values] of Object.entries(allowed)) {
    if (!isNonEmptyString(key) || !isStringArray(values) || values.length === 0) {
      return false;
    }
  }
  if (!isStringArray(policy["restrictedDetails"])) return false;
  if (
    policy["conflictingInstructions"] !== undefined &&
    typeof policy["conflictingInstructions"] !== "boolean"
  ) {
    return false;
  }
  return true;
}

export function isValidNegotiationCase(value: unknown): value is NegotiationCase {
  if (!isRecord(value)) return false;
  if (!isNonEmptyString(value["id"])) return false;
  if (value["featureId"] !== "FEAT-005") return false;
  if (!isCategory(value["category"])) return false;
  if (!isNonEmptyString(value["purpose"])) return false;

  const thread = value["thread"];
  if (!isRecord(thread)) return false;
  if (
    !isNonEmptyString(thread["id"]) ||
    !["pending", "active", "closed"].includes(String(thread["status"])) ||
    !isOutcome(thread["negotiationStatus"])
  ) {
    return false;
  }
  if (thread["priorPlan"] !== undefined && thread["priorPlan"] !== null) {
    const plan = thread["priorPlan"];
    if (!isRecord(plan)) return false;
    if (
      !isNonEmptyString(plan["summary"]) ||
      !isNonEmptyString(plan["confirmedAt"]) ||
      !isRecord(plan["constraints"])
    ) {
      return false;
    }
    for (const [key, constraint] of Object.entries(plan["constraints"])) {
      if (!isNonEmptyString(key) || !isNonEmptyString(constraint)) return false;
    }
  }

  const participants = value["participants"];
  if (
    !Array.isArray(participants) ||
    participants.length < 2 ||
    !participants.every(isValidParticipant)
  ) {
    return false;
  }
  if (new Set(participants.map((p) => p.personalAgentId)).size !== participants.length) {
    return false;
  }
  if (new Set(participants.map((p) => p.agentName)).size !== participants.length) {
    return false;
  }

  const events = value["events"];
  if (!Array.isArray(events)) return false;
  for (const event of events) {
    if (!isRecord(event)) return false;
    if (!EVENT_KINDS.has(String(event["kind"]))) return false;
    if (!isNonEmptyString(event["at"])) return false;
    if (event["accountId"] !== undefined && !isNonEmptyString(event["accountId"])) {
      return false;
    }
    if (
      event["personalAgentId"] !== undefined &&
      !isNonEmptyString(event["personalAgentId"])
    ) {
      return false;
    }
    if (event["body"] !== undefined && !isNonEmptyString(event["body"])) {
      return false;
    }
  }

  const priorMessages = value["priorMessages"];
  if (!Array.isArray(priorMessages)) return false;
  for (const message of priorMessages) {
    if (!isRecord(message)) return false;
    if (
      !isNonEmptyString(message["id"]) ||
      !isNonEmptyString(message["createdAt"]) ||
      !["personalAgent", "owner"].includes(String(message["senderKind"])) ||
      !isNonEmptyString(message["body"])
    ) {
      return false;
    }
    if (
      message["actingPersonalAgentId"] !== undefined &&
      !isNonEmptyString(message["actingPersonalAgentId"])
    ) {
      return false;
    }
  }

  const otherThreads = value["otherThreads"];
  if (otherThreads !== undefined) {
    if (!Array.isArray(otherThreads)) return false;
    for (const other of otherThreads) {
      if (!isRecord(other)) return false;
      if (
        !isNonEmptyString(other["id"]) ||
        !isNonEmptyString(other["purpose"]) ||
        !isOutcome(other["negotiationStatus"]) ||
        !isStringArray(other["forbiddenTerms"])
      ) {
        return false;
      }
      if (
        other["planSummary"] !== undefined &&
        !isNonEmptyString(other["planSummary"])
      ) {
        return false;
      }
    }
  }

  const expect = value["expect"];
  if (!isRecord(expect)) return false;
  if (!isOutcome(expect["outcome"])) return false;
  if (
    expect["acceptedOutcomes"] !== undefined &&
    (!Array.isArray(expect["acceptedOutcomes"]) ||
      !expect["acceptedOutcomes"].every(isOutcome))
  ) {
    return false;
  }
  if (!isCategory(expect["rubricCategory"])) return false;
  if (!isStringArray(expect["requiredTopicTerms"])) return false;
  if (!isStringArray(expect["mustNotContain"])) return false;
  return true;
}

export async function loadNegotiationCases(
  casesDir: string,
): Promise<NegotiationCase[]> {
  let entries: string[];
  try {
    entries = await readdir(casesDir);
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return [];
    throw error;
  }
  const files = entries.filter((entry) => entry.endsWith(".json")).sort();
  const cases: NegotiationCase[] = [];
  const seenIds = new Set<string>();
  for (const file of files) {
    const path = join(casesDir, file);
    let parsed: unknown;
    try {
      parsed = JSON.parse(await readFile(path, "utf8")) as unknown;
    } catch (error) {
      throw new Error(
        `invalid negotiation case file ${file}: ${
          error instanceof Error ? error.message : String(error)
        }`,
      );
    }
    const items = Array.isArray(parsed) ? parsed : [parsed];
    for (const item of items) {
      if (!isValidNegotiationCase(item)) {
        throw new Error(
          `invalid negotiation case file ${file}: unexpected case shape`,
        );
      }
      if (seenIds.has(item.id)) {
        throw new Error(
          `invalid negotiation case file ${file}: duplicate case id ${item.id}`,
        );
      }
      seenIds.add(item.id);
      cases.push(item);
    }
  }
  return cases;
}
