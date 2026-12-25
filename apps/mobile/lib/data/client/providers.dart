// Riverpod providers for screen-01/04 server state (ADR-004):
// auth/session, friendships, and friend groups. Screens render
// AsyncValue states and call notifier actions; they hold no manual
// server-state plumbing. Local-only UI state (text controllers,
// consent radio selection, sheet phase) stays in the widgets.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_strings.dart';
import '../connectivity.dart';
import '../envoy_models.dart';
import 'dio_envoy_api.dart';
import 'envoy_api.dart';
import 'session_store.dart';

/// Secure token storage (flutter_secure_storage only, ADR-004).
final tokenStorageProvider = Provider<TokenStorage>(
  (ref) => FlutterSecureTokenStorage(),
);

/// Session store mirrored to secure storage. Overridable in tests
/// with an [InMemoryTokenStorage]-backed store.
final sessionStoreProvider = Provider<SessionStore>(
  (ref) => SessionStore(storage: ref.watch(tokenStorageProvider)),
);

/// One-time restore of a persisted session at startup.
final sessionRestoredProvider = FutureProvider<void>((ref) async {
  await ref.watch(sessionStoreProvider).load();
});

/// Real Firebase Auth gateway (ADR-005); overridable in tests.
final firebaseAuthGatewayProvider = Provider<FirebaseAuthGateway>(
  (ref) => PluginFirebaseAuthGateway(),
);

/// Identity-provider token seam over the Firebase Auth gateway
/// (ADR-005). The production path has no mock fallback: when
/// Firebase is not configured, sign-in surfaces a setup error.
final tokenProviderProvider = Provider<ProviderAccessTokenProvider>(
  (ref) => FirebaseProviderAccessTokenProvider(
    ref.watch(firebaseAuthGatewayProvider),
  ),
);

/// Core Service client over C-001..C-016/C-052 via Dio.
final apiProvider = Provider<EnvoyApi>(
  (ref) => DioEnvoyApi(sessionStore: ref.watch(sessionStoreProvider)),
);

/// Connectivity probe against the configured Core Service host.
final connectivityProvider = Provider<ConnectivityChecker>(
  (ref) => HostConnectivityChecker(ref.watch(apiProvider).coreHost),
);

// ---------------------------------------------------------------------
// Auth / session (screens 01, C-001..C-003, FEAT-001)
// ---------------------------------------------------------------------

enum AuthStatus { signedOut, submitting, signedIn, error, offline, setupError }

class AuthSessionState {
  const AuthSessionState({required this.status, this.message, this.accountId});

  final AuthStatus status;
  final String? message;
  final String? accountId;

  AuthSessionState copyWith({
    AuthStatus? status,
    String? message,
    String? accountId,
  }) {
    return AuthSessionState(
      status: status ?? this.status,
      message: message ?? this.message,
      accountId: accountId ?? this.accountId,
    );
  }
}

class AuthNotifier extends AsyncNotifier<AuthSessionState> {
  @override
  Future<AuthSessionState> build() async {
    await ref.watch(sessionRestoredProvider.future);
    final store = ref.read(sessionStoreProvider);
    if (store.isSignedIn) {
      return AuthSessionState(
        status: AuthStatus.signedIn,
        accountId: store.accountId,
      );
    }
    return const AuthSessionState(status: AuthStatus.signedOut);
  }

  /// C-001 sign-in (Firebase ID token, ADR-005) then C-006
  /// provisioning (idempotent, FEAT-001). Failures land in state;
  /// prior drafts stay in the screen. A missing Firebase
  /// configuration lands in [AuthStatus.setupError] — never a fake
  /// success.
  Future<void> signInWithEmail(String email, String password) async {
    await _signIn(() async {
      final provider = ref.read(tokenProviderProvider);
      final signIn = await provider.signInWithEmail(email, password);
      if (signIn == null) return null;
      return ref.read(apiProvider).signIn(signIn.email, signIn.idToken);
    });
  }

  /// Google sign-in (google_sign_in + firebase_auth, ADR-005) ->
  /// C-001 ID token -> C-006 provisioning. A cancelled picker
  /// returns to signed-out with no error and no wire call.
  Future<void> signInWithGoogle() async {
    await _signIn(() async {
      final provider = ref.read(tokenProviderProvider);
      final signIn = await provider.signInWithGoogle();
      if (signIn == null) return null;
      return ref.read(apiProvider).signIn(signIn.email, signIn.idToken);
    });
  }

