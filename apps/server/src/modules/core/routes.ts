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

declare module "fastify" {
  interface FastifyRequest {
    actor: ActorContext;
  }
}

/**
 * Core Service HTTP routes for the frozen friendship/account surface
 * (C-001..C-016, C-052). Boundary validation mirrors the contract
 * schemas (additionalProperties: false); the bearer pre-handler runs
 * before domain logic and scopes every handler to the acting owner.
 * Domain failures throw the shared ApiError kinds, rendered by the
 * app error handler as the contract Error shape.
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
}
