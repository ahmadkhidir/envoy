import type {
  AccountRecord,
  ConfirmedMemoryRecord,
  CoreStore,
  OwnerSessionRecord,
  PolicyRuleRecord,
  ResponseDesignRecord,
  SessionMessageRecord,
} from "../core/repository.js";

/**
 * Retrieval and Session Search (FEAT-003, architecture.md): the only
 * context boundary for owner-session turns. Every assembly is bound in
 * the query itself to the current session plus confirmed carried data
 * (confirmed memory, profile, policy, response design) — another
 * session's messages are never returned, and a missing confirmed
 * memory stays missing instead of being invented. deleted confirmed
 * memory is excluded by the active-only store read, so corrections
 * and deletions take effect for the very next turn (FEAT-010,
 * NFR-032).
 */
export interface SessionContext {
  account: AccountRecord;
  session: OwnerSessionRecord;
  /** Current-session messages only, in creation order. */
  messages: SessionMessageRecord[];
  confirmedMemories: ConfirmedMemoryRecord[];
  policyRules: PolicyRuleRecord[];
  responseDesign: ResponseDesignRecord | null;
}

export interface Retrieval {
  buildSessionContext(input: {
    accountId: string;
    ownerSessionId: string;
  }): Promise<SessionContext | null>;
  searchCurrentSession(input: {
    accountId: string;
    ownerSessionId: string;
    query: string;
  }): Promise<SessionMessageRecord[]>;
}

export function createRetrieval(store: CoreStore): Retrieval {
  return {
    async buildSessionContext({ accountId, ownerSessionId }) {
      const session = await store.findOwnerSessionByIdForAccount(
        ownerSessionId,
        accountId,
      );
      if (!session) return null;
      const account = await store.findAccountById(accountId);
      if (!account) return null;
      const [messages, confirmedMemories, policyRules, responseDesign] =
        await Promise.all([
          store.listSessionMessagesForSession(ownerSessionId, accountId),
          store.listActiveConfirmedMemories(accountId),
          store.listPolicyRulesForAccount(accountId),
          store.findResponseDesignByAccountId(accountId),
        ]);
      return {
        account,
        session,
        messages,
        confirmedMemories,
        policyRules,
        responseDesign,
      };
    },

    async searchCurrentSession({ accountId, ownerSessionId, query }) {
      // The store predicate joins the session to the acting account and
      // pins the search to this session id alone (FEAT-003 acceptance:
      // another session's matches are never returned).
      return store.searchSessionMessages(ownerSessionId, accountId, query);
    },
  };
}

export type { Retrieval as SessionRetrieval };