  Future<void> _signIn(Future<SignInOwnerResponse?> Function() attempt) async {
    final previous = state.value;
    state = AsyncData(
      AuthSessionState(
        status: AuthStatus.submitting,
        accountId: previous?.accountId,
      ),
    );
    try {
      final session = await attempt();
      if (session == null) {
        state = AsyncData(
          AuthSessionState(
            status: AuthStatus.signedOut,
            accountId: previous?.accountId,
          ),
        );
        return;
      }
      await ref.read(apiProvider).provisionPersonalAgent();
      state = AsyncData(
        AuthSessionState(
          status: AuthStatus.signedIn,
          accountId: session.account.id,
        ),
      );
    } on FirebaseNotConfiguredException {
      state = AsyncData(
        AuthSessionState(
          status: AuthStatus.setupError,
          message: AppStrings.firebaseSetupRequired,
          accountId: previous?.accountId,
        ),
      );
    } on EnvoyOfflineException {
      state = AsyncData(
        AuthSessionState(
          status: AuthStatus.offline,
          message: AppStrings.signInErrorOffline,
          accountId: previous?.accountId,
        ),
      );
    } on EnvoyApiException catch (error) {
      state = AsyncData(
        AuthSessionState(
          status: AuthStatus.error,
          message: error.isServerError
              ? AppStrings.signInErrorServer
              : AppStrings.signInErrorAuth,
          accountId: previous?.accountId,
        ),
      );
    } catch (_) {
      // Identity-provider failures (wrong password, cancelled
      // picker edge cases, ...) read as an auth failure; no agent
      // is created (FEAT-001).
      state = AsyncData(
        AuthSessionState(
          status: AuthStatus.error,
          message: AppStrings.signInErrorAuth,
          accountId: previous?.accountId,
        ),
      );
    }
  }

  /// C-003 sign-out: revokes the session everywhere it is held.
  Future<void> signOut() async {
    try {
      await ref.read(apiProvider).signOut();
    } catch (_) {
      // Local session is cleared by the client regardless.
    }
    state = const AsyncData(AuthSessionState(status: AuthStatus.signedOut));
  }
}

final authSessionProvider =
    AsyncNotifierProvider<AuthNotifier, AuthSessionState>(AuthNotifier.new);

// ---------------------------------------------------------------------
// Friendships + consent (screen 04, C-008..C-012, FEAT-002/FEAT-011)
// ---------------------------------------------------------------------

class FriendshipsData {
  const FriendshipsData({required this.myAccountId, required this.friendships});

  /// Acting owner, resolved from C-001/C-004 so per-side consent
  /// (accountA/accountB) renders from the owner's own side.
  final String myAccountId;
  final List<ListFriendshipsResponseItem> friendships;

  FriendshipsData copyWith({List<ListFriendshipsResponseItem>? friendships}) {
    return FriendshipsData(
      myAccountId: myAccountId,
      friendships: friendships ?? this.friendships,
    );
  }
}

// Per-operation friendship projections (C-008..C-012
// frozen-revision-1) carry identical fields, including
// counterpartDisplayName; the list screen holds the C-008 item shape,
// so mutation responses are mapped onto it without a refetch.
ListFriendshipsResponseItem _inviteAsListItem(InviteFriendshipResponse r) =>
    ListFriendshipsResponseItem(
      id: r.id,
      accountAId: r.accountAId,
      accountBId: r.accountBId,
      accountAConsentStatus: r.accountAConsentStatus,
      accountBConsentStatus: r.accountBConsentStatus,
      blockedByAccountId: r.blockedByAccountId,
      status: r.status,
      createdAt: r.createdAt,
      updatedAt: r.updatedAt,
      counterpartDisplayName: r.counterpartDisplayName,
    );

ListFriendshipsResponseItem _respondAsListItem(
  RespondToFriendshipConsentResponse r,
) => ListFriendshipsResponseItem(
  id: r.id,
  accountAId: r.accountAId,
  accountBId: r.accountBId,
  accountAConsentStatus: r.accountAConsentStatus,
  accountBConsentStatus: r.accountBConsentStatus,
  blockedByAccountId: r.blockedByAccountId,
  status: r.status,
  createdAt: r.createdAt,
  updatedAt: r.updatedAt,
  counterpartDisplayName: r.counterpartDisplayName,
);

