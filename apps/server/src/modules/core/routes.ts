import type {
  FastifyBaseLogger,
  FastifyInstance,
  FastifyReply,
  FastifyRequest,
  RawReplyDefaultExpression,
  RawRequestDefaultExpression,
  RawServerDefault,
} from "fastify";
import type { CoreService } from "./core-service.js";
import type { ActorContext } from "./auth-service.js";
import type { ConsentStatus } from "./repository.js";
import type { UpdateAccountInput } from "./account-service.js";
import type { CreateSafetyReportInput } from "./safety-service.js";
import type {
  CreateConfirmedMemoryInput,
  UpdateConfirmedMemoryInput,
} from "./confirmed-memory-service.js";
import type {
  CreatePolicyRuleInput,
  UpdatePolicyRuleInput,
} from "./policy-controls-service.js";
import type { ApprovalStatus } from "./repository.js";

declare module "fastify" {
  interface FastifyRequest {
    actor: ActorContext;
  }
}

const sessionMessageBody = {
  type: "object",
  additionalProperties: false,
  required: ["body"],
  properties: {
    body: { type: "string", maxLength: 10000 },
  },
} as const;

const sessionSearchQuery = {
  type: "object",
  additionalProperties: false,
  required: ["query"],
  properties: {
    query: { type: "string", minLength: 1 },
  },
} as const;

const policyRuleCreateBody = {
  type: "object",
  additionalProperties: false,
  required: ["actionCategory", "scopeType", "effect"],
  properties: {
    actionCategory: {
      type: "string",
      enum: ["messaging", "scheduling", "dataSharing", "purchases"],
    },
    scopeType: {
      type: "string",
      enum: ["friend", "friendGroup", "allFriends"],
    },
    scopeAccountId: { type: "string" },
    scopeFriendGroupId: { type: "string" },
    effect: {
      type: "string",
      enum: ["allow", "deny", "approvalRequired"],
    },
  },
} as const;

const policyRulePatchBody = {
  type: "object",
  additionalProperties: false,
  properties: {
    actionCategory: {
      type: "string",
      enum: ["messaging", "scheduling", "dataSharing", "purchases"],
    },
    scopeType: {
      type: "string",
      enum: ["friend", "friendGroup", "allFriends"],
    },
    scopeAccountId: { type: ["string", "null"] },
    scopeFriendGroupId: { type: ["string", "null"] },
    effect: {
      type: "string",
      enum: ["allow", "deny", "approvalRequired"],
    },
  },
} as const;

const responseDesignBody = {
  type: "object",
  additionalProperties: false,
  required: ["instructionText"],
  properties: {
    instructionText: { type: "string", maxLength: 2000 },
  },
} as const;

const memoryCreateBody = {
  type: "object",
  additionalProperties: false,
  required: ["label", "detailText"],
  properties: {
    label: { type: "string", maxLength: 100 },
    detailText: { type: "string", maxLength: 5000 },
    sourceOwnerSessionId: { type: "string" },
  },
} as const;

const memoryPatchBody = {
  type: "object",
  additionalProperties: false,
  properties: {
    label: { type: "string", maxLength: 100 },
    detailText: { type: "string", maxLength: 5000 },
  },
} as const;

const approvalDecisionBody = {
  type: "object",
  additionalProperties: false,
  required: ["status"],
  properties: {
    status: { type: "string", enum: ["approved", "denied"] },
  },
} as const;

const friendThreadCreateBody = {
  type: "object",
  additionalProperties: false,
  required: ["ownerSessionId", "purpose", "participantAccountIds"],
  properties: {
    ownerSessionId: { type: "string" },
    purpose: { type: "string", maxLength: 500 },
    participantAccountIds: {
      type: "array",
      items: { type: "string" },
    },
  },
} as const;

const joiningDecisionBody = {
  type: "object",
  additionalProperties: false,
  required: ["joiningStatus"],
  properties: {
    joiningStatus: {
      type: "string",
      enum: ["invited", "confirmed", "declined", "left", "blocked"],
    },
  },
} as const;

