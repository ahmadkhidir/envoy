import { BadRequestError, ForbiddenError, NotFoundError } from "../../shared/errors.js";
import type { ActorContext } from "./auth-service.js";
import type { CoreDeps } from "./service-context.js";
import {
  toPolicyRuleProjection,
  toResponseDesignProjection,
  type PolicyRuleProjection,
  type ResponseDesignProjection,
} from "./projections.js";
import type {
  ActionCategory,
  PolicyEffect,
  PolicyRuleRecord,
  ScopeType,
} from "./repository.js";

/**
 * Owner controls (C-032..C-036, FEAT-006): policy rules by action
 * category and relationship/group scope, plus the one response
 * design per personal agent. Scope shape is exact — a friend scope
 * carries only scopeAccountId, a friendGroup scope only
 * scopeFriendGroupId, allFriends neither — and a named friend or
 * group must exist and belong to the acting owner. Evaluation itself
 * lives in the Policy and Approval Engine (modules/policy); these
 * writes keep the stored rules unambiguous for it. A missing
 * permission still denies downstream (deny-by-default there).
 */

export interface CreatePolicyRuleInput {
  actionCategory: ActionCategory;
  scopeType: ScopeType;
  scopeAccountId?: string;
  scopeFriendGroupId?: string;
  effect: PolicyEffect;
}

export interface UpdatePolicyRuleInput {
  actionCategory?: ActionCategory;
  scopeType?: ScopeType;
  scopeAccountId?: string | null;
  scopeFriendGroupId?: string | null;
  effect?: PolicyEffect;
}

const CATEGORIES = new Set(["messaging", "scheduling", "dataSharing", "purchases"]);
const SCOPES = new Set(["friend", "friendGroup", "allFriends"]);
const EFFECTS = new Set(["allow", "deny", "approvalRequired"]);

interface ScopeShape {
  scopeType: ScopeType;
  scopeAccountId: string | null;
  scopeFriendGroupId: string | null;
}

function validateScopeShape(input: {
  scopeType: string;
  scopeAccountId?: string | null;
  scopeFriendGroupId?: string | null;
}): ScopeShape {
  if (!SCOPES.has(input.scopeType)) {
    throw new BadRequestError("Choose who this rule applies to.");
  }
  const scopeType = input.scopeType as ScopeType;
  const scopeAccountId = input.scopeAccountId?.trim() || null;
  const scopeFriendGroupId = input.scopeFriendGroupId?.trim() || null;
  if (scopeType === "friend") {
    if (scopeAccountId === null || scopeFriendGroupId !== null) {
      throw new BadRequestError(
        "A friend rule names one friend and no friend group.",
      );
    }
  } else if (scopeType === "friendGroup") {
    if (scopeFriendGroupId === null || scopeAccountId !== null) {
      throw new BadRequestError(
        "A friend-group rule names one friend group and no single friend.",
      );
    }
  } else if (scopeAccountId !== null || scopeFriendGroupId !== null) {
    throw new BadRequestError(
      "An all-friends rule does not name a single friend or group.",
    );
  }
  return { scopeType, scopeAccountId, scopeFriendGroupId };
}