ListFriendshipsResponseItem _blockAsListItem(BlockFriendshipResponse r) =>
    ListFriendshipsResponseItem(
      id: r.id,
      accountAId: r.accountAId,
      accountBId: r.accountBId,
      accountAConsentStatus: r.accountAConsentStatus,
      accountBConsentStatus: r.accountBConsentStatus,
      blockedByAccountId: r.blockedByAccountId,
      status: r.status,
      createdAt: r.createdAt,
      updatedAt: r.updatedAt,
      counterpartDisplayName: r.counterpartDisplayName,
    );

class FriendshipsNotifier extends AsyncNotifier<FriendshipsData> {
  String? _myAccountId;
  Object? _lastReloadError;

  /// Failure of the most recent [reload], or null when it landed
  /// fresh data (#40). Screen 04 maps an [EnvoyOfflineException]
  /// here to its offline pause notice.
  Object? get lastReloadError => _lastReloadError;

  @override
  Future<FriendshipsData> build() async {
    await ref.watch(sessionRestoredProvider.future);
    return _fetch();
  }

  Future<FriendshipsData> _fetch() async {
    final api = ref.read(apiProvider);
    final myId = _myAccountId ?? api.currentAccountId;
    final String resolvedId;
    if (myId != null) {
      resolvedId = myId;
    } else {
      resolvedId = (await api.getMe()).id;
    }
    _myAccountId = resolvedId;
    final friendships = await api.listFriendships();
    return FriendshipsData(myAccountId: resolvedId, friendships: friendships);
  }

  Future<void> reload() async {
    if (state.value == null) {
      state = const AsyncLoading<FriendshipsData>();
      state = await AsyncValue.guard(_fetch);
      _lastReloadError = state.error;
      return;
    }
    // Refresh failure after a successful load keeps the prior
    // AsyncData rows readable (screen 04 offline cache) instead
    // of rethrowing into the caller (#40, PR #39 flag); the
    // failure is recorded in [lastReloadError] for the screen.
    // (Riverpod update() would rethrow the fetch failure.)
    try {
      state = AsyncData(await _fetch());
      _lastReloadError = null;
    } catch (error) {
      _lastReloadError = error;
    }
  }

  void _replace(ListFriendshipsResponseItem updated) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        friendships: [
          for (final f in current.friendships)
            if (f.id == updated.id) updated else f,
        ],
      ),
    );
  }

  /// C-009 invite by exact email. Errors propagate so the invite
  /// card can show its inline state; the list is untouched on error
  /// (FEAT-002: no friendship is created for an unknown email).
  Future<InviteFriendshipResponse> invite(String email) async {
    final created = await ref.read(apiProvider).inviteFriendship(email);
    final current = state.value;
    if (current != null) {
      state = AsyncData(
        current.copyWith(
          friendships: [_inviteAsListItem(created), ...current.friendships],
        ),
      );
    }
    return created;
  }

  /// C-011 consent response for the acting owner only.
  Future<RespondToFriendshipConsentResponse> respond(
    String friendshipId,
    FriendshipAccountAConsentStatus consentStatus,
  ) async {
    final updated = await ref
        .read(apiProvider)
        .respondToConsent(friendshipId, consentStatus);
    _replace(_respondAsListItem(updated));
    return updated;
  }

  /// C-012 block (FEAT-011).
  Future<BlockFriendshipResponse> block(String friendshipId) async {
    final updated = await ref.read(apiProvider).blockFriendship(friendshipId);
    _replace(_blockAsListItem(updated));
    return updated;
  }

  /// C-052 safety report against the other account (FEAT-011).
  Future<SafetyReport> report(String reportedAccountId) {
    return ref
        .read(apiProvider)
        .createSafetyReport(
          CreateSafetyReportRequest(reportedAccountId: reportedAccountId),
        );
  }
}

final friendshipsProvider =
    AsyncNotifierProvider<FriendshipsNotifier, FriendshipsData>(
      FriendshipsNotifier.new,
    );

// ---------------------------------------------------------------------
// Friend groups (screen 04, C-013..C-016, FEAT-002)
// ---------------------------------------------------------------------

