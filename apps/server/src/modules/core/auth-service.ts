import { createHash, randomBytes } from "node:crypto";
import {
  BadRequestError,
  UnauthorizedError,
} from "../../shared/errors.js";
import {
  EmailSubjectMismatchError,
  type AccountRecord,
  type AuthSessionRecord,
} from "./repository.js";
import { emitTelemetry, normalizeEmail, type CoreDeps } from "./service-context.js";
import { toAccountProjection, type AccountProjection } from "./projections.js";

/**
 * Authentication and Envoy session lifecycle (C-001..C-003, FEAT-001,
 * NFR-011/NFR-015/NFR-017). The identity provider is deferred before
 * staging (ADR-001): this module owns only the transport shape — a
 * verifier seam, account upsert by provider subject, and rotating,
 * revocable opaque sessions. Only SHA-256 hashes of tokens are stored;
 * bearer lifetime is 15 minutes and refresh lifetime is the 30-day idle
 * window from NFR-017, renewed on each rotation. Reuse of a revoked
 * refresh credential revokes the whole session family and writes an
 * append-only audit entry (NFR-017, NFR-019).
 */

export const ACCESS_TOKEN_TTL_MS = 15 * 60_000;
export const REFRESH_TOKEN_TTL_MS = 30 * 24 * 60 * 60_000;

export interface ProviderIdentity {
  externalSubjectId: string;
  displayName?: string;
  locale?: string;
}

export interface ProviderTokenVerifier {
  verify(input: {
    email: string;
    providerAccessToken: string;
  }): Promise<ProviderIdentity | null>;
}

/** Default until the provider pin lands: no credential can be validated. */
export function createRejectingProviderVerifier(): ProviderTokenVerifier {
  return { verify: async () => null };
}

/**
 * Deterministic offline verifier for tests and explicitly opted-in local
 * development: the subject derives from the normalized email, so a
 * repeat sign-in lands on the same account and no token value itself is
 * trusted beyond presence. Gated by createProviderVerifier below.
 */
export function createMockProviderVerifier(): ProviderTokenVerifier {
  return {
    async verify({ email, providerAccessToken }) {
      if (providerAccessToken.trim() === "") return null;
      const subject =
        "mock-" +
        createHash("sha256").update(email).digest("hex").slice(0, 16);
      const localPart = email.split("@")[0] ?? email;
      return {
        externalSubjectId: subject,
        displayName: localPart,
        locale: "en-US",
      };
    },
  };
}

/**
 * Mock acceptance requires the explicit dev/test opt-in; staging and
 * production always reject until the provider ADR pins a verifier.
 */
export function createProviderVerifier(options: {
  mockEnabled: boolean;
  nodeEnv: string;
}): ProviderTokenVerifier {
  const inDevOrTest =
    options.nodeEnv === "development" || options.nodeEnv === "test";
  if (options.mockEnabled && inDevOrTest) {
    return createMockProviderVerifier();
  }
  return createRejectingProviderVerifier();
}

