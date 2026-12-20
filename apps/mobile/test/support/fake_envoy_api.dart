// Controllable EnvoyApi fake for screen widget tests (issue #26).
// Records calls so tests assert state transitions on the wire
// contract (C-001..C-016, C-052), never rendered styling.

import 'dart:async';

import 'package:mobile/data/connectivity.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/client/session_store.dart';
import 'package:mobile/data/envoy_models.dart';

class FakeEnvoyApi implements EnvoyApi {
  FakeEnvoyApi({
    this.accountId = 'me-1',
    List<ListFriendshipsResponseItem>? friendships,
    List<ListFriendGroupsResponseItem>? groups,
  }) : friendships = friendships ?? [],
       groups = groups ?? [];

  @override
  String? currentAccountId;

  @override
  final String coreHost = 'localhost';

  String accountId;
  List<ListFriendshipsResponseItem> friendships;
  List<ListFriendGroupsResponseItem> groups;

  /// Optional per-method failures, consumed in order.
  final List<Object> signInFailures = [];
  final List<Object> inviteFailures = [];
  final List<Object> consentFailures = [];
  final List<Object> blockFailures = [];

  /// When set, signIn parks on this completer (loading-state tests).
  Completer<void>? signInGate;

  /// When set, listFriendships parks on this completer (loading tests).
  Completer<void>? listFriendshipsGate;

  /// Per-call listFriendships failures, consumed in order (gate tests).
  final List<Object> listFriendshipsFailures = [];

  /// Persistent listFriendships failure: every call throws this until
  /// cleared. Riverpod retries failed builds, so a finite queue drains
  /// and the screen leaves its error/offline state (gate tests).
  Object? listFriendshipsPersistentError;

  /// Persistent listFriendGroups failure, same contract as
  /// [listFriendshipsPersistentError] (#40 reload-offline tests).
  Object? listFriendGroupsPersistentError;

  final List<String> calls = [];
  final List<String> invitedEmails = [];
  final List<(String, FriendshipAccountAConsentStatus)> consentResponses = [];
  final List<String> blockedIds = [];
  final List<String> reportedAccountIds = [];
  CreateFriendGroupRequest? lastCreateGroup;
  (String, UpdateFriendGroupRequest)? lastUpdateGroup;

  int _groupSeq = 0;

  static final DateTime _now = DateTime.utc(2026, 12, 20);

  static ListFriendshipsResponseItem friendship({
    required String id,
    required String otherId,
    required String counterpartDisplayName,
    required String myWire,
    required String otherWire,
    String status = 'pending',
    String? blockedBy,
    bool meIsA = true,
  }) {
    return ListFriendshipsResponseItem(
      id: id,
      accountAId: meIsA ? 'me-1' : otherId,
      accountBId: meIsA ? otherId : 'me-1',
      accountAConsentStatus: FriendshipAccountAConsentStatus.fromWire(
        meIsA ? myWire : otherWire,
      ),
      accountBConsentStatus: FriendshipAccountBConsentStatus.fromWire(
        meIsA ? otherWire : myWire,
      ),
      blockedByAccountId: blockedBy,
      status: FriendshipStatus.fromWire(status),
      createdAt: _now,
      updatedAt: _now,
      counterpartDisplayName: counterpartDisplayName,
    );
  }

  static InviteFriendshipResponse _inviteResponse(
    ListFriendshipsResponseItem f,
  ) => InviteFriendshipResponse(
    id: f.id,
    accountAId: f.accountAId,
    accountBId: f.accountBId,
    accountAConsentStatus: f.accountAConsentStatus,
    accountBConsentStatus: f.accountBConsentStatus,
    blockedByAccountId: f.blockedByAccountId,
    status: f.status,
    createdAt: f.createdAt,
    updatedAt: f.updatedAt,
    counterpartDisplayName: f.counterpartDisplayName,
  );

  static GetFriendshipResponse _getResponse(ListFriendshipsResponseItem f) =>
      GetFriendshipResponse(
        id: f.id,
        accountAId: f.accountAId,
        accountBId: f.accountBId,
        accountAConsentStatus: f.accountAConsentStatus,
        accountBConsentStatus: f.accountBConsentStatus,
        blockedByAccountId: f.blockedByAccountId,
        status: f.status,
        createdAt: f.createdAt,
        updatedAt: f.updatedAt,
        counterpartDisplayName: f.counterpartDisplayName,
      );

  static RespondToFriendshipConsentResponse _respondResponse(
    ListFriendshipsResponseItem f,
  ) => RespondToFriendshipConsentResponse(
    id: f.id,
    accountAId: f.accountAId,
    accountBId: f.accountBId,
    accountAConsentStatus: f.accountAConsentStatus,
    accountBConsentStatus: f.accountBConsentStatus,
    blockedByAccountId: f.blockedByAccountId,
    status: f.status,
    createdAt: f.createdAt,
    updatedAt: f.updatedAt,
    counterpartDisplayName: f.counterpartDisplayName,
  );