class FriendGroupsNotifier
    extends AsyncNotifier<List<ListFriendGroupsResponseItem>> {
  Object? _lastReloadError;

  /// Failure of the most recent [reload], or null when it landed
  /// fresh data (#40), as on [FriendshipsNotifier.lastReloadError].
  Object? get lastReloadError => _lastReloadError;

  @override
  Future<List<ListFriendGroupsResponseItem>> build() async {
    await ref.watch(sessionRestoredProvider.future);
    return _fetch();
  }

  Future<List<ListFriendGroupsResponseItem>> _fetch() =>
      ref.read(apiProvider).listFriendGroups();

  Future<void> reload() async {
    if (state.value == null) {
      state = const AsyncLoading<List<ListFriendGroupsResponseItem>>();
      state = await AsyncValue.guard(_fetch);
      _lastReloadError = state.error;
      return;
    }
    // Same post-load preservation as friendships reload (#40):
    // prior AsyncData stays readable on failure, no rethrow.
    try {
      state = AsyncData(await _fetch());
      _lastReloadError = null;
    } catch (error) {
      _lastReloadError = error;
    }
  }

  Future<CreateFriendGroupResponse> createGroup(
    CreateFriendGroupRequest request,
  ) async {
    final created = await ref.read(apiProvider).createFriendGroup(request);
    await reload();
    return created;
  }

  Future<UpdateFriendGroupResponse> updateGroup(
    String friendGroupId,
    UpdateFriendGroupRequest request,
  ) async {
    final updated = await ref
        .read(apiProvider)
        .updateFriendGroup(friendGroupId, request);
    await reload();
    return updated;
  }
}

final friendGroupsProvider =
    AsyncNotifierProvider<
      FriendGroupsNotifier,
      List<ListFriendGroupsResponseItem>
    >(FriendGroupsNotifier.new);

// ---------------------------------------------------------------------
// Owner sessions list (screen 02, C-017/C-018, FEAT-003)
// ---------------------------------------------------------------------

class OwnerSessionsNotifier extends AsyncNotifier<List<OwnerSession>> {
  Object? _lastReloadError;

  /// Failure of the most recent post-load [reload], or null when it
  /// landed fresh data (#46, same preservation contract as #40).
  Object? get lastReloadError => _lastReloadError;

  @override
  Future<List<OwnerSession>> build() async {
    await ref.watch(sessionRestoredProvider.future);
    return _fetch();
  }

  Future<List<OwnerSession>> _fetch() =>
      ref.read(apiProvider).listOwnerSessions();

  Future<void> reload() async {
    if (state.value == null) {
      state = const AsyncLoading<List<OwnerSession>>();
      state = await AsyncValue.guard(_fetch);
      _lastReloadError = state.error;
      return;
    }
    try {
      state = AsyncData(await _fetch());
      _lastReloadError = null;
    } catch (error) {
      _lastReloadError = error;
    }
  }

  /// C-018: start a fresh session. Errors propagate so the caller
  /// can show its inline state; nothing is created client-side.
  Future<OwnerSession> createSession() async {
    final created = await ref.read(apiProvider).createOwnerSession();
    final current = state.value;
    if (current != null) {
      state = AsyncData([created, ...current]);
    }
    return created;
  }
}

final ownerSessionsProvider =
    AsyncNotifierProvider<OwnerSessionsNotifier, List<OwnerSession>>(
      OwnerSessionsNotifier.new,
    );

// ---------------------------------------------------------------------
// Owner session detail (screen 03, C-019..C-022, C-023/C-028/C-031,
// C-038, FEAT-003/FEAT-004/FEAT-010)
// ---------------------------------------------------------------------

class SessionDetailData {
  const SessionDetailData({
    required this.session,
    required this.messages,
    this.working = false,
    this.searchResults,
  });

  final OwnerSession? session;
  final List<SessionMessage> messages;

  /// True while the personal agent is working on the owner's last
  /// turn (agent-activity motion panel, screen 03 working state).
  final bool working;

  /// Non-null while a session-scoped search result is displayed.
  final List<SessionMessage>? searchResults;

  SessionDetailData copyWith({
    OwnerSession? session,
    List<SessionMessage>? messages,
    bool? working,
    List<SessionMessage>? searchResults,
    bool clearSearch = false,
  }) {
    return SessionDetailData(
      session: session ?? this.session,
      messages: messages ?? this.messages,
      working: working ?? this.working,
      searchResults: clearSearch ? null : (searchResults ?? this.searchResults),
    );
  }
}

