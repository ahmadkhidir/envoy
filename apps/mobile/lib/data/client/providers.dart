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

/// Deferred identity-provider token seam (ADR-001 pin pending).
final tokenProviderProvider = Provider<ProviderAccessTokenProvider>(
  (ref) => const DefinedProviderAccessTokenProvider(),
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

enum AuthStatus { signedOut, submitting, signedIn, error, offline }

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

  /// C-001 sign-in then C-006 provisioning (idempotent, FEAT-001).
  /// Failures land in state; prior drafts stay in the screen.
  Future<void> signIn(String email) async {
    final previous = state.value;
    state = AsyncData(
      AuthSessionState(
        status: AuthStatus.submitting,
        accountId: previous?.accountId,
      ),
    );
    try {
      final token = await ref.read(tokenProviderProvider).accessTokenFor(email);
      final api = ref.read(apiProvider);
      final session = await api.signIn(email, token);
      await api.provisionPersonalAgent();
      state = AsyncData(
        AuthSessionState(
          status: AuthStatus.signedIn,
          accountId: session.account.id,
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
      state = AsyncData(
        AuthSessionState(
          status: AuthStatus.error,
          message: AppStrings.signInErrorServer,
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
