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

/// Operations screens 01 and 04 call (C-001..C-016, C-052).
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
}