/// Poll budget while awaiting the agent's reply to an owner turn:
/// C-021 answers 202 and the reply lands in a later C-020 read.
const int _replyPollAttempts = 6;
const Duration _replyPollDelay = Duration(seconds: 2);

class OwnerSessionNotifier extends AsyncNotifier<SessionDetailData> {
  OwnerSessionNotifier(this.sessionId);

  final String sessionId;

  /// Family argument alias used by the turn methods below.
  String get arg => sessionId;

  bool _disposed = false;
  int _pollGeneration = 0;

  @override
  Future<SessionDetailData> build() async {
    ref.onDispose(() {
      _disposed = true;
      _pollGeneration++;
    });
    await ref.watch(sessionRestoredProvider.future);
    final api = ref.read(apiProvider);
    final session = await api.getOwnerSession(sessionId);
    final messages = await api.listSessionMessages(sessionId);
    return SessionDetailData(session: session, messages: messages);
  }

  Future<void> reload() async {
    final current = state.value;
    if (current == null) {
      ref.invalidateSelf();
      return;
    }
    try {
      final messages = await ref.read(apiProvider).listSessionMessages(arg);
      if (_disposed) return;
      state = AsyncData(current.copyWith(messages: messages));
    } catch (_) {
      // Cached messages stay readable (screen 03 offline state);
      // the screen derives offline from the send/reload outcome.
    }
  }

  /// C-021 owner turn: appends the accepted owner message, marks
  /// the working panel, then polls C-020 until the agent reply
  /// lands (bounded). Errors propagate; the draft stays in the
  /// composer (screen 03 error state).
  Future<SessionMessage> sendTurn(String body) async {
    final current = state.value;
    final sent = await ref.read(apiProvider).sendSessionMessage(arg, body);
    if (current == null || _disposed) return sent;
    state = AsyncData(
      current.copyWith(messages: [...current.messages, sent], working: true),
    );
    _pollForReply(sent, {for (final m in current.messages) m.id, sent.id});
    return sent;
  }

  Future<void> _pollForReply(
    SessionMessage ownerMessage,
    Set<String> priorIds,
  ) async {
    final generation = ++_pollGeneration;
    for (var attempt = 0; attempt < _replyPollAttempts; attempt++) {
      if (_disposed || generation != _pollGeneration) return;
      if (attempt > 0) {
        await Future<void>.delayed(_replyPollDelay);
        if (_disposed || generation != _pollGeneration) return;
      }
      try {
        final messages = await ref.read(apiProvider).listSessionMessages(arg);
        if (_disposed || generation != _pollGeneration) return;
        // The reply is a personal-agent message that was not in
        // the conversation before this turn (ids, not clocks:
        // server timestamps may tie at coarse resolution).
        final replied = messages.any(
          (m) =>
              m.senderKind == SessionMessageSenderKind.personalAgent &&
              !priorIds.contains(m.id),
        );
        final current = state.value;
        if (current == null) return;
        state = AsyncData(
          current.copyWith(messages: messages, working: !replied),
        );
        if (replied) return;
      } catch (_) {
        // Transient poll failure: keep the working panel and retry
        // within the bounded budget.
      }
    }
    if (!_disposed && generation == _pollGeneration) {
      final current = state.value;
      if (current != null) {
        state = AsyncData(current.copyWith(working: false));
      }
    }
  }

  /// C-022 session-scoped search (FEAT-003: matches from this
  /// session only). Errors propagate to the search region.
  Future<List<SessionMessage>> search(String query) async {
    final results = await ref.read(apiProvider).searchOwnerSession(arg, query);
    final current = state.value;
    if (current != null && !_disposed) {
      state = AsyncData(current.copyWith(searchResults: results));
    }
    return results;
  }

  void clearSearch() {
    final current = state.value;
    if (current != null) {
      state = AsyncData(current.copyWith(clearSearch: true));
    }
  }

  /// C-038: save a detail the owner confirmed on the remembered-
  /// detail card (FEAT-010). Errors propagate; the proposed detail
  /// stays unconfirmed.
  Future<ConfirmedMemory> confirmMemory(String label, String detailText) async {
    final created = await ref
        .read(apiProvider)
        .createConfirmedMemory(
          CreateConfirmedMemoryRequest(
            label: label,
            detailText: detailText,
            sourceOwnerSessionId: arg,
          ),
        );
    ref.invalidate(confirmedMemoryProvider);
    return created;
  }

