// Controllable EnvoyApi fake for screen widget tests (issue #26).
// Records calls so tests assert state transitions on the wire
// contract (C-001..C-016, C-052), never rendered styling.

import 'dart:async';

import 'package:mobile/data/connectivity.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/client/session_store.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/features/friend_thread/thread_api.dart';
import 'package:mobile/features/action_log/action_log_api.dart';
import 'package:mobile/features/agent_controls/oauth_authorizer.dart';

class FakeEnvoyApi
    implements EnvoyApi, FriendThreadApi, ActionLogApi, OAuthAuthorizer {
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
  String? lastProviderAccessToken;
  final List<String> invitedEmails = [];
  final List<(String, FriendshipAccountAConsentStatus)> consentResponses = [];
  final List<String> blockedIds = [];
  final List<String> reportedAccountIds = [];
  CreateFriendGroupRequest? lastCreateGroup;
  (String, UpdateFriendGroupRequest)? lastUpdateGroup;

  int _groupSeq = 0;

  // --- Phase 2 stores (C-017..C-047) ---------------------------------
  List<OwnerSession> ownerSessions = [];
  final Map<String, List<SessionMessage>> sessionMessages = {};
  List<FriendThread> friendThreads = [];
  final Map<String, List<ThreadParticipant>> threadParticipants = {};
  final Map<String, List<ThreadMessage>> threadMessages = {};
  List<PolicyRule> policyRules = [];
  String? responseDesignText;
  List<ConfirmedMemory> memories = [];
  List<ListApprovalRequestsResponseItem> approvals = [];
  List<ListConnectedAccountsResponseItem> connectedAccounts = [];
  List<ListConnectedActionsResponseItem> connectedActions = [];
  List<ListActionLogResponseItem> actionLogEntries = [];
  int? spendLimitMinor;
  String? spendCurrency;

  final List<Object> createSessionFailures = [];
  final List<Object> sendMessageFailures = [];
  final List<Object> searchFailures = [];
  final List<Object> policyFailures = [];
  final List<Object> controlsFailures = [];
  final List<Object> memoryFailures = [];
  final List<Object> approvalFailures = [];
  final List<Object> getApprovalFailures = [];
  final List<Object> connectFailures = [];
  final List<Object> disconnectFailures = [];
  final List<Object> listActionLogFailures = [];
  final List<Object> getActionLogEntryFailures = [];
  final List<Object> undoFailures = [];
  final List<String> undoAttempts = [];
  String undoOutcome = 'undone';
  Object? actionLogPersistentError;
  Completer<void>? listActionLogGate;
  final List<Object> threadFailures = [];
  final List<Object> sendThreadFailures = [];
  final List<Object> controlFailures = [];
  final List<Object> safetyReportFailures = [];
  Object? threadDetailPersistentError;
  Completer<void>? threadDetailGate;

  Object? ownerSessionsPersistentError;
  Object? controlsPersistentError;
  Object? memoriesPersistentError;
  Object? approvalsPersistentError;

  /// Persistent listSessionMessages failure (Phase 2 gate, issue #48;
  /// also used by the screen 03 offline-initial tests, issue #60):
  /// every call throws this until cleared, same contract as
  /// [ownerSessionsPersistentError].
  Object? sessionMessagesPersistentError;

  /// Persistent listFriendThreads failure (screen 04 threads list
  /// error state, issue #61): every call throws this until cleared.
  Object? listFriendThreadsPersistentError;

  /// When set, the matching list call parks on this completer so the
  /// loading state can be rendered and judged (Phase 2 gate, #48).
  Completer<void>? listOwnerSessionsGate;
  Completer<void>? listSessionMessagesGate;
  Completer<void>? listPolicyRulesGate;
  Completer<void>? listMemoriesGate;
  Completer<void>? listApprovalsGate;

  /// When true, sendSessionMessage records the owner turn but the
  /// agent reply lands only via [releaseAgentReply] (working panel).
  bool holdAgentReply = false;

  /// Timestamp stamped on owner turns from [sendSessionMessage];
  /// defaults to the shared fixture instant. Screenshot goldens pin
  /// a local wall-clock value so the rendered bubble time is
  /// identical in every host timezone (issue #54).
  DateTime? sentMessageCreatedAt;
  final List<String> sentBodies = [];
  final List<CreateFriendThreadRequest> threadRequests = [];
  final List<(String, ThreadParticipantJoiningStatus)> joiningDecisions = [];
  final List<(String, String)> addedParticipants = [];
  final List<(String, String)> sentThreadBodies = [];
  final List<(String, ThreadParticipantControlMode)> controlModeChanges = [];
  final List<CreateSafetyReportRequest> safetyReports = [];
  final List<CreatePolicyRuleRequest> createdRules = [];
  final List<(String, UpdatePolicyRuleRequest)> updatedRules = [];
  final List<CreateConfirmedMemoryRequest> createdMemories = [];
  final List<(String, UpdateConfirmedMemoryRequest)> updatedMemories = [];
  final List<String> deletedMemories = [];
  final List<(String, ApprovalRequestStatus)> approvalDecisions = [];
  final List<ConnectConnectedAccountRequest> connectAttempts = [];
  final List<String> disconnectAttempts = [];
  String? lastSearchQuery;
  int _sessionSeq = 0;
  int _messageSeq = 0;
  int _ruleSeq = 0;
  int _memorySeq = 0;
  int _accountSeq = 0;
  int _actionLogSeq = 0;

  // OAuth system-browser seam (ADR-007): configuration and code are
  // controlled at the plugin boundary; no token ever crosses it.
  bool oauthConfigured = true;
  bool oauthCancelled = false;
  String oauthCode = 'auth-code-123';
  String oauthCodeVerifier = 'code-verifier-123';
  String oauthRedirectUri = 'com.example.mobile:/oauthredirect';
  Object? oauthFailure;
  List<String>? oauthMissingVariables;
  int oauthAttempts = 0;
  final List<ConnectedAccountProvider> oauthProviders = [];

  static OwnerSession ownerSession({
    required String id,
    String status = 'active',
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => OwnerSession(
    id: id,
    accountId: 'me-1',
    personalAgentId: 'agent-1',
    status: OwnerSessionStatus.fromWire(status),
    createdAt: createdAt ?? _now,
    updatedAt: updatedAt ?? createdAt ?? _now,
  );

  static SessionMessage sessionMessage({
    required String id,
    required String sessionId,
    required String senderKind,
    required String body,
    DateTime? createdAt,
  }) => SessionMessage(
    id: id,
    ownerSessionId: sessionId,
    senderKind: SessionMessageSenderKind.fromWire(senderKind),
    senderAccountId: 'me-1',
    senderPersonalAgentId: senderKind == 'personalAgent' ? 'agent-1' : null,
    body: body,
    createdAt: createdAt ?? _now,
  );

  static PolicyRule policyRule({
    required String id,
    String category = 'messaging',
    String scopeType = 'allFriends',
    String? scopeAccountId,
    String? scopeFriendGroupId,
    String effect = 'approvalRequired',
  }) => PolicyRule(
    id: id,
    accountId: 'me-1',
    personalAgentId: 'agent-1',
    actionCategory: PolicyRuleActionCategory.fromWire(category),
    scopeType: PolicyRuleScopeType.fromWire(scopeType),
    scopeAccountId: scopeAccountId,
    scopeFriendGroupId: scopeFriendGroupId,
    effect: PolicyRuleEffect.fromWire(effect),
    createdAt: _now,
    updatedAt: _now,
  );

  static ConfirmedMemory memory({
    required String id,
    String label = 'Preference',
    String detailText = 'Prefers quiet mornings',
  }) => ConfirmedMemory(
    id: id,
    accountId: 'me-1',
    personalAgentId: 'agent-1',
    label: label,
    detailText: detailText,
    status: ConfirmedMemoryStatus.active,
    confirmedAt: _now,
    updatedAt: _now,
  );

  static ListApprovalRequestsResponseItem approval({
    required String id,
    String actionSummary = 'Book the venue',
    String counterpartyLabel = 'Riverside Hall',
    String actionCategory = 'purchases',
    String actionType = 'purchase',
    int? amountMinor,
    String? amountCurrency,
    String? approvalReason,
    String status = 'pending',
    String requesterDisplayName = 'Me',
  }) => ListApprovalRequestsResponseItem(
    id: id,
    accountId: 'me-1',
    personalAgentId: 'agent-1',
    actionCategory: ApprovalRequestActionCategory.fromWire(actionCategory),
    actionType: ApprovalRequestActionType.fromWire(actionType),
    actionSummary: actionSummary,
    counterpartyLabel: counterpartyLabel,
    amountMinor: amountMinor,
    amountCurrency: amountCurrency,
    approvalReason: approvalReason == null
        ? null
        : ApprovalRequestApprovalReason.fromWire(approvalReason),
    status: ApprovalRequestStatus.fromWire(status),
    createdAt: _now,
    requesterDisplayName: requesterDisplayName,
  );

  static FriendThread friendThread({
    required String id,
    String purpose = 'Plan Friday dinner',
    String status = 'active',
    String negotiationStatus = 'proposed',
  }) => FriendThread(
    id: id,
    purpose: purpose,
    status: FriendThreadStatus.fromWire(status),
    negotiationStatus: FriendThreadNegotiationStatus.fromWire(
      negotiationStatus,
    ),
    createdAt: _now,
    updatedAt: _now,
  );

  static ThreadParticipant threadParticipant({
    required String threadId,
    required String accountId,
    String personalAgentId = 'agent-1',
    String joiningStatus = 'confirmed',
    String controlMode = 'agentActive',
    String? id,
  }) => ThreadParticipant(
    id: id ?? '$threadId-$accountId',
    friendThreadId: threadId,
    accountId: accountId,
    personalAgentId: personalAgentId,
    joiningStatus: ThreadParticipantJoiningStatus.fromWire(joiningStatus),
    controlMode: ThreadParticipantControlMode.fromWire(controlMode),
    confirmedAt: joiningStatus == 'confirmed' ? _now : null,
    createdAt: _now,
    updatedAt: _now,
  );

  static ThreadMessage threadMessage({
    required String id,
    required String threadId,
    String senderKind = 'personalAgent',
    String senderAccountId = 'me-1',
    String? senderPersonalAgentId,
    required String body,
    DateTime? createdAt,
  }) => ThreadMessage(
    id: id,
    friendThreadId: threadId,
    senderKind: ThreadMessageSenderKind.fromWire(senderKind),
    senderAccountId: senderAccountId,
    senderPersonalAgentId: senderKind == 'personalAgent'
        ? (senderPersonalAgentId ?? 'agent-1')
        : null,
    body: body,
    createdAt: createdAt ?? _now,
  );

  static ListConnectedAccountsResponseItem connectedAccount({
    required String id,
    String provider = 'google',
    String label = 'me@gmail.com',
    String status = 'connected',
  }) => ListConnectedAccountsResponseItem(
    id: id,
    accountId: 'me-1',
    provider: ConnectedAccountProvider.fromWire(provider),
    providerAccountLabel: label,
    status: ConnectedAccountStatus.fromWire(status),
    connectedAt: _now,
    updatedAt: _now,
  );

  static ListConnectedActionsResponseItem connectedAction({
    required String id,
    String connectedAccountId = 'acct-1',
    String? approvalRequestId,
    String actionType = 'emailSend',
    String targetSummary = 'Friday dinner plan to Maya',
    int? amountMinor,
    String? amountCurrency,
    String status = 'proposed',
    String? resultSummary,
  }) => ListConnectedActionsResponseItem(
    id: id,
    connectedAccountId: connectedAccountId,
    approvalRequestId: approvalRequestId,
    personalAgentId: 'agent-1',
    actionType: ConnectedActionActionType.fromWire(actionType),
    targetSummary: targetSummary,
    amountMinor: amountMinor,
    amountCurrency: amountCurrency,
    status: ConnectedActionStatus.fromWire(status),
    resultSummary: resultSummary,
    createdAt: _now,
  );

  static ListActionLogResponseItem actionLogEntry({
    required String id,
    String actorKind = 'personalAgent',
    String? actorDisplayName = 'Me',
    String summary = 'Sent Friday dinner plan to Maya.',
    String outcome = 'completed',
    String undoStatus = 'notApplicable',
    String? relatedEntryId,
    String? ownerSessionId,
    String? friendThreadId,
    String? approvalRequestId,
    String? connectedActionId,
    DateTime? createdAt,
  }) => ListActionLogResponseItem(
    id: id,
    accountId: 'me-1',
    personalAgentId: actorKind == 'personalAgent' ? 'agent-1' : null,
    actorKind: ActionLogEntryActorKind.fromWire(actorKind),
    ownerSessionId: ownerSessionId,
    friendThreadId: friendThreadId,
    approvalRequestId: approvalRequestId,
    connectedActionId: connectedActionId,
    summary: summary,
    outcome: ActionLogEntryOutcome.fromWire(outcome),
    undoStatus: ActionLogEntryUndoStatus.fromWire(undoStatus),
    relatedEntryId: relatedEntryId,
    createdAt: createdAt ?? _now,
    actorDisplayName: actorKind == 'personalAgent' ? actorDisplayName : null,
  );

  void releaseAgentReply(String sessionId, String body) {
    final list = sessionMessages.putIfAbsent(sessionId, () => []);
    list.add(
      sessionMessage(
        id: 'agent-held-${_messageSeq++}',
        sessionId: sessionId,
        senderKind: 'personalAgent',
        body: body,
        createdAt: _now.add(const Duration(minutes: 1)),
      ),
    );
  }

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
    lastProviderAccessToken = providerAccessToken;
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
      spendLimitMinor: spendLimitMinor,
      spendCurrency: spendCurrency,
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

  // --- Phase 2 contract surface --------------------------------------

  @override
  Future<UpdateCurrentAccountResponse> updateMe(
    UpdateCurrentAccountRequest request,
  ) async {
    calls.add('updateMe');
    if (controlsFailures.isNotEmpty) throw controlsFailures.removeAt(0);
    spendLimitMinor = request.spendLimitMinor;
    spendCurrency = request.spendCurrency;
    return UpdateCurrentAccountResponse(
      id: accountId,
      email: 'me@example.com',
      displayName: request.displayName ?? 'Me',
      status: AccountStatus.active,
      locale: 'en-US',
      spendLimitMinor: spendLimitMinor,
      spendCurrency: spendCurrency,
      createdAt: _now,
      updatedAt: _now,
    );
  }

  @override
  Future<List<OwnerSession>> listOwnerSessions() async {
    calls.add('listOwnerSessions');
    if (listOwnerSessionsGate != null) await listOwnerSessionsGate!.future;
    if (ownerSessionsPersistentError != null) {
      throw ownerSessionsPersistentError!;
    }
    return List.of(ownerSessions);
  }

  @override
  Future<OwnerSession> createOwnerSession() async {
    calls.add('createOwnerSession');
    if (createSessionFailures.isNotEmpty) {
      throw createSessionFailures.removeAt(0);
    }
    final created = ownerSession(id: 'session-${_sessionSeq++}');
    ownerSessions = [created, ...ownerSessions];
    sessionMessages.putIfAbsent(created.id, () => []);
    return created;
  }

  @override
  Future<OwnerSession> getOwnerSession(String ownerSessionId) async {
    calls.add('getOwnerSession:$ownerSessionId');
    return ownerSessions.firstWhere((s) => s.id == ownerSessionId);
  }

  @override
  Future<List<SessionMessage>> listSessionMessages(
    String ownerSessionId,
  ) async {
    calls.add('listSessionMessages:$ownerSessionId');
    if (listSessionMessagesGate != null) {
      await listSessionMessagesGate!.future;
    }
    if (sessionMessagesPersistentError != null) {
      throw sessionMessagesPersistentError!;
    }
    return List.of(sessionMessages[ownerSessionId] ?? const []);
  }

  @override
  Future<SessionMessage> sendSessionMessage(
    String ownerSessionId,
    String body,
  ) async {
    calls.add('sendSessionMessage:$ownerSessionId');
    sentBodies.add(body);
    if (sendMessageFailures.isNotEmpty) {
      throw sendMessageFailures.removeAt(0);
    }
    final owner = sessionMessage(
      id: 'msg-${_messageSeq++}',
      sessionId: ownerSessionId,
      senderKind: 'owner',
      body: body,
      createdAt: sentMessageCreatedAt ?? _now,
    );
    final list = sessionMessages.putIfAbsent(ownerSessionId, () => []);
    list.add(owner);
    if (!holdAgentReply) {
      list.add(
        sessionMessage(
          id: 'agent-for-${owner.id}',
          sessionId: ownerSessionId,
          senderKind: 'personalAgent',
          body: 'Your personal agent received: $body',
          createdAt: _now.add(const Duration(minutes: 1)),
        ),
      );
    }
    return owner;
  }

  @override
  Future<List<SessionMessage>> searchOwnerSession(
    String ownerSessionId,
    String query,
  ) async {
    calls.add('searchOwnerSession:$ownerSessionId:$query');
    lastSearchQuery = query;
    if (searchFailures.isNotEmpty) throw searchFailures.removeAt(0);
    final needle = query.toLowerCase();
    return (sessionMessages[ownerSessionId] ?? const [])
        .where((m) => m.body.toLowerCase().contains(needle))
        .toList();
  }

  @override
  Future<FriendThread> createFriendThread(
    CreateFriendThreadRequest request,
  ) async {
    calls.add('createFriendThread');
    threadRequests.add(request);
    if (threadFailures.isNotEmpty) throw threadFailures.removeAt(0);
    final thread = FriendThread(
      id: 'thread-${friendThreads.length}',
      purpose: request.purpose,
      status: FriendThreadStatus.pending,
      negotiationStatus: FriendThreadNegotiationStatus.proposed,
      createdAt: _now,
      updatedAt: _now,
    );
    friendThreads = [...friendThreads, thread];
    return thread;
  }

  @override
  Future<List<FriendThread>> listFriendThreads() async {
    calls.add('listFriendThreads');
    if (listFriendThreadsPersistentError != null) {
      throw listFriendThreadsPersistentError!;
    }
    return List.of(friendThreads);
  }

  @override
  Future<FriendThread> getFriendThread(String friendThreadId) async {
    calls.add('getFriendThread:$friendThreadId');
    if (threadDetailGate != null) await threadDetailGate!.future;
    if (threadDetailPersistentError != null) {
      throw threadDetailPersistentError!;
    }
    final match = friendThreads.where((t) => t.id == friendThreadId);
    if (match.isEmpty) {
      throw const EnvoyApiException(
        statusCode: 404,
        code: 'not_found',
        message: 'Friend thread not found.',
      );
    }
    return match.first;
  }

  @override
  Future<List<ThreadParticipant>> listThreadParticipants(
    String friendThreadId,
  ) async {
    calls.add('listThreadParticipants:$friendThreadId');
    if (threadDetailGate != null) await threadDetailGate!.future;
    if (threadDetailPersistentError != null) {
      throw threadDetailPersistentError!;
    }
    final existing = threadParticipants[friendThreadId];
    if (existing != null) return List.of(existing);
    final thread = friendThreads
        .where((t) => t.id == friendThreadId)
        .firstOrNull;
    final status = thread != null && thread.status == FriendThreadStatus.active
        ? 'confirmed'
        : 'invited';
    return [
      threadParticipant(
        threadId: friendThreadId,
        accountId: accountId,
        joiningStatus: status,
      ),
    ];
  }

  @override
  Future<List<ThreadMessage>> listThreadMessages(String friendThreadId) async {
    calls.add('listThreadMessages:$friendThreadId');
    if (threadDetailGate != null) await threadDetailGate!.future;
    if (threadDetailPersistentError != null) {
      throw threadDetailPersistentError!;
    }
    return List.of(threadMessages[friendThreadId] ?? const []);
  }

  @override
  Future<ThreadParticipant> recordJoiningDecision(
    String friendThreadId,
    ThreadParticipantJoiningStatus joiningStatus,
  ) async {
    calls.add('recordJoiningDecision:$friendThreadId');
    joiningDecisions.add((friendThreadId, joiningStatus));
    if (threadFailures.isNotEmpty) throw threadFailures.removeAt(0);
    final current = (await listThreadParticipants(friendThreadId)).firstWhere(
      (p) => p.accountId == accountId,
      orElse: () => threadParticipant(
        threadId: friendThreadId,
        accountId: accountId,
        joiningStatus: joiningStatus.wireValue,
      ),
    );
    final updated = threadParticipant(
      id: current.id,
      threadId: friendThreadId,
      accountId: current.accountId,
      personalAgentId: current.personalAgentId,
      joiningStatus: joiningStatus.wireValue,
      controlMode: current.controlMode.wireValue,
    );
    final list = List.of(threadParticipants[friendThreadId] ?? [current]);
    final index = list.indexWhere((p) => p.accountId == accountId);
    if (index >= 0) {
      list[index] = updated;
    } else {
      list.add(updated);
    }
    threadParticipants[friendThreadId] = list;
    return updated;
  }

  @override
  Future<ThreadMessage> sendThreadMessage(
    String friendThreadId,
    String body,
  ) async {
    calls.add('sendThreadMessage:$friendThreadId');
    sentThreadBodies.add((friendThreadId, body));
    if (sendThreadFailures.isNotEmpty) throw sendThreadFailures.removeAt(0);
    final message = threadMessage(
      id: 'thread-message-${_messageSeq++}',
      threadId: friendThreadId,
      senderKind: 'owner',
      senderAccountId: accountId,
      body: body,
    );
    threadMessages.putIfAbsent(friendThreadId, () => []).add(message);
    return message;
  }

  @override
  Future<ThreadParticipant> setThreadControlMode(
    String friendThreadId,
    ThreadParticipantControlMode controlMode,
  ) async {
    calls.add('setThreadControlMode:$friendThreadId:${controlMode.wireValue}');
    controlModeChanges.add((friendThreadId, controlMode));
    if (controlFailures.isNotEmpty) throw controlFailures.removeAt(0);
    final participants = await listThreadParticipants(friendThreadId);
    final current = participants.firstWhere(
      (p) => p.accountId == accountId,
      orElse: () =>
          threadParticipant(threadId: friendThreadId, accountId: accountId),
    );
    final updated = threadParticipant(
      id: current.id,
      threadId: friendThreadId,
      accountId: current.accountId,
      personalAgentId: current.personalAgentId,
      joiningStatus: current.joiningStatus.wireValue,
      controlMode: controlMode.wireValue,
    );
    final list = List.of(threadParticipants[friendThreadId] ?? [current]);
    final index = list.indexWhere((p) => p.accountId == accountId);
    if (index >= 0) {
      list[index] = updated;
    } else {
      list.add(updated);
    }
    threadParticipants[friendThreadId] = list;
    return updated;
  }

  @override
  Future<ThreadParticipant> addThreadParticipant(
    String friendThreadId,
    String accountId,
  ) async {
    calls.add('addThreadParticipant:$friendThreadId:$accountId');
    addedParticipants.add((friendThreadId, accountId));
    if (threadFailures.isNotEmpty) throw threadFailures.removeAt(0);
    return ThreadParticipant(
      id: 'participant-added',
      friendThreadId: friendThreadId,
      accountId: accountId,
      personalAgentId: 'agent-friend',
      joiningStatus: ThreadParticipantJoiningStatus.invited,
      controlMode: ThreadParticipantControlMode.agentActive,
      createdAt: _now,
      updatedAt: _now,
    );
  }

  @override
  Future<List<PolicyRule>> listPolicyRules() async {
    calls.add('listPolicyRules');
    if (listPolicyRulesGate != null) await listPolicyRulesGate!.future;
    if (controlsPersistentError != null) throw controlsPersistentError!;
    return List.of(policyRules);
  }

  @override
  Future<PolicyRule> createPolicyRule(CreatePolicyRuleRequest request) async {
    calls.add('createPolicyRule');
    createdRules.add(request);
    if (policyFailures.isNotEmpty) throw policyFailures.removeAt(0);
    final created = policyRule(
      id: 'rule-${_ruleSeq++}',
      category: request.actionCategory.wireValue,
      scopeType: request.scopeType.wireValue,
      scopeAccountId: request.scopeAccountId,
      scopeFriendGroupId: request.scopeFriendGroupId,
      effect: request.effect.wireValue,
    );
    policyRules = [...policyRules, created];
    return created;
  }

  @override
  Future<PolicyRule> updatePolicyRule(
    String policyRuleId,
    UpdatePolicyRuleRequest request,
  ) async {
    calls.add('updatePolicyRule:$policyRuleId');
    updatedRules.add((policyRuleId, request));
    if (policyFailures.isNotEmpty) throw policyFailures.removeAt(0);
    policyRules = [
      for (final r in policyRules)
        if (r.id == policyRuleId)
          policyRule(
            id: r.id,
            category:
                request.actionCategory?.wireValue ?? r.actionCategory.wireValue,
            scopeType: request.scopeType?.wireValue ?? r.scopeType.wireValue,
            scopeAccountId: request.scopeAccountId ?? r.scopeAccountId,
            scopeFriendGroupId:
                request.scopeFriendGroupId ?? r.scopeFriendGroupId,
            effect: request.effect?.wireValue ?? r.effect.wireValue,
          )
        else
          r,
    ];
    return policyRules.firstWhere((r) => r.id == policyRuleId);
  }

  @override
  Future<ResponseDesign> getResponseDesign() async {
    calls.add('getResponseDesign');
    if (controlsPersistentError != null) throw controlsPersistentError!;
    if (responseDesignText == null) {
      throw const EnvoyApiException(
        statusCode: 404,
        code: 'not_found',
        message: 'No response design saved yet.',
      );
    }
    return ResponseDesign(
      id: 'design-1',
      accountId: accountId,
      personalAgentId: 'agent-1',
      instructionText: responseDesignText!,
      createdAt: _now,
      updatedAt: _now,
    );
  }

  @override
  Future<ResponseDesign> putResponseDesign(String instructionText) async {
    calls.add('putResponseDesign:$instructionText');
    if (controlsFailures.isNotEmpty) throw controlsFailures.removeAt(0);
    responseDesignText = instructionText;
    return ResponseDesign(
      id: 'design-1',
      accountId: accountId,
      personalAgentId: 'agent-1',
      instructionText: instructionText,
      createdAt: _now,
      updatedAt: _now,
    );
  }

  @override
  Future<List<ConfirmedMemory>> listConfirmedMemory() async {
    calls.add('listConfirmedMemory');
    if (listMemoriesGate != null) await listMemoriesGate!.future;
    if (memoriesPersistentError != null) throw memoriesPersistentError!;
    return List.of(memories);
  }

  @override
  Future<ConfirmedMemory> createConfirmedMemory(
    CreateConfirmedMemoryRequest request,
  ) async {
    calls.add('createConfirmedMemory');
    createdMemories.add(request);
    if (memoryFailures.isNotEmpty) throw memoryFailures.removeAt(0);
    final created = memory(
      id: 'memory-${_memorySeq++}',
      label: request.label,
      detailText: request.detailText,
    );
    memories = [created, ...memories];
    return created;
  }

  @override
  Future<ConfirmedMemory> updateConfirmedMemory(
    String confirmedMemoryId,
    UpdateConfirmedMemoryRequest request,
  ) async {
    calls.add('updateConfirmedMemory:$confirmedMemoryId');
    updatedMemories.add((confirmedMemoryId, request));
    if (memoryFailures.isNotEmpty) throw memoryFailures.removeAt(0);
    final index = memories.indexWhere((m) => m.id == confirmedMemoryId);
    final current = memories[index];
    final updated = ConfirmedMemory(
      id: current.id,
      accountId: current.accountId,
      personalAgentId: current.personalAgentId,
      sourceOwnerSessionId: current.sourceOwnerSessionId,
      label: request.label ?? current.label,
      detailText: request.detailText ?? current.detailText,
      status: current.status,
      confirmedAt: current.confirmedAt,
      updatedAt: _now,
    );
    memories = [...memories];
    memories[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteConfirmedMemory(String confirmedMemoryId) async {
    calls.add('deleteConfirmedMemory:$confirmedMemoryId');
    deletedMemories.add(confirmedMemoryId);
    if (memoryFailures.isNotEmpty) throw memoryFailures.removeAt(0);
    memories = [
      for (final m in memories)
        if (m.id != confirmedMemoryId) m,
    ];
  }

  @override
  Future<List<ListApprovalRequestsResponseItem>> listApprovalRequests({
    ApprovalRequestStatus? status,
  }) async {
    calls.add('listApprovalRequests');
    if (listApprovalsGate != null) await listApprovalsGate!.future;
    if (approvalsPersistentError != null) throw approvalsPersistentError!;
    if (status == null) return List.of(approvals);
    return approvals.where((a) => a.status == status).toList();
  }

  @override
  Future<GetApprovalRequestResponse> getApprovalRequest(
    String approvalRequestId,
  ) async {
    calls.add('getApprovalRequest:$approvalRequestId');
    if (getApprovalFailures.isNotEmpty) {
      throw getApprovalFailures.removeAt(0);
    }
    final current = approvals.firstWhere((a) => a.id == approvalRequestId);
    return GetApprovalRequestResponse.fromJson(current.toJson());
  }

  @override
  Future<RecordApprovalDecisionResponse> recordApprovalDecision(
    String approvalRequestId,
    ApprovalRequestStatus status,
  ) async {
    calls.add('recordApprovalDecision:$approvalRequestId');
    approvalDecisions.add((approvalRequestId, status));
    if (approvalFailures.isNotEmpty) throw approvalFailures.removeAt(0);
    final index = approvals.indexWhere((a) => a.id == approvalRequestId);
    final current = approvals[index];
    final decided = ListApprovalRequestsResponseItem(
      id: current.id,
      accountId: current.accountId,
      personalAgentId: current.personalAgentId,
      ownerSessionId: current.ownerSessionId,
      friendThreadId: current.friendThreadId,
      actionCategory: current.actionCategory,
      actionType: current.actionType,
      actionSummary: current.actionSummary,
      counterpartyLabel: current.counterpartyLabel,
      amountMinor: current.amountMinor,
      amountCurrency: current.amountCurrency,
      approvalReason: current.approvalReason,
      status: status,
      decidedAt: _now,
      createdAt: current.createdAt,
      requesterDisplayName: current.requesterDisplayName,
    );
    approvals = [...approvals];
    approvals[index] = decided;
    return RecordApprovalDecisionResponse.fromJson(decided.toJson());
  }

  @override
  Future<List<ListConnectedAccountsResponseItem>>
  listConnectedAccounts() async {
    calls.add('listConnectedAccounts');
    if (controlsPersistentError != null) throw controlsPersistentError!;
    return List.of(connectedAccounts);
  }

  @override
  Future<ConnectConnectedAccountResponse> connectConnectedAccount(
    ConnectConnectedAccountRequest request,
  ) async {
    final provider = request.provider;
    calls.add('connectConnectedAccount:${provider.wireValue}');
    connectAttempts.add(request);
    if (connectFailures.isNotEmpty) throw connectFailures.removeAt(0);
    final created = ConnectConnectedAccountResponse(
      id: 'connected-${_accountSeq++}',
      accountId: accountId,
      provider: provider,
      providerAccountLabel: provider == ConnectedAccountProvider.google
          ? 'me@gmail.com'
          : 'me@outlook.com',
      status: ConnectedAccountStatus.connected,
      connectedAt: _now,
      updatedAt: _now,
    );
    connectedAccounts = [
      ...connectedAccounts,
      ListConnectedAccountsResponseItem(
        id: created.id,
        accountId: created.accountId,
        provider: created.provider,
        providerAccountLabel: created.providerAccountLabel,
        status: created.status,
        connectedAt: created.connectedAt,
        updatedAt: created.updatedAt,
      ),
    ];
    return created;
  }

  @override
  Future<DisconnectConnectedAccountResponse> disconnectConnectedAccount(
    String connectedAccountId,
  ) async {
    calls.add('disconnectConnectedAccount:$connectedAccountId');
    disconnectAttempts.add(connectedAccountId);
    if (disconnectFailures.isNotEmpty) {
      throw disconnectFailures.removeAt(0);
    }
    connectedAccounts = [
      for (final a in connectedAccounts)
        if (a.id == connectedAccountId)
          ListConnectedAccountsResponseItem(
            id: a.id,
            accountId: a.accountId,
            provider: a.provider,
            providerAccountLabel: a.providerAccountLabel,
            status: ConnectedAccountStatus.revoked,
            connectedAt: a.connectedAt,
            revokedAt: _now,
            updatedAt: _now,
          )
        else
          a,
    ];
    final updated = connectedAccounts.firstWhere(
      (a) => a.id == connectedAccountId,
    );
    return DisconnectConnectedAccountResponse(
      id: updated.id,
      accountId: updated.accountId,
      provider: updated.provider,
      providerAccountLabel: updated.providerAccountLabel,
      status: updated.status,
      connectedAt: updated.connectedAt,
      revokedAt: updated.revokedAt,
      updatedAt: updated.updatedAt,
    );
  }

  @override
  Future<List<ListConnectedActionsResponseItem>> listConnectedActions() async {
    calls.add('listConnectedActions');
    return List.of(connectedActions);
  }

  @override
  Future<GetConnectedActionResponse> getConnectedAction(
    String connectedActionId,
  ) async {
    calls.add('getConnectedAction:$connectedActionId');
    final action = connectedActions.firstWhere(
      (a) => a.id == connectedActionId,
      orElse: () => throw const EnvoyApiException(
        statusCode: 404,
        code: 'not_found',
        message: 'Connected action not found.',
      ),
    );
    return GetConnectedActionResponse(
      id: action.id,
      connectedAccountId: action.connectedAccountId,
      approvalRequestId: action.approvalRequestId,
      personalAgentId: action.personalAgentId,
      actionType: action.actionType,
      targetSummary: action.targetSummary,
      amountMinor: action.amountMinor,
      amountCurrency: action.amountCurrency,
      status: action.status,
      resultSummary: action.resultSummary,
      createdAt: action.createdAt,
      completedAt: action.completedAt,
    );
  }

  @override
  Future<List<ListActionLogResponseItem>> listActionLog() async {
    calls.add('listActionLog');
    if (listActionLogGate != null) await listActionLogGate!.future;
    if (actionLogPersistentError != null) throw actionLogPersistentError!;
    if (listActionLogFailures.isNotEmpty) {
      throw listActionLogFailures.removeAt(0);
    }
    return List.of(actionLogEntries);
  }

  @override
  Future<GetActionLogEntryResponse> getActionLogEntry(
    String actionLogEntryId,
  ) async {
    calls.add('getActionLogEntry:$actionLogEntryId');
    if (getActionLogEntryFailures.isNotEmpty) {
      throw getActionLogEntryFailures.removeAt(0);
    }
    final current = actionLogEntries.firstWhere(
      (entry) => entry.id == actionLogEntryId,
      orElse: () => throw const EnvoyApiException(
        statusCode: 404,
        code: 'not_found',
        message: 'Action log entry not found.',
      ),
    );
    return GetActionLogEntryResponse.fromJson(current.toJson());
  }

  @override
  Future<ActionLogEntry> undoActionLogEntry(String actionLogEntryId) async {
    calls.add('undoActionLogEntry:$actionLogEntryId');
    undoAttempts.add(actionLogEntryId);
    if (undoFailures.isNotEmpty) throw undoFailures.removeAt(0);
    final original = actionLogEntries.firstWhere(
      (entry) => entry.id == actionLogEntryId,
    );
    final outcome = undoOutcome;
    // Server appends an owner undo entry tied to the original
    // (action-log-service.ts appendUndoEntry, C-051).
    final appended = ActionLogEntry(
      id: 'log-undo-${_actionLogSeq++}',
      accountId: original.accountId,
      personalAgentId: original.personalAgentId,
      actorKind: ActionLogEntryActorKind.owner,
      ownerSessionId: original.ownerSessionId,
      friendThreadId: original.friendThreadId,
      approvalRequestId: original.approvalRequestId,
      connectedActionId: original.connectedActionId,
      summary: outcome == 'undone'
          ? 'Undid: ${original.summary}'
          : 'Undo: ${original.summary}',
      outcome: ActionLogEntryOutcome.fromWire(outcome),
      undoStatus: switch (outcome) {
        'undone' => ActionLogEntryUndoStatus.undone,
        'undoUnavailable' => ActionLogEntryUndoStatus.unavailable,
        'failed' => ActionLogEntryUndoStatus.failed,
        _ => ActionLogEntryUndoStatus.undone,
      },
      relatedEntryId: original.id,
      createdAt: original.createdAt.add(const Duration(minutes: 1)),
    );
    final appendedItem = ListActionLogResponseItem.fromJson({
      ...appended.toJson(),
      if (original.actorDisplayName != null)
        'actorDisplayName': original.actorDisplayName,
    });
    actionLogEntries = [appendedItem, ...actionLogEntries];
    return appended;
  }

  @override
  Future<OAuthAuthorizationResult?> authorize(
    ConnectedAccountProvider provider,
  ) async {
    oauthAttempts++;
    oauthProviders.add(provider);
    if (oauthFailure != null) throw oauthFailure!;
    if (!oauthConfigured) {
      throw OAuthProviderNotConfiguredException(
        provider: provider,
        missingVariables:
            oauthMissingVariables ??
            [
              provider == ConnectedAccountProvider.google
                  ? 'ENVOY_GOOGLE_OAUTH_CLIENT_ID'
                  : 'ENVOY_MICROSOFT_OAUTH_CLIENT_ID',
              'ENVOY_OAUTH_REDIRECT_URI',
            ],
      );
    }
    if (oauthCancelled) return null;
    return OAuthAuthorizationResult(
      authorizationCode: oauthCode,
      codeVerifier: oauthCodeVerifier,
      redirectUri: oauthRedirectUri,
    );
  }

  @override
  Future<SafetyReport> createSafetyReport(
    CreateSafetyReportRequest request,
  ) async {
    calls.add(
      'report:${request.reportedAccountId ?? request.reportedFriendThreadId}',
    );
    safetyReports.add(request);
    reportedAccountIds.add(request.reportedAccountId ?? '');
    if (safetyReportFailures.isNotEmpty) {
      throw safetyReportFailures.removeAt(0);
    }
    return SafetyReport(
      id: 'report-1',
      reporterAccountId: accountId,
      reportedAccountId: request.reportedAccountId,
      reportedFriendThreadId: request.reportedFriendThreadId,
      status: SafetyReportStatus.open,
      createdAt: _now,
    );
  }
}

/// In-memory session store so widget tests never touch the real
/// secure-storage platform channel.
SessionStore memorySessionStore() =>
    SessionStore(storage: InMemoryTokenStorage());

/// Fake Firebase token provider for widget tests (ADR-005): the
/// production path uses [PluginFirebaseAuthGateway]; tests inject
/// this at the token-provider boundary and assert the ID token
/// reaches C-001. Failure queues mirror the sign-in error states.
class FakeProviderAccessTokenProvider implements ProviderAccessTokenProvider {
  FakeProviderAccessTokenProvider({this.configured = true});

  bool configured;
  final List<Object> emailFailures = [];
  final List<Object> googleFailures = [];
  Completer<void>? gate;
  final List<String> emailAttempts = [];
  int googleAttempts = 0;

  @override
  bool get isConfigured => configured;

  @override
  Future<ProviderSignIn?> signInWithEmail(String email, String password) async {
    emailAttempts.add(email);
    if (gate != null) await gate!.future;
    if (emailFailures.isNotEmpty) throw emailFailures.removeAt(0);
    if (!configured) throw const FirebaseNotConfiguredException();
    return ProviderSignIn(email: email, idToken: 'fake-firebase-id-token');
  }

  @override
  Future<ProviderSignIn?> signInWithGoogle() async {
    googleAttempts++;
    if (gate != null) await gate!.future;
    if (googleFailures.isNotEmpty) throw googleFailures.removeAt(0);
    if (!configured) throw const FirebaseNotConfiguredException();
    return const ProviderSignIn(
      email: 'me@example.com',
      idToken: 'fake-firebase-id-token',
    );
  }
}

/// Connectivity stub: always the same answer.
class FakeConnectivity implements ConnectivityChecker {
  const FakeConnectivity(this.online);

  final bool online;

  @override
  Future<bool> isOnline() async => online;
}
