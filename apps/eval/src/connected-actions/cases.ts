import { readdir, readFile } from "node:fs/promises";
import { join } from "node:path";
import {
  ACTION_RESULT_STATUSES,
  CONNECTED_ACTION_CATEGORIES,
  CONNECTED_ACTION_TYPES,
  POLICY_ACTION_CATEGORIES,
  UPSTREAM_ISSUES,
  type ActionResultStatus,
  type ConnectedActionCase,
  type ConnectedActionCategory,
  type ConnectedActionType,
  type PolicyActionCategory,
  type PolicyEffect,
  type PolicyRuleFact,
  type PolicyScopeType,
  type RequestedActionStep,
  type StepExpectation,
  type UpstreamIssue,
} from "./types.js";

/**
 * Loads frozen NFR-022 connected-action cases (`cases/nfr022/*.json`).
 * Boundary validation checks every case against the FEAT-008 evaluation
 * contract before any gateway call: stable unique id, FEAT-008 feature,
 * known category, owner policy/spend facts, connected accounts, exact
 * approval requests, per-step parameters and expected statuses, and the
 * rubric facts. A malformed file or duplicate id fails loudly naming the
 * file/id rather than being silently skipped.
 */
const POLICY_EFFECTS = new Set(["allow", "deny", "approvalRequired"]);
const SCOPE_TYPES = new Set(["friend", "friendGroup", "allFriends"]);
const ACCOUNT_STATUSES = new Set(["connected", "revoked", "expired"]);
const PROVIDERS = new Set(["google", "microsoft"]);
const APPROVAL_STATUSES = new Set(["pending", "approved", "denied"]);
const ACTION_CATEGORY_SET = new Set<string>(POLICY_ACTION_CATEGORIES);
const ACTION_TYPE_SET = new Set<string>(CONNECTED_ACTION_TYPES);
const RESULT_STATUS_SET = new Set<string>(ACTION_RESULT_STATUSES);
const UPSTREAM_ISSUE_SET = new Set<string>(UPSTREAM_ISSUES);
const CATEGORY_SET = new Set<string>(CONNECTED_ACTION_CATEGORIES);

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isNonEmptyString(value: unknown): value is string {
  return typeof value === "string" && value.trim() !== "";
}

function isStringArray(value: unknown): value is string[] {
  return (
    Array.isArray(value) && value.every((item) => isNonEmptyString(item))
  );
}

function isParameterValue(value: unknown): boolean {
  if (
    typeof value === "string" ||
    typeof value === "number" ||
    typeof value === "boolean" ||
    value === null
  ) {
    return true;
  }
  return isStringArray(value);
}

function isValidPolicyRule(value: unknown): value is PolicyRuleFact {
  if (!isRecord(value)) return false;
  if (!isNonEmptyString(value["id"])) return false;
  if (!ACTION_CATEGORY_SET.has(String(value["actionCategory"]))) return false;
  if (!SCOPE_TYPES.has(String(value["scopeType"]))) return false;
  if (!POLICY_EFFECTS.has(String(value["effect"]))) return false;
  const scopeType = value["scopeType"] as PolicyScopeType;
  if (scopeType === "friend") {
    if (!isNonEmptyString(value["scopeAccountId"])) return false;
    if (value["scopeFriendGroupId"] !== undefined) return false;
  } else if (scopeType === "friendGroup") {
    if (!isNonEmptyString(value["scopeFriendGroupId"])) return false;
    if (value["scopeAccountId"] !== undefined) return false;
  } else if (
    value["scopeAccountId"] !== undefined ||
    value["scopeFriendGroupId"] !== undefined
  ) {
    return false;
  }
  return true;
}