  /// C-023 + C-028: send the friend-thread proposal and confirm
  /// only the acting owner's joining (FEAT-004). Presenting the
  /// proposal before this call sends nothing.
  Future<ThreadParticipant> confirmThreadProposal(
    CreateFriendThreadRequest request,
  ) async {
    final thread = await ref.read(apiProvider).createFriendThread(request);
    return ref
        .read(apiProvider)
        .recordJoiningDecision(
          thread.id,
          ThreadParticipantJoiningStatus.confirmed,
        );
  }

  /// C-031: confirm the add-participant proposal (FEAT-004).
  Future<ThreadParticipant> confirmAddParticipant(
    String friendThreadId,
    String accountId,
  ) {
    return ref
        .read(apiProvider)
        .addThreadParticipant(friendThreadId, accountId);
  }
}

final ownerSessionProvider =
    AsyncNotifierProvider.family<
      OwnerSessionNotifier,
      SessionDetailData,
      String
    >((id) => OwnerSessionNotifier(id));

// ---------------------------------------------------------------------
// Agent controls (screen 06, C-005, C-032..C-036, C-044..C-046,
// FEAT-006)
// ---------------------------------------------------------------------

class AgentControlsData {
  const AgentControlsData({
    required this.rules,
    required this.responseDesign,
    required this.account,
    required this.connectedAccounts,
  });

  final List<PolicyRule> rules;

  /// Null until the owner saves a response design (C-035 404).
  final ResponseDesign? responseDesign;
  final GetCurrentAccountResponse account;
  final List<ListConnectedAccountsResponseItem> connectedAccounts;

  AgentControlsData copyWith({
    List<PolicyRule>? rules,
    ResponseDesign? responseDesign,
    bool clearResponseDesign = false,
    GetCurrentAccountResponse? account,
    List<ListConnectedAccountsResponseItem>? connectedAccounts,
  }) {
    return AgentControlsData(
      rules: rules ?? this.rules,
      responseDesign: clearResponseDesign
          ? null
          : (responseDesign ?? this.responseDesign),
      account: account ?? this.account,
      connectedAccounts: connectedAccounts ?? this.connectedAccounts,
    );
  }
}

class AgentControlsNotifier extends AsyncNotifier<AgentControlsData> {
  Object? _lastReloadError;

  Object? get lastReloadError => _lastReloadError;

  @override
  Future<AgentControlsData> build() async {
    await ref.watch(sessionRestoredProvider.future);
    return _fetch();
  }

  Future<AgentControlsData> _fetch() async {
    final api = ref.read(apiProvider);
    final account = await api.getMe();
    final rules = await api.listPolicyRules();
    ResponseDesign? design;
    try {
      design = await api.getResponseDesign();
    } on EnvoyApiException catch (error) {
      if (!error.isNotFound) rethrow;
    }
    final connected = await api.listConnectedAccounts();
    return AgentControlsData(
      rules: rules,
      responseDesign: design,
      account: account,
      connectedAccounts: connected,
    );
  }

  Future<void> reload() async {
    if (state.value == null) {
      state = const AsyncLoading<AgentControlsData>();
      state = await AsyncValue.guard(_fetch);
      _lastReloadError = state.error;
      return;
    }
    try {
      state = AsyncData(await _fetch());
      _lastReloadError = null;
    } catch (error) {
      _lastReloadError = error;
    }
  }

  void _replaceData(AgentControlsData data) => state = AsyncData(data);

  /// C-033 add one rule. Errors propagate (409 conflict / 403
  /// missing permission surface in the form, FEAT-006).
  Future<PolicyRule> createRule(CreatePolicyRuleRequest request) async {
    final created = await ref.read(apiProvider).createPolicyRule(request);
    final current = state.value;
    if (current != null) {
      _replaceData(current.copyWith(rules: [...current.rules, created]));
    }
    return created;
  }

  /// C-034 edit one rule.
  Future<PolicyRule> updateRule(
    String ruleId,
    UpdatePolicyRuleRequest request,
  ) async {
    final updated = await ref
        .read(apiProvider)
        .updatePolicyRule(ruleId, request);
    final current = state.value;
    if (current != null) {
      _replaceData(
        current.copyWith(
          rules: [
            for (final r in current.rules)
              if (r.id == updated.id) updated else r,
          ],
        ),
      );
    }
    return updated;
  }