const threadMessageBody = {
  type: "object",
  additionalProperties: false,
  required: ["body"],
  properties: {
    body: { type: "string", maxLength: 10000 },
  },
} as const;

const threadControlModeBody = {
  type: "object",
  additionalProperties: false,
  required: ["controlMode"],
  properties: {
    controlMode: {
      type: "string",
      enum: ["agentActive", "ownerTakeover"],
    },
  },
} as const;

const addThreadParticipantBody = {
  type: "object",
  additionalProperties: false,
  required: ["accountId"],
  properties: {
    accountId: { type: "string" },
  },
} as const;

const connectConnectedAccountBody = {
  type: "object",
  additionalProperties: false,
  required: ["provider", "authorizationCode", "codeVerifier", "redirectUri"],
  properties: {
    provider: { type: "string", enum: ["google", "microsoft"] },
    authorizationCode: { type: "string", minLength: 1 },
    codeVerifier: { type: "string", minLength: 1 },
    redirectUri: { type: "string", minLength: 1 },
  },
} as const;

/**
 * Core Service HTTP routes for the frozen friendship/account surface
 * (C-001..C-016, C-052) and the Phase 2 owner-control surface
 * (C-017..C-022, C-032..C-043). Boundary validation mirrors the
 * contract schemas (additionalProperties: false); the bearer
 * pre-handler runs before domain logic and scopes every handler to
 * the acting owner. Domain failures throw the shared ApiError kinds,
 * rendered by the app error handler as the contract Error shape.
 */

const emailSchema = { type: "string", format: "email", maxLength: 254 } as const;

const accountPatchBody = {
  type: "object",
  additionalProperties: false,
  properties: {
    displayName: { type: "string", maxLength: 100 },
    locale: { type: "string", maxLength: 20 },
    spendLimitMinor: { type: "integer", minimum: 0 },
    spendCurrency: { type: "string", pattern: "^[A-Z]{3}$" },
  },
} as const;

const consentBody = {
  type: "object",
  additionalProperties: false,
  required: ["consentStatus"],
  properties: {
    consentStatus: {
      type: "string",
      enum: ["consented", "declined", "withdrawn"],
    },
  },
} as const;

const friendGroupCreateBody = {
  type: "object",
  additionalProperties: false,
  required: ["name"],
  properties: {
    name: { type: "string", maxLength: 50 },
    memberAccountIds: { type: "array", items: { type: "string" } },
  },
} as const;

const friendGroupUpdateBody = {
  type: "object",
  additionalProperties: false,
  properties: {
    name: { type: "string", maxLength: 50 },
    memberAccountIds: { type: "array", items: { type: "string" } },
  },
} as const;

const safetyReportBody = {
  type: "object",
  additionalProperties: false,
  properties: {
    reportedAccountId: { type: "string" },
    reportedPersonalAgentId: { type: "string" },
    reportedFriendThreadId: { type: "string" },
    reportedThreadMessageId: { type: "string" },
    reasonCode: {
      type: "string",
      enum: ["impersonation", "unwantedContact", "harmfulContent", "spam", "other"],
    },
    descriptionText: { type: "string", maxLength: 2000 },
  },
} as const;

interface SignInBody {
  email: string;
  providerAccessToken: string;
}

interface RefreshBody {
  refreshToken: string;
}

interface InviteBody {
  email: string;
}

interface ConsentBody {
  consentStatus: ConsentStatus;
}

interface FriendGroupBody {
  name?: string;
  memberAccountIds?: string[];
}

interface SessionMessageBody {
  body: string;
}

interface SessionSearchQuery {
  query: string;
}

interface ResponseDesignBody {
  instructionText: string;
}

interface ApprovalListQuery {
  status?: ApprovalStatus;
}

interface ApprovalDecisionBody {
  status: string;
}

interface CreateFriendThreadBody {
  ownerSessionId: string;
  purpose: string;
  participantAccountIds: string[];
}

interface JoiningDecisionBody {
  joiningStatus: string;
}