  static BlockFriendshipResponse _blockResponse(
    ListFriendshipsResponseItem f,
  ) => BlockFriendshipResponse(
    id: f.id,
    accountAId: f.accountAId,
    accountBId: f.accountBId,
    accountAConsentStatus: f.accountAConsentStatus,
    accountBConsentStatus: f.accountBConsentStatus,
    blockedByAccountId: f.blockedByAccountId,
    status: f.status,
    createdAt: f.createdAt,
    updatedAt: f.updatedAt,
    counterpartDisplayName: f.counterpartDisplayName,
  );

  static SignInOwnerResponse _signInResponse(String email) {
    return SignInOwnerResponse(
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
      account: SignInOwnerResponseAccount(
        id: 'me-1',
        email: email,
        displayName: 'Me',
        status: AccountStatus.active,
        locale: 'en-US',
        createdAt: _now,
        updatedAt: _now,
      ),
    );
  }

  @override
  Future<SignInOwnerResponse> signIn(
    String email,
    String providerAccessToken,
  ) async {
    calls.add('signIn:$email');
    if (signInGate != null) await signInGate!.future;
    if (signInFailures.isNotEmpty) throw signInFailures.removeAt(0);
    currentAccountId = accountId;
    return _signInResponse(email);
  }

  @override
  Future<RefreshSessionResponse> refreshSession(String refreshToken) async {
    calls.add('refresh');
    return RefreshSessionResponse(
      accessToken: 'access-2',
      account: RefreshSessionResponseAccount(
        id: accountId,
        email: 'me@example.com',
        displayName: 'Me',
        status: AccountStatus.active,
        locale: 'en-US',
        createdAt: _now,
        updatedAt: _now,
      ),
    );
  }

  @override
  Future<void> signOut() async {
    calls.add('signOut');
    currentAccountId = null;
  }

  @override
  Future<GetCurrentAccountResponse> getMe() async {
    calls.add('getMe');
    currentAccountId = accountId;
    return GetCurrentAccountResponse(
      id: accountId,
      email: 'me@example.com',
      displayName: 'Me',
      status: AccountStatus.active,
      locale: 'en-US',
      createdAt: _now,
      updatedAt: _now,
    );
  }

  @override
  Future<PersonalAgent> provisionPersonalAgent() async {
    calls.add('provision');
    return PersonalAgent(
      id: 'agent-1',
      accountId: accountId,
      status: PersonalAgentStatus.active,
      createdAt: _now,
      updatedAt: _now,
    );
  }

  @override
  Future<PersonalAgent> getPersonalAgent() => provisionPersonalAgent();

  @override
  Future<List<ListFriendshipsResponseItem>> listFriendships() async {
    calls.add('listFriendships');
    if (listFriendshipsGate != null) await listFriendshipsGate!.future;
    if (listFriendshipsPersistentError != null) {
      throw listFriendshipsPersistentError!;
    }
    if (listFriendshipsFailures.isNotEmpty) {
      throw listFriendshipsFailures.removeAt(0);
    }
    return List.of(friendships);
  }

  @override
  Future<InviteFriendshipResponse> inviteFriendship(String email) async {
    calls.add('invite:$email');
    invitedEmails.add(email);
    if (inviteFailures.isNotEmpty) throw inviteFailures.removeAt(0);
    final local = email.split('@').first;
    final created = friendship(
      id: 'fs-invite-${friendships.length}',
      otherId: 'friend-${email.hashCode.abs() % 1000}',
      counterpartDisplayName: local.isEmpty
          ? local
          : '${local[0].toUpperCase()}${local.substring(1)}',
      myWire: 'consented',
      otherWire: 'pending',
    );
    friendships = [created, ...friendships];
    return _inviteResponse(created);
  }

  @override
  Future<GetFriendshipResponse> getFriendship(String friendshipId) async {
    return _getResponse(friendships.firstWhere((f) => f.id == friendshipId));
  }

  @override
  Future<RespondToFriendshipConsentResponse> respondToConsent(
    String friendshipId,
    FriendshipAccountAConsentStatus consentStatus,
  ) async {
    calls.add('consent:$friendshipId:${consentStatus.wireValue}');
    consentResponses.add((friendshipId, consentStatus));
    if (consentFailures.isNotEmpty) throw consentFailures.removeAt(0);
    final index = friendships.indexWhere((f) => f.id == friendshipId);
    final current = friendships[index];
    final meIsA = current.accountAId == accountId;
    final mine = consentStatus.wireValue;
    final theirsWire = meIsA
        ? current.accountBConsentStatus.wireValue
        : current.accountAConsentStatus.wireValue;
    final status = mine == 'consented' && theirsWire == 'consented'
        ? 'active'
        : mine == 'withdrawn'
        ? 'withdrawn'
        : current.status.wireValue;
    final updated = friendship(
      id: current.id,
      otherId: meIsA ? current.accountBId : current.accountAId,
      counterpartDisplayName: current.counterpartDisplayName,
      myWire: mine,
      otherWire: theirsWire,
      status: status,
      meIsA: meIsA,
    );
    friendships = [...friendships];
    friendships[index] = updated;
    return _respondResponse(updated);
  }