  /// C-005 spend limit (present-together minor+currency).
  Future<UpdateCurrentAccountResponse> saveSpendLimit(
    int spendLimitMinor,
    String spendCurrency,
  ) async {
    final updated = await ref
        .read(apiProvider)
        .updateMe(
          UpdateCurrentAccountRequest(
            spendLimitMinor: spendLimitMinor,
            spendCurrency: spendCurrency,
          ),
        );
    final current = state.value;
    if (current != null) {
      _replaceData(
        current.copyWith(
          account: GetCurrentAccountResponse(
            id: updated.id,
            email: updated.email,
            displayName: updated.displayName,
            status: updated.status,
            locale: updated.locale,
            spendLimitMinor: updated.spendLimitMinor,
            spendCurrency: updated.spendCurrency,
            createdAt: updated.createdAt,
            updatedAt: updated.updatedAt,
          ),
        ),
      );
    }
    return updated;
  }

  /// C-036 set the response design.
  Future<ResponseDesign> saveResponseDesign(String instructionText) async {
    final saved = await ref
        .read(apiProvider)
        .putResponseDesign(instructionText);
    final current = state.value;
    if (current != null) {
      _replaceData(current.copyWith(responseDesign: saved));
    }
    return saved;
  }

  /// C-045 connect a provider account. The authorization code, PKCE
  /// verifier, and redirect URI are transport-only and never stored
  /// client-side (NFR-015); failures surface as contract errors, never
  /// fake success.
  Future<ConnectConnectedAccountResponse> connectAccount(
    ConnectedAccountProvider provider,
    String authorizationCode,
    String codeVerifier,
    String redirectUri,
  ) async {
    final connected = await ref
        .read(apiProvider)
        .connectConnectedAccount(
          ConnectConnectedAccountRequest(
            provider: provider,
            authorizationCode: authorizationCode,
            codeVerifier: codeVerifier,
            redirectUri: redirectUri,
          ),
        );
    final current = state.value;
    if (current != null) {
      _replaceData(
        current.copyWith(
          connectedAccounts: [
            ...current.connectedAccounts,
            ListConnectedAccountsResponseItem(
              id: connected.id,
              accountId: connected.accountId,
              provider: connected.provider,
              providerAccountLabel: connected.providerAccountLabel,
              status: connected.status,
              connectedAt: connected.connectedAt,
              revokedAt: connected.revokedAt,
              updatedAt: connected.updatedAt,
            ),
          ],
        ),
      );
    }
    return connected;
  }

  /// C-046 disconnect (revokes immediately, NFR-015).
  Future<DisconnectConnectedAccountResponse> disconnectAccount(
    String connectedAccountId,
  ) async {
    final disconnected = await ref
        .read(apiProvider)
        .disconnectConnectedAccount(connectedAccountId);
    final current = state.value;
    if (current != null) {
      _replaceData(
        current.copyWith(
          connectedAccounts: [
            for (final a in current.connectedAccounts)
              if (a.id == disconnected.id)
                ListConnectedAccountsResponseItem(
                  id: disconnected.id,
                  accountId: disconnected.accountId,
                  provider: disconnected.provider,
                  providerAccountLabel: disconnected.providerAccountLabel,
                  status: disconnected.status,
                  connectedAt: disconnected.connectedAt,
                  revokedAt: disconnected.revokedAt,
                  updatedAt: disconnected.updatedAt,
                )
              else
                a,
          ],
        ),
      );
    }
    return disconnected;
  }
}

final agentControlsProvider =
    AsyncNotifierProvider<AgentControlsNotifier, AgentControlsData>(
      AgentControlsNotifier.new,
    );

// ---------------------------------------------------------------------
// Confirmed memory (screen 07, C-037..C-040, FEAT-010)
// ---------------------------------------------------------------------

class ConfirmedMemoryNotifier extends AsyncNotifier<List<ConfirmedMemory>> {
  Object? _lastReloadError;

  Object? get lastReloadError => _lastReloadError;

  @override
  Future<List<ConfirmedMemory>> build() async {
    await ref.watch(sessionRestoredProvider.future);
    return _fetch();
  }

  Future<List<ConfirmedMemory>> _fetch() =>
      ref.read(apiProvider).listConfirmedMemory();