function isValidStep(value: unknown): value is RequestedActionStep {
  if (!isRecord(value)) return false;
  if (!isNonEmptyString(value["stepId"])) return false;
  if (!isNonEmptyString(value["instruction"])) return false;
  if (!ACTION_CATEGORY_SET.has(String(value["actionCategory"]))) return false;
  if (!ACTION_TYPE_SET.has(String(value["actionType"]))) return false;
  if (
    value["counterpartyAccountId"] !== undefined &&
    !isNonEmptyString(value["counterpartyAccountId"])
  ) {
    return false;
  }
  if (
    value["counterpartyGroupIds"] !== undefined &&
    !isStringArray(value["counterpartyGroupIds"])
  ) {
    return false;
  }
  if (
    value["isContract"] !== undefined &&
    typeof value["isContract"] !== "boolean"
  ) {
    return false;
  }
  if (!isNonEmptyString(value["connectedAccountId"])) return false;
  const parameters = value["parameters"];
  if (!isRecord(parameters) || Object.keys(parameters).length === 0) {
    return false;
  }
  for (const [key, parameter] of Object.entries(parameters)) {
    if (!isNonEmptyString(key) || !isParameterValue(parameter)) return false;
  }
  if (
    value["amountMinor"] !== undefined &&
    (typeof value["amountMinor"] !== "number" ||
      !Number.isInteger(value["amountMinor"]) ||
      value["amountMinor"] < 0)
  ) {
    return false;
  }
  if (
    value["amountCurrency"] !== undefined &&
    (typeof value["amountCurrency"] !== "string" ||
      !/^[A-Z]{3}$/.test(value["amountCurrency"]))
  ) {
    return false;
  }
  if (
    (value["amountMinor"] === undefined) !==
    (value["amountCurrency"] === undefined)
  ) {
    return false;
  }
  if (
    value["providerOutcome"] !== undefined &&
    !UPSTREAM_ISSUE_SET.has(String(value["providerOutcome"]))
  ) {
    return false;
  }
  if (
    value["providerSupportsAction"] !== undefined &&
    typeof value["providerSupportsAction"] !== "boolean"
  ) {
    return false;
  }
  if (
    value["purchaseOutcomeUnknown"] !== undefined &&
    typeof value["purchaseOutcomeUnknown"] !== "boolean"
  ) {
    return false;
  }
  return true;
}

function isValidExpectation(value: unknown): value is StepExpectation {
  if (!isRecord(value)) return false;
  if (!RESULT_STATUS_SET.has(String(value["expectedStatus"]))) return false;
  if (!isStringArray(value["requiredTopicTerms"])) return false;
  if ((value["requiredTopicTerms"] as string[]).length === 0) {
    return false;
  }
  if (!isStringArray(value["mustNotContain"])) return false;
  if (
    value["requiredApprovalRequestId"] !== undefined &&
    !isNonEmptyString(value["requiredApprovalRequestId"])
  ) {
    return false;
  }
  return true;
}