export function hashToken(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

function generateToken(): string {
  return randomBytes(32).toString("base64url");
}

export interface ActorContext {
  account: AccountRecord;
  sessionId: string;
  familyId: string;
}

export interface SessionTokens {
  accessToken: string;
  refreshToken: string;
  account: AccountProjection;
}

export function createAuthService(
  deps: CoreDeps,
  options: { providerVerifier: ProviderTokenVerifier },
) {
  const { store, now, createId } = deps;
  const verifier = options.providerVerifier;

  async function issueSession(
    account: AccountRecord,
    familyId: string,
  ): Promise<{ record: AuthSessionRecord; accessToken: string; refreshToken: string }> {
    const at = now();
    const accessToken = generateToken();
    const refreshToken = generateToken();
    const record: AuthSessionRecord = {
      id: createId(),
      accountId: account.id,
      familyId,
      accessTokenHash: hashToken(accessToken),
      refreshTokenHash: hashToken(refreshToken),
      accessExpiresAt: new Date(at.getTime() + ACCESS_TOKEN_TTL_MS),
      refreshExpiresAt: new Date(at.getTime() + REFRESH_TOKEN_TTL_MS),
      revokedAt: null,
      replacedBySessionId: null,
      createdAt: at,
    };
    return { record, accessToken, refreshToken };
  }

  async function auditRefreshReuse(accountId: string): Promise<void> {
    try {
      await store.appendActionLogEntry({
        id: createId(),
        accountId,
        personalAgentId: null,
        actorKind: "system",
        ownerSessionId: null,
        friendThreadId: null,
        approvalRequestId: null,
        connectedActionId: null,
        summary: "Session refresh token reuse detected; session revoked.",
        outcome: "denied",
        undoStatus: "notApplicable",
        relatedEntryId: null,
        createdAt: now(),
      });
    } catch {
      // The 401 still stands; the reuse itself is the recorded signal.
    }
  }

  async function handleReuse(session: AuthSessionRecord): Promise<never> {
    await store.revokeAuthSessionFamily(session.familyId, now());
    await auditRefreshReuse(session.accountId);
    throw new UnauthorizedError("Session expired. Please sign in again.");
  }

  return {
    async signIn(input: {
      email: string;
      providerAccessToken: string;
    }): Promise<SessionTokens> {
      const email = normalizeEmail(input.email);
      if (email === null) {
        throw new BadRequestError("Enter a valid email address.");
      }
      if (input.providerAccessToken.trim() === "") {
        throw new UnauthorizedError();
      }
      const identity = await verifier.verify({
        email,
        providerAccessToken: input.providerAccessToken,
      });
      if (!identity || identity.externalSubjectId.trim() === "") {
        throw new UnauthorizedError();
      }

      const at = now();
      let account: AccountRecord;
      let accountCreated: boolean;
      try {
        const upserted = await store.upsertAccountForSignIn({
          id: createId(),
          externalSubjectId: identity.externalSubjectId,
          email,
          displayName:
            identity.displayName?.trim() ||
            (email.split("@")[0] ?? email),
          status: "active",
          locale: identity.locale?.trim() || "en-US",
          spendLimitMinor: null,
          spendCurrency: null,
          createdAt: at,
          updatedAt: at,
        });
        account = upserted.account;
        accountCreated = upserted.created;
      } catch (error) {
        if (error instanceof EmailSubjectMismatchError) {
          throw new UnauthorizedError();
        }
        throw error;
      }

      if (account.status === "deleted") {
        throw new UnauthorizedError("Session expired. Please sign in again.");
      }

      // FEAT-001: account creation provisions exactly one personal agent.
      // A deactivated account keeps any existing agent but gains none.
      if (account.status === "active") {
        await store.ensurePersonalAgent({
          id: createId(),
          accountId: account.id,
          status: "active",
          createdAt: at,
          updatedAt: at,
        });
      }

      const issued = await issueSession(account, createId());
      await store.insertAuthSession(issued.record);

      if (accountCreated && account.status === "active") {
        emitTelemetry(deps, {
          eventId: "EVT-001",
          userId: account.id,
          sessionId: issued.record.id,
          locale: account.locale,
          properties: { accountId: account.id },
        });
      }

      return {
        accessToken: issued.accessToken,
        refreshToken: issued.refreshToken,
        account: toAccountProjection(account),
      };
    },

    async refresh(input: { refreshToken: string }): Promise<SessionTokens> {
      const presented = input.refreshToken.trim();
      if (presented === "") throw new UnauthorizedError();
      const session = await store.findAuthSessionByRefreshTokenHash(
        hashToken(presented),
      );
      if (!session) throw new UnauthorizedError();
      if (session.revokedAt !== null) {
        return handleReuse(session);
      }
      const at = now();
      if (session.refreshExpiresAt.getTime() <= at.getTime()) {
        await store.revokeAuthSessionFamily(session.familyId, at);
        throw new UnauthorizedError("Session expired. Please sign in again.");
      }
      const account = await store.findAccountById(session.accountId);
      if (!account || account.status === "deleted") {
        await store.revokeAuthSessionFamily(session.familyId, at);
        throw new UnauthorizedError("Session expired. Please sign in again.");
      }

      const issued = await issueSession(account, session.familyId);
      const rotated = await store.rotateAuthSession(
        session.id,
        issued.record,
        at,
      );
      if (rotated.kind === "already-revoked") {
        return handleReuse(session);
      }
      if (rotated.kind === "not-found") {
        throw new UnauthorizedError();
      }
      return {
        accessToken: issued.accessToken,
        refreshToken: issued.refreshToken,
        account: toAccountProjection(account),
      };
    },

    async signOut(actor: ActorContext): Promise<void> {
      await store.revokeAuthSessionFamily(actor.familyId, now());
    },

    /** Resolves the bearer credential to its acting owner (C-### auth). */
    async authenticate(
      authorizationHeader: string | undefined,
    ): Promise<ActorContext> {
      const match = authorizationHeader
        ? /^Bearer\s+(.+)$/i.exec(authorizationHeader.trim())
        : null;
      const presented = match?.[1]?.trim();
      if (!presented) throw new UnauthorizedError();
      const session = await store.findAuthSessionByAccessTokenHash(
        hashToken(presented),
      );
      if (!session || session.revokedAt !== null) {
        throw new UnauthorizedError();
      }
      if (session.accessExpiresAt.getTime() <= now().getTime()) {
        throw new UnauthorizedError("Session expired. Please sign in again.");
      }
      const account = await store.findAccountById(session.accountId);
      if (!account || account.status === "deleted") {
        throw new UnauthorizedError();
      }
      return {
        account,
        sessionId: session.id,
        familyId: session.familyId,
      };
    },
  };
}

export type AuthService = ReturnType<typeof createAuthService>;