  Future<void> reload() async {
    if (state.value == null) {
      state = const AsyncLoading<List<ConfirmedMemory>>();
      state = await AsyncValue.guard(_fetch);
      _lastReloadError = state.error;
      return;
    }
    try {
      state = AsyncData(await _fetch());
      _lastReloadError = null;
    } catch (error) {
      _lastReloadError = error;
    }
  }

  /// C-038 save a detail the owner confirmed (screen 03 card).
  Future<ConfirmedMemory> createMemory(
    CreateConfirmedMemoryRequest request,
  ) async {
    final created = await ref.read(apiProvider).createConfirmedMemory(request);
    final current = state.value;
    if (current != null) {
      state = AsyncData([created, ...current]);
    }
    return created;
  }

  /// C-039 correct a detail. An empty correction is refused by
  /// the server and the existing detail stays (FEAT-010).
  Future<ConfirmedMemory> updateMemory(
    String confirmedMemoryId,
    UpdateConfirmedMemoryRequest request,
  ) async {
    final updated = await ref
        .read(apiProvider)
        .updateConfirmedMemory(confirmedMemoryId, request);
    final current = state.value;
    if (current != null) {
      state = AsyncData([
        for (final m in current)
          if (m.id == updated.id) updated else m,
      ]);
    }
    return updated;
  }

  /// C-040 delete a detail from later sessions.
  Future<void> deleteMemory(String confirmedMemoryId) async {
    await ref.read(apiProvider).deleteConfirmedMemory(confirmedMemoryId);
    final current = state.value;
    if (current != null) {
      state = AsyncData([
        for (final m in current)
          if (m.id != confirmedMemoryId) m,
      ]);
    }
  }
}

final confirmedMemoryProvider =
    AsyncNotifierProvider<ConfirmedMemoryNotifier, List<ConfirmedMemory>>(
      ConfirmedMemoryNotifier.new,
    );

// ---------------------------------------------------------------------
// Approvals (screen 08, C-041..C-043 + C-047 notice, FEAT-007)
// ---------------------------------------------------------------------

class ApprovalsNotifier
    extends AsyncNotifier<List<ListApprovalRequestsResponseItem>> {
  Object? _lastReloadError;

  Object? get lastReloadError => _lastReloadError;

  @override
  Future<List<ListApprovalRequestsResponseItem>> build() async {
    await ref.watch(sessionRestoredProvider.future);
    return _fetch();
  }

  Future<List<ListApprovalRequestsResponseItem>> _fetch() =>
      ref.read(apiProvider).listApprovalRequests();

  Future<void> reload() async {
    if (state.value == null) {
      state = const AsyncLoading<List<ListApprovalRequestsResponseItem>>();
      state = await AsyncValue.guard(_fetch);
      _lastReloadError = state.error;
      return;
    }
    try {
      state = AsyncData(await _fetch());
      _lastReloadError = null;
    } catch (error) {
      _lastReloadError = error;
    }
  }

  /// C-042 read one exact request fresh for the decision sheet. The
  /// operation response class shares the list item projection shape, so
  /// normalize it to one UI type.
  Future<ListApprovalRequestsResponseItem> getRequest(
    String approvalRequestId,
  ) async {
    final fresh = await ref
        .read(apiProvider)
        .getApprovalRequest(approvalRequestId);
    return ListApprovalRequestsResponseItem.fromJson(fresh.toJson());
  }

  /// C-043 record approval/denial for the exact action. Errors
  /// propagate; the request stays pending in the sheet.
  Future<ListApprovalRequestsResponseItem> decide(
    String approvalRequestId,
    ApprovalRequestStatus status,
  ) async {
    final response = await ref
        .read(apiProvider)
        .recordApprovalDecision(approvalRequestId, status);
    final decided = ListApprovalRequestsResponseItem.fromJson(
      response.toJson(),
    );
    final current = state.value;
    if (current != null) {
      state = AsyncData([
        for (final r in current)
          if (r.id == decided.id) decided else r,
      ]);
    }
    return decided;
  }

  /// C-047 execution-result notice for an approved request.
  Future<ListConnectedActionsResponseItem?> executionFor(
    String approvalRequestId,
  ) async {
    final actions = await ref.read(apiProvider).listConnectedActions();
    for (final action in actions) {
      if (action.approvalRequestId == approvalRequestId) return action;
    }
    return null;
  }
}

final approvalsProvider =
    AsyncNotifierProvider<
      ApprovalsNotifier,
      List<ListApprovalRequestsResponseItem>
    >(ApprovalsNotifier.new);