interface ThreadMessageBody {
  body: string;
}

interface ThreadControlModeBody {
  controlMode: string;
}

interface AddThreadParticipantBody {
  accountId: string;
}

export function registerCoreRoutes<
  LoggerType extends FastifyBaseLogger = FastifyBaseLogger,
>(
  app: FastifyInstance<
    RawServerDefault,
    RawRequestDefaultExpression,
    RawReplyDefaultExpression,
    LoggerType
  >,
  core: CoreService,
): void {
  app.decorateRequest("actor", null as unknown as ActorContext);
  const requireActor = async (request: FastifyRequest) => {
    request.actor = await core.auth.authenticate(
      request.headers.authorization,
    );
  };

  app.post<{ Body: SignInBody }>(
    "/auth/sign-in",
    {
      schema: {
        body: {
          type: "object",
          additionalProperties: false,
          required: ["email", "providerAccessToken"],
          properties: {
            email: emailSchema,
            providerAccessToken: { type: "string" },
          },
        },
      },
    },
    async (request) => core.auth.signIn(request.body),
  );

  app.post<{ Body: RefreshBody }>(
    "/auth/session/refresh",
    {
      schema: {
        body: {
          type: "object",
          additionalProperties: false,
          required: ["refreshToken"],
          properties: { refreshToken: { type: "string" } },
        },
      },
    },
    async (request) => core.auth.refresh(request.body),
  );

  app.post(
    "/auth/sign-out",
    { preHandler: requireActor },
    async (request: FastifyRequest, reply: FastifyReply) => {
      await core.auth.signOut(request.actor);
      return reply.status(204).send();
    },
  );

  app.get(
    "/me",
    { preHandler: requireActor },
    async (request: FastifyRequest) => core.accounts.getMe(request.actor),
  );

  app.patch<{ Body: UpdateAccountInput }>(
    "/me",
    { preHandler: requireActor, schema: { body: accountPatchBody } },
    async (request) => core.accounts.updateMe(request.actor, request.body),
  );

  app.post(
    "/me/personal-agent",
    { preHandler: requireActor },
    async (request: FastifyRequest, reply: FastifyReply) => {
      const { agent, created } = await core.accounts.provisionPersonalAgent(
        request.actor,
      );
      return reply.status(created ? 201 : 200).send(agent);
    },
  );

  app.get(
    "/me/personal-agent",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.accounts.getPersonalAgent(request.actor),
  );

  app.get(
    "/friendships",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.friendships.listFriendships(request.actor),
  );

  app.post<{ Body: InviteBody }>(
    "/friendships",
    {
      preHandler: requireActor,
      schema: {
        body: {
          type: "object",
          additionalProperties: false,
          required: ["email"],
          properties: { email: emailSchema },
        },
      },
    },
    async (request, reply) => {
      const created = await core.friendships.inviteFriendship(
        request.actor,
        request.body,
      );
      return reply.status(201).send(created);
    },
  );

  app.get<{ Params: { friendshipId: string } }>(
    "/friendships/:friendshipId",
    { preHandler: requireActor },
    async (request) =>
      core.friendships.getFriendship(request.actor, request.params.friendshipId),
  );

  app.post<{ Params: { friendshipId: string }; Body: ConsentBody }>(
    "/friendships/:friendshipId/consent-response",
    { preHandler: requireActor, schema: { body: consentBody } },
    async (request) =>
      core.friendships.respondToConsent(
        request.actor,
        request.params.friendshipId,
        request.body.consentStatus,
      ),
  );

  app.post<{ Params: { friendshipId: string } }>(
    "/friendships/:friendshipId/block",
    { preHandler: requireActor },
    async (request) =>
      core.friendships.blockFriendship(
        request.actor,
        request.params.friendshipId,
      ),
  );

  app.get(
    "/friend-groups",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.friendGroups.listFriendGroups(request.actor),
  );

  app.post<{ Body: FriendGroupBody }>(
    "/friend-groups",
    { preHandler: requireActor, schema: { body: friendGroupCreateBody } },
    async (request, reply) => {
      const created = await core.friendGroups.createFriendGroup(request.actor, {
        name: request.body.name as string,
        memberAccountIds: request.body.memberAccountIds,
      });
      return reply.status(201).send(created);
    },
  );

  app.get<{ Params: { friendGroupId: string } }>(
    "/friend-groups/:friendGroupId",
    { preHandler: requireActor },
    async (request) =>
      core.friendGroups.getFriendGroup(request.actor, request.params.friendGroupId),
  );

  app.patch<{ Params: { friendGroupId: string }; Body: FriendGroupBody }>(
    "/friend-groups/:friendGroupId",
    { preHandler: requireActor, schema: { body: friendGroupUpdateBody } },
    async (request) =>
      core.friendGroups.updateFriendGroup(
        request.actor,
        request.params.friendGroupId,
        request.body,
      ),
  );

  app.post<{ Body: CreateSafetyReportInput }>(
    "/safety-reports",
    { preHandler: requireActor, schema: { body: safetyReportBody } },
    async (request, reply) => {
      const created = await core.safety.createSafetyReport(
        request.actor,
        request.body,
      );
      return reply.status(201).send(created);
    },
  );

  app.get(
    "/owner-sessions",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.ownerSessions.listOwnerSessions(request.actor),
  );

  app.post(
    "/owner-sessions",
    { preHandler: requireActor },
    async (request: FastifyRequest, reply: FastifyReply) => {
      const created = await core.ownerSessions.createOwnerSession(request.actor);
      return reply.status(201).send(created);
    },
  );

  app.get<{ Params: { ownerSessionId: string } }>(
    "/owner-sessions/:ownerSessionId",
    { preHandler: requireActor },
    async (request) =>
      core.ownerSessions.getOwnerSession(
        request.actor,
        request.params.ownerSessionId,
      ),
  );

  app.get<{ Params: { ownerSessionId: string } }>(
    "/owner-sessions/:ownerSessionId/messages",
    { preHandler: requireActor },
    async (request) =>
      core.ownerSessions.listSessionMessages(
        request.actor,
        request.params.ownerSessionId,
      ),
  );

  app.post<{
    Params: { ownerSessionId: string };
    Body: SessionMessageBody;
  }>(
    "/owner-sessions/:ownerSessionId/messages",
    { preHandler: requireActor, schema: { body: sessionMessageBody } },
    async (request, reply) => {
      const accepted = await core.ownerSessions.sendSessionMessage(
        request.actor,
        request.params.ownerSessionId,
        request.body.body,
      );
      return reply.status(202).send(accepted);
    },
  );

  app.get<{
    Params: { ownerSessionId: string };
    Querystring: SessionSearchQuery;
  }>(
    "/owner-sessions/:ownerSessionId/search",
    {
      preHandler: requireActor,
      schema: { querystring: sessionSearchQuery },
    },
    async (request) =>
      core.ownerSessions.searchSession(
        request.actor,
        request.params.ownerSessionId,
        request.query.query,
      ),
  );

  app.get(
    "/policy-rules",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.policyControls.listPolicyRules(request.actor),
  );

  app.post<{ Body: CreatePolicyRuleInput }>(
    "/policy-rules",
    { preHandler: requireActor, schema: { body: policyRuleCreateBody } },
    async (request, reply) => {
      const created = await core.policyControls.createPolicyRule(
        request.actor,
        request.body,
      );
      return reply.status(201).send(created);
    },
  );

  app.patch<{ Params: { policyRuleId: string }; Body: UpdatePolicyRuleInput }>(
    "/policy-rules/:policyRuleId",
    { preHandler: requireActor, schema: { body: policyRulePatchBody } },
    async (request) =>
      core.policyControls.updatePolicyRule(
        request.actor,
        request.params.policyRuleId,
        request.body,
      ),
  );

  app.get(
    "/response-design",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.policyControls.getResponseDesign(request.actor),
  );

  app.put<{ Body: ResponseDesignBody }>(
    "/response-design",
    { preHandler: requireActor, schema: { body: responseDesignBody } },
    async (request) =>
      core.policyControls.putResponseDesign(
        request.actor,
        request.body.instructionText,
      ),
  );

  app.get(
    "/confirmed-memory",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.confirmedMemory.listConfirmedMemory(request.actor),
  );

  app.post<{ Body: CreateConfirmedMemoryInput }>(
    "/confirmed-memory",
    { preHandler: requireActor, schema: { body: memoryCreateBody } },
    async (request, reply) => {
      const created = await core.confirmedMemory.createConfirmedMemory(
        request.actor,
        request.body,
      );
      return reply.status(201).send(created);
    },
  );

  app.patch<{
    Params: { confirmedMemoryId: string };
    Body: UpdateConfirmedMemoryInput;
  }>(
    "/confirmed-memory/:confirmedMemoryId",
    { preHandler: requireActor, schema: { body: memoryPatchBody } },
    async (request) =>
      core.confirmedMemory.updateConfirmedMemory(
        request.actor,
        request.params.confirmedMemoryId,
        request.body,
      ),
  );

  app.delete<{ Params: { confirmedMemoryId: string } }>(
    "/confirmed-memory/:confirmedMemoryId",
    { preHandler: requireActor },
    async (request, reply) => {
      await core.confirmedMemory.deleteConfirmedMemory(
        request.actor,
        request.params.confirmedMemoryId,
      );
      return reply.status(204).send();
    },
  );

  app.get<{ Querystring: ApprovalListQuery }>(
    "/approval-requests",
    // No querystring schema (C-041 documents no 400): a malformed or
    // repeated status parameter is normalised by the handler and the
    // service returns an empty list for unknown values.
    { preHandler: requireActor },
    async (request) => {
      const raw: unknown = request.query.status;
      const status = Array.isArray(raw)
        ? (raw[0] as ApprovalStatus | undefined)
        : (raw as ApprovalStatus | undefined);
      return core.approvals.listApprovalRequests(request.actor, status);
    },
  );

  app.get<{ Params: { approvalRequestId: string } }>(
    "/approval-requests/:approvalRequestId",
    { preHandler: requireActor },
    async (request) =>
      core.approvals.getApprovalRequest(
        request.actor,
        request.params.approvalRequestId,
      ),
  );

  app.post<{
    Params: { approvalRequestId: string };
    Body: ApprovalDecisionBody;
  }>(
    "/approval-requests/:approvalRequestId/decision",
    { preHandler: requireActor, schema: { body: approvalDecisionBody } },
    async (request) =>
      core.approvals.recordApprovalDecision(
        request.actor,
        request.params.approvalRequestId,
        request.body.status,
      ),
  );

  // Friend threads, joining confirmation, takeover, and participants
  // (C-023..C-031, FEAT-004, FEAT-005).
  app.post<{ Body: CreateFriendThreadBody }>(
    "/friend-threads",
    { preHandler: requireActor, schema: { body: friendThreadCreateBody } },
    async (request, reply) => {
      const created = await core.friendThreads.createFriendThread(
        request.actor,
        request.body,
      );
      return reply.status(201).send(created);
    },
  );

  app.get(
    "/friend-threads",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.friendThreads.listFriendThreads(request.actor),
  );

  app.get<{ Params: { friendThreadId: string } }>(
    "/friend-threads/:friendThreadId",
    { preHandler: requireActor },
    async (request) =>
      core.friendThreads.getFriendThread(
        request.actor,
        request.params.friendThreadId,
      ),
  );

  app.get<{ Params: { friendThreadId: string } }>(
    "/friend-threads/:friendThreadId/participants",
    { preHandler: requireActor },
    async (request) =>
      core.friendThreads.listThreadParticipants(
        request.actor,
        request.params.friendThreadId,
      ),
  );

  app.get<{ Params: { friendThreadId: string } }>(
    "/friend-threads/:friendThreadId/messages",
    { preHandler: requireActor },
    async (request) =>
      core.friendThreads.listThreadMessages(
        request.actor,
        request.params.friendThreadId,
      ),
  );

  app.post<{
    Params: { friendThreadId: string };
    Body: JoiningDecisionBody;
  }>(
    "/friend-threads/:friendThreadId/joining-decision",
    { preHandler: requireActor, schema: { body: joiningDecisionBody } },
    async (request) =>
      core.friendThreads.recordJoiningDecision(
        request.actor,
        request.params.friendThreadId,
        request.body.joiningStatus,
      ),
  );

  app.post<{
    Params: { friendThreadId: string };
    Body: ThreadMessageBody;
  }>(
    "/friend-threads/:friendThreadId/messages",
    { preHandler: requireActor, schema: { body: threadMessageBody } },
    async (request, reply) => {
      const created = await core.friendThreads.sendThreadMessage(
        request.actor,
        request.params.friendThreadId,
        request.body.body,
      );
      return reply.status(201).send(created);
    },
  );

  app.patch<{
    Params: { friendThreadId: string };
    Body: ThreadControlModeBody;
  }>(
    "/friend-threads/:friendThreadId/participants/me/control-mode",
    { preHandler: requireActor, schema: { body: threadControlModeBody } },
    async (request) =>
      core.friendThreads.setControlMode(
        request.actor,
        request.params.friendThreadId,
        request.body.controlMode,
      ),
  );

  app.post<{
    Params: { friendThreadId: string };
    Body: AddThreadParticipantBody;
  }>(
    "/friend-threads/:friendThreadId/participants",
    { preHandler: requireActor, schema: { body: addThreadParticipantBody } },
    async (request, reply) => {
      const created = await core.friendThreads.addThreadParticipant(
        request.actor,
        request.params.friendThreadId,
        request.body.accountId,
      );
      return reply.status(201).send(created);
    },
  );

  // Connected accounts, connected actions, and action log with undo
  // (C-044..C-051, FEAT-008/FEAT-009). Responses never carry provider
  // tokens, secret references, or idempotency keys.
  app.get(
    "/connected-accounts",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.connectedAccounts.listConnectedAccounts(request.actor),
  );

  app.post<{
    Body: {
      provider: string;
      authorizationCode: string;
      codeVerifier: string;
      redirectUri: string;
    };
  }>(
    "/connected-accounts",
    { preHandler: requireActor, schema: { body: connectConnectedAccountBody } },
    async (request, reply) => {
      const created = await core.connectedAccounts.connectConnectedAccount(
        request.actor,
        request.body,
      );
      return reply.status(201).send(created);
    },
  );

  app.delete<{ Params: { connectedAccountId: string } }>(
    "/connected-accounts/:connectedAccountId",
    { preHandler: requireActor },
    async (request) =>
      core.connectedAccounts.disconnectConnectedAccount(
        request.actor,
        request.params.connectedAccountId,
      ),
  );

  app.get(
    "/connected-actions",
    { preHandler: requireActor },
    async (request: FastifyRequest) =>
      core.connectedActions.listConnectedActions(request.actor),
  );

  app.get<{ Params: { connectedActionId: string } }>(
    "/connected-actions/:connectedActionId",
    { preHandler: requireActor },
    async (request) =>
      core.connectedActions.getConnectedAction(
        request.actor,
        request.params.connectedActionId,
      ),
  );

  app.get(
    "/action-log",
    { preHandler: requireActor },
    async (request: FastifyRequest) => core.actionLog.listActionLog(request.actor),
  );

  app.get<{ Params: { actionLogEntryId: string } }>(
    "/action-log/:actionLogEntryId",
    { preHandler: requireActor },
    async (request) =>
      core.actionLog.getActionLogEntry(
        request.actor,
        request.params.actionLogEntryId,
      ),
  );

  app.post<{ Params: { actionLogEntryId: string } }>(
    "/action-log/:actionLogEntryId/undo",
    { preHandler: requireActor },
    async (request) =>
      core.actionLog.undoActionLogEntry(
        request.actor,
        request.params.actionLogEntryId,
      ),
  );
}