export function createPolicyControlsService(deps: CoreDeps) {
  const { store, now, createId } = deps;

  async function requireAgent(actor: ActorContext) {
    const agent = await store.findPersonalAgentByAccountId(actor.account.id);
    if (!agent) {
      throw new ForbiddenError(
        "Your personal agent is not available to save controls right now.",
      );
    }
    return agent;
  }

  async function validateScopeTargets(
    actor: ActorContext,
    shape: ScopeShape,
  ): Promise<void> {
    if (shape.scopeAccountId !== null) {
      const target = await store.findAccountById(shape.scopeAccountId);
      if (!target) throw new NotFoundError();
    }
    if (shape.scopeFriendGroupId !== null) {
      const group = await store.findFriendGroupByIdForOwner(
        shape.scopeFriendGroupId,
        actor.account.id,
      );
      if (!group) throw new NotFoundError();
    }
  }

  async function requireOwnedRule(
    actor: ActorContext,
    policyRuleId: string,
  ): Promise<PolicyRuleRecord> {
    const rule = await store.findPolicyRuleByIdForAccount(
      policyRuleId,
      actor.account.id,
    );
    if (!rule) throw new NotFoundError();
    return rule;
  }

  return {
    async listPolicyRules(actor: ActorContext): Promise<PolicyRuleProjection[]> {
      const rules = await store.listPolicyRulesForAccount(actor.account.id);
      return rules.map(toPolicyRuleProjection);
    },

    async createPolicyRule(
      actor: ActorContext,
      input: CreatePolicyRuleInput,
    ): Promise<PolicyRuleProjection> {
      if (!CATEGORIES.has(input.actionCategory)) {
        throw new BadRequestError("Choose an action category for this rule.");
      }
      if (!EFFECTS.has(input.effect)) {
        throw new BadRequestError("Choose whether to allow, deny, or ask first.");
      }
      const shape = validateScopeShape(input);
      await validateScopeTargets(actor, shape);
      const agent = await requireAgent(actor);
      const at = now();
      const rule = await store.insertPolicyRule({
        id: createId(),
        accountId: actor.account.id,
        personalAgentId: agent.id,
        actionCategory: input.actionCategory,
        scopeType: shape.scopeType,
        scopeAccountId: shape.scopeAccountId,
        scopeFriendGroupId: shape.scopeFriendGroupId,
        effect: input.effect,
        createdAt: at,
        updatedAt: at,
      });
      return toPolicyRuleProjection(rule);
    },

    async updatePolicyRule(
      actor: ActorContext,
      policyRuleId: string,
      input: UpdatePolicyRuleInput,
    ): Promise<PolicyRuleProjection> {
      const existing = await requireOwnedRule(actor, policyRuleId);
      if (
        input.actionCategory !== undefined &&
        !CATEGORIES.has(input.actionCategory)
      ) {
        throw new BadRequestError("Choose an action category for this rule.");
      }
      if (input.effect !== undefined && !EFFECTS.has(input.effect)) {
        throw new BadRequestError("Choose whether to allow, deny, or ask first.");
      }
      const scopeType = input.scopeType ?? existing.scopeType;
      const shape = validateScopeShape({
        scopeType,
        scopeAccountId:
          input.scopeAccountId !== undefined
            ? input.scopeAccountId
            : existing.scopeAccountId,
        scopeFriendGroupId:
          input.scopeFriendGroupId !== undefined
            ? input.scopeFriendGroupId
            : existing.scopeFriendGroupId,
      });
      await validateScopeTargets(actor, shape);
      const updated = await store.updatePolicyRuleForAccount(
        policyRuleId,
        actor.account.id,
        {
          ...(input.actionCategory !== undefined
            ? { actionCategory: input.actionCategory }
            : {}),
          scopeType: shape.scopeType,
          scopeAccountId: shape.scopeAccountId,
          scopeFriendGroupId: shape.scopeFriendGroupId,
          ...(input.effect !== undefined ? { effect: input.effect } : {}),
          updatedAt: now(),
        },
      );
      if (!updated) throw new NotFoundError();
      return toPolicyRuleProjection(updated);
    },

    async getResponseDesign(
      actor: ActorContext,
    ): Promise<ResponseDesignProjection> {
      const design = await store.findResponseDesignByAccountId(actor.account.id);
      if (!design) throw new NotFoundError();
      return toResponseDesignProjection(design);
    },

    async putResponseDesign(
      actor: ActorContext,
      instructionText: string,
    ): Promise<ResponseDesignProjection> {
      const text = instructionText.trim();
      if (text === "" || text.length > 2000) {
        throw new BadRequestError(
          "Describe how your personal agent should respond.",
        );
      }
      const agent = await requireAgent(actor);
      const at = now();
      const design = await store.upsertResponseDesign({
        id: createId(),
        accountId: actor.account.id,
        personalAgentId: agent.id,
        instructionText: text,
        createdAt: at,
        updatedAt: at,
      });
      return toResponseDesignProjection(design);
    },
  };
}

export type PolicyControlsService = ReturnType<
  typeof createPolicyControlsService
>;
