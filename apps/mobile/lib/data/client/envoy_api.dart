// Core Service client surface for screens 01 and 04 over the frozen
// mobile-to-core contracts (C-001..C-016, C-052). Entity and
// operation shapes come from the generated models in envoy_models.dart
// (issue #6, unchanged); the Dio implementation lives in
// dio_envoy_api.dart and Riverpod providers in providers.dart.

import '../envoy_models.dart';

/// The acting owner could not be reached; screens render their
/// declared offline state and keep cached reads.
class EnvoyOfflineException implements Exception {
  const EnvoyOfflineException();
}

/// A contract error envelope ({code, message}) mapped onto the
/// generated [ApiError], or a bare HTTP status.
class EnvoyApiException implements Exception {
  const EnvoyApiException({
    required this.statusCode,
    required this.code,
    required this.message,
  });

  final int statusCode;
  final String code;
  final String message;

  bool get isUnauthorized => statusCode == 401;
  bool get isNotFound => statusCode == 404;
  bool get isConflict => statusCode == 409;
  bool get isServerError => statusCode >= 500;

  @override
  String toString() => 'EnvoyApiException($statusCode, $code, $message)';
}

/// Operations screens 01, 02, 03, 04, 06, 07, 08 call
/// (C-001..C-023, C-028, C-031, C-032..C-047, C-052).
abstract class EnvoyApi {
  /// Account id of the signed-in owner, once known (C-001 / C-004).
  String? get currentAccountId;

  /// Host of the configured Core Service, for connectivity probes.
  String get coreHost;

  Future<SignInOwnerResponse> signIn(String email, String providerAccessToken);
  Future<RefreshSessionResponse> refreshSession(String refreshToken);
  Future<void> signOut();
  Future<GetCurrentAccountResponse> getMe();
  Future<PersonalAgent> provisionPersonalAgent();
  Future<PersonalAgent> getPersonalAgent();
  // Friendship responses are per-operation projections carrying
  // counterpartDisplayName (C-008..C-012 frozen-revision-1, #34).
  Future<List<ListFriendshipsResponseItem>> listFriendships();
  Future<InviteFriendshipResponse> inviteFriendship(String email);
  Future<GetFriendshipResponse> getFriendship(String friendshipId);
  Future<RespondToFriendshipConsentResponse> respondToConsent(
    String friendshipId,
    FriendshipAccountAConsentStatus consentStatus,
  );
  Future<BlockFriendshipResponse> blockFriendship(String friendshipId);
  Future<List<ListFriendGroupsResponseItem>> listFriendGroups();
  Future<CreateFriendGroupResponse> createFriendGroup(
    CreateFriendGroupRequest request,
  );
  Future<GetFriendGroupResponse> getFriendGroup(String friendGroupId);
  Future<UpdateFriendGroupResponse> updateFriendGroup(
    String friendGroupId,
    UpdateFriendGroupRequest request,
  );
  Future<SafetyReport> createSafetyReport(CreateSafetyReportRequest request);
  Future<UpdateCurrentAccountResponse> updateMe(
    UpdateCurrentAccountRequest request,
  );

  // Owner sessions and messages (C-017..C-022, FEAT-003).
  Future<List<OwnerSession>> listOwnerSessions();
  Future<OwnerSession> createOwnerSession();
  Future<OwnerSession> getOwnerSession(String ownerSessionId);
  Future<List<SessionMessage>> listSessionMessages(String ownerSessionId);
  Future<SessionMessage> sendSessionMessage(String ownerSessionId, String body);
  Future<List<SessionMessage>> searchOwnerSession(
    String ownerSessionId,
    String query,
  );

  // Friend-thread proposal and joining (C-023, C-024, C-028, C-031,
  // FEAT-003/FEAT-004). C-024/C-031 are called from screen 03's
  // add-participant proposal card.
  Future<FriendThread> createFriendThread(CreateFriendThreadRequest request);
  Future<List<FriendThread>> listFriendThreads();
  Future<ThreadParticipant> recordJoiningDecision(
    String friendThreadId,
    ThreadParticipantJoiningStatus joiningStatus,
  );
  Future<ThreadParticipant> addThreadParticipant(
    String friendThreadId,
    String accountId,
  );

  // Agent controls: policy, response design, spend limit via C-005
  // (C-032..C-036, FEAT-006).
  Future<List<PolicyRule>> listPolicyRules();
  Future<PolicyRule> createPolicyRule(CreatePolicyRuleRequest request);
  Future<PolicyRule> updatePolicyRule(
    String policyRuleId,
    UpdatePolicyRuleRequest request,
  );
  Future<ResponseDesign> getResponseDesign();
  Future<ResponseDesign> putResponseDesign(String instructionText);

  // Confirmed memory (C-037..C-040, FEAT-010).
  Future<List<ConfirmedMemory>> listConfirmedMemory();
  Future<ConfirmedMemory> createConfirmedMemory(
    CreateConfirmedMemoryRequest request,
  );
  Future<ConfirmedMemory> updateConfirmedMemory(
    String confirmedMemoryId,
    UpdateConfirmedMemoryRequest request,
  );
  Future<void> deleteConfirmedMemory(String confirmedMemoryId);

  // Approvals (C-041..C-043 rev1, FEAT-007): each response carries the
  // ApprovalRequest projection plus requesterDisplayName.
  Future<List<ListApprovalRequestsResponseItem>> listApprovalRequests({
    ApprovalRequestStatus? status,
  });
  Future<GetApprovalRequestResponse> getApprovalRequest(
    String approvalRequestId,
  );
  Future<RecordApprovalDecisionResponse> recordApprovalDecision(
    String approvalRequestId,
    ApprovalRequestStatus status,
  );

  // Connected accounts (C-044..C-046, FEAT-006/FEAT-008) and the
  // execution-result read (C-047).
  Future<List<ListConnectedAccountsResponseItem>> listConnectedAccounts();
  Future<ConnectConnectedAccountResponse> connectConnectedAccount(
    ConnectConnectedAccountRequest request,
  );
  Future<DisconnectConnectedAccountResponse> disconnectConnectedAccount(
    String connectedAccountId,
  );
  Future<List<ListConnectedActionsResponseItem>> listConnectedActions();
}