  @override
  Future<BlockFriendshipResponse> blockFriendship(String friendshipId) async {
    calls.add('block:$friendshipId');
    blockedIds.add(friendshipId);
    if (blockFailures.isNotEmpty) throw blockFailures.removeAt(0);
    final index = friendships.indexWhere((f) => f.id == friendshipId);
    final current = friendships[index];
    final meIsA = current.accountAId == accountId;
    final updated = friendship(
      id: current.id,
      otherId: meIsA ? current.accountBId : current.accountAId,
      counterpartDisplayName: current.counterpartDisplayName,
      myWire: meIsA
          ? current.accountAConsentStatus.wireValue
          : current.accountBConsentStatus.wireValue,
      otherWire: meIsA
          ? current.accountBConsentStatus.wireValue
          : current.accountAConsentStatus.wireValue,
      status: 'blocked',
      blockedBy: accountId,
      meIsA: meIsA,
    );
    friendships = [...friendships];
    friendships[index] = updated;
    return _blockResponse(updated);
  }

  @override
  Future<List<ListFriendGroupsResponseItem>> listFriendGroups() async {
    calls.add('listFriendGroups');
    if (listFriendGroupsPersistentError != null) {
      throw listFriendGroupsPersistentError!;
    }
    return List.of(groups);
  }

  @override
  Future<CreateFriendGroupResponse> createFriendGroup(
    CreateFriendGroupRequest request,
  ) async {
    calls.add('createGroup:${request.name}');
    lastCreateGroup = request;
    final created = CreateFriendGroupResponse(
      id: 'group-${_groupSeq++}',
      ownerAccountId: accountId,
      name: request.name,
      createdAt: _now,
      updatedAt: _now,
      memberAccountIds: request.memberAccountIds ?? const [],
    );
    groups = [
      ...groups,
      ListFriendGroupsResponseItem(
        id: created.id,
        ownerAccountId: created.ownerAccountId,
        name: created.name,
        createdAt: created.createdAt,
        updatedAt: created.updatedAt,
        memberAccountIds: created.memberAccountIds,
      ),
    ];
    return created;
  }

  @override
  Future<GetFriendGroupResponse> getFriendGroup(String friendGroupId) async {
    final group = groups.firstWhere((g) => g.id == friendGroupId);
    return GetFriendGroupResponse(
      id: group.id,
      ownerAccountId: group.ownerAccountId,
      name: group.name,
      createdAt: group.createdAt,
      updatedAt: group.updatedAt,
      memberAccountIds: group.memberAccountIds,
    );
  }

  @override
  Future<UpdateFriendGroupResponse> updateFriendGroup(
    String friendGroupId,
    UpdateFriendGroupRequest request,
  ) async {
    calls.add('updateGroup:$friendGroupId');
    lastUpdateGroup = (friendGroupId, request);
    groups = [
      for (final g in groups)
        if (g.id == friendGroupId)
          ListFriendGroupsResponseItem(
            id: g.id,
            ownerAccountId: g.ownerAccountId,
            name: request.name ?? g.name,
            createdAt: g.createdAt,
            updatedAt: g.updatedAt,
            memberAccountIds: request.memberAccountIds ?? g.memberAccountIds,
          )
        else
          g,
    ];
    final updated = groups.firstWhere((g) => g.id == friendGroupId);
    return UpdateFriendGroupResponse(
      id: updated.id,
      ownerAccountId: updated.ownerAccountId,
      name: updated.name,
      createdAt: updated.createdAt,
      updatedAt: updated.updatedAt,
      memberAccountIds: updated.memberAccountIds,
    );
  }

  @override
  Future<SafetyReport> createSafetyReport(
    CreateSafetyReportRequest request,
  ) async {
    calls.add('report:${request.reportedAccountId}');
    reportedAccountIds.add(request.reportedAccountId ?? '');
    return SafetyReport(
      id: 'report-1',
      reporterAccountId: accountId,
      reportedAccountId: request.reportedAccountId,
      status: SafetyReportStatus.open,
      createdAt: _now,
    );
  }
}

/// In-memory session store so widget tests never touch the real
/// secure-storage platform channel.
SessionStore memorySessionStore() =>
    SessionStore(storage: InMemoryTokenStorage());

/// Connectivity stub: always the same answer.
class FakeConnectivity implements ConnectivityChecker {
  const FakeConnectivity(this.online);

  final bool online;

  @override
  Future<bool> isOnline() async => online;
}