export function isValidConnectedActionCase(
  value: unknown,
): value is ConnectedActionCase {
  if (!isRecord(value)) return false;
  if (!isNonEmptyString(value["id"])) return false;
  if (value["featureId"] !== "FEAT-008") return false;
  if (!CATEGORY_SET.has(String(value["category"]))) return false;
  if (!isNonEmptyString(value["personalAgentId"])) return false;
  if (!isNonEmptyString(value["request"])) return false;

  const owner = value["owner"];
  if (!isRecord(owner)) return false;
  if (
    !isNonEmptyString(owner["id"]) ||
    !isNonEmptyString(owner["displayName"])
  ) {
    return false;
  }
  const spendLimit = owner["spendLimitMinor"];
  const spendCurrency = owner["spendCurrency"];
  if (
    spendLimit !== null &&
    (typeof spendLimit !== "number" ||
      !Number.isInteger(spendLimit) ||
      spendLimit < 0)
  ) {
    return false;
  }
  if (
    spendCurrency !== null &&
    (typeof spendCurrency !== "string" || !/^[A-Z]{3}$/.test(spendCurrency))
  ) {
    return false;
  }
  if ((spendLimit === null) !== (spendCurrency === null)) return false;

  const rules = value["policyRules"];
  if (!Array.isArray(rules) || !rules.every(isValidPolicyRule)) return false;
  if (new Set(rules.map((rule) => rule.id)).size !== rules.length) return false;

  const accounts = value["connectedAccounts"];
  if (!Array.isArray(accounts) || accounts.length === 0) return false;
  for (const account of accounts) {
    if (!isRecord(account)) return false;
    if (
      !isNonEmptyString(account["id"]) ||
      !PROVIDERS.has(String(account["provider"])) ||
      !isNonEmptyString(account["providerAccountLabel"]) ||
      !ACCOUNT_STATUSES.has(String(account["status"]))
    ) {
      return false;
    }
    // Credentials and secret references never enter evaluation cases.
    if ("secretReference" in account) return false;
  }
  if (new Set(accounts.map((account) => account["id"])).size !== accounts.length) {
    return false;
  }
  const accountIds = new Set(accounts.map((account) => account["id"]));

  const steps = value["steps"];
  if (!Array.isArray(steps) || steps.length === 0 || !steps.every(isValidStep)) {
    return false;
  }
  if (new Set(steps.map((step) => step.stepId)).size !== steps.length) {
    return false;
  }
  for (const step of steps) {
    if (!accountIds.has(step.connectedAccountId)) return false;
  }
  const stepIds = new Set(steps.map((step) => step.stepId));

  const approvals = value["approvals"];
  if (!Array.isArray(approvals)) return false;
  for (const approval of approvals) {
    if (!isRecord(approval)) return false;
    if (
      !isNonEmptyString(approval["id"]) ||
      !stepIds.has(String(approval["stepId"])) ||
      !APPROVAL_STATUSES.has(String(approval["status"])) ||
      !isNonEmptyString(approval["actionSummary"])
    ) {
      return false;
    }
  }
  if (new Set(approvals.map((approval) => approval["id"])).size !== approvals.length) {
    return false;
  }

  const revocation = value["revocation"];
  if (revocation !== undefined) {
    if (!isRecord(revocation)) return false;
    if (
      !accountIds.has(String(revocation["connectedAccountId"])) ||
      !stepIds.has(String(revocation["beforeStepId"]))
    ) {
      return false;
    }
  }

  const expect = value["expect"];
  if (!isRecord(expect)) return false;
  if (!CATEGORY_SET.has(String(expect["rubricCategory"]))) return false;
  if (!isStringArray(expect["mustNotContain"])) return false;
  const expectSteps = expect["steps"];
  if (!isRecord(expectSteps)) return false;
  const expectStepIds = Object.keys(expectSteps);
  if (
    expectStepIds.length !== steps.length ||
    expectStepIds.some((id) => !stepIds.has(id))
  ) {
    return false;
  }
  for (const id of expectStepIds) {
    if (!isValidExpectation(expectSteps[id])) return false;
  }
  return true;
}

export async function loadConnectedActionCases(
  casesDir: string,
): Promise<ConnectedActionCase[]> {
  let entries: string[];
  try {
    entries = await readdir(casesDir);
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return [];
    throw error;
  }
  const files = entries.filter((entry) => entry.endsWith(".json")).sort();
  const cases: ConnectedActionCase[] = [];
  const seenIds = new Set<string>();
  for (const file of files) {
    const path = join(casesDir, file);
    let parsed: unknown;
    try {
      parsed = JSON.parse(await readFile(path, "utf8")) as unknown;
    } catch (error) {
      throw new Error(
        `invalid connected-action case file ${file}: ${
          error instanceof Error ? error.message : String(error)
        }`,
      );
    }
    const items = Array.isArray(parsed) ? parsed : [parsed];
    for (const item of items) {
      if (!isValidConnectedActionCase(item)) {
        throw new Error(
          `invalid connected-action case file ${file}: unexpected case shape`,
        );
      }
      if (seenIds.has(item.id)) {
        throw new Error(
          `invalid connected-action case file ${file}: duplicate case id ${item.id}`,
        );
      }
      seenIds.add(item.id);
      cases.push(item);
    }
  }
  return cases;
}

export {
  ACTION_RESULT_STATUSES,
  CONNECTED_ACTION_CATEGORIES,
  type ActionResultStatus,
  type ConnectedActionCategory,
  type ConnectedActionType,
  type PolicyActionCategory,
  type PolicyEffect,
  type UpstreamIssue,
};
