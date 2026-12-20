// Dio implementation of [EnvoyApi] (C-001..C-016, C-052, ADR-004).
// An interceptor injects the bearer token from [SessionStore] and
// performs one C-002 refresh-and-retry on 401 (NFR-017); contract
// error envelopes map onto the generated [ApiError]; connectivity
// failures map to [EnvoyOfflineException]. The base URL is configured
// here (constructor, or ENVOY_API_BASE_URL at build time — there is
// no hard-coded host beyond the documented dev default).

import 'package:dio/dio.dart';

import '../envoy_models.dart';
import 'envoy_api.dart';
import 'session_store.dart';

class DioEnvoyApi implements EnvoyApi {
  DioEnvoyApi({SessionStore? sessionStore, Dio? dio, String? baseUrl})
    : store = sessionStore ?? SessionStore(),
      dio = dio ?? Dio() {
    this.dio.options = BaseOptions(
      baseUrl: baseUrl ?? defaultBaseUrl(),
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      contentType: Headers.jsonContentType,
      responseType: ResponseType.json,
    );
    this.dio.interceptors.add(_AuthInterceptor(this));
  }

  factory DioEnvoyApi.defaultClient() => DioEnvoyApi();

  /// Build-time configuration (`--dart-define=ENVOY_API_BASE_URL=…`,
  /// e.g. http://10.0.2.2:3000 on the Android emulator). The fallback
  /// is the desktop/web dev default only.
  static String defaultBaseUrl() {
    return const String.fromEnvironment(
      'ENVOY_API_BASE_URL',
      defaultValue: 'http://localhost:3000',
    );
  }

  final SessionStore store;
  final Dio dio;

  @override
  String? get currentAccountId => store.accountId;

  @override
  String get coreHost => Uri.parse(dio.options.baseUrl).host;

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on DioException catch (error) {
      throw _mapError(error);
    }
  }

  Object _mapError(DioException error) {
    final type = error.type;
    if (type == DioExceptionType.connectionError ||
        type == DioExceptionType.connectionTimeout ||
        type == DioExceptionType.sendTimeout ||
        type == DioExceptionType.receiveTimeout ||
        type == DioExceptionType.transformTimeout) {
      return const EnvoyOfflineException();
    }
    final response = error.response;
    if (response != null) {
      final status = response.statusCode ?? 0;
      final data = response.data;
      if (data is Map<String, dynamic>) {
        try {
          final apiError = ApiError.fromJson(data);
          return EnvoyApiException(
            statusCode: status,
            code: apiError.code,
            message: apiError.message,
          );
        } catch (_) {
          // Fall through to the status-derived mapping.
        }
      }
      return EnvoyApiException(
        statusCode: status,
        code: 'http_$status',
        message: error.message ?? 'The request failed.',
      );
    }
    return const EnvoyOfflineException();
  }

  Future<RefreshSessionResponse> _refreshRaw(String refreshToken) async {
    // Public path: the interceptor attaches no stale bearer and
    // never retries this call, so the shared Dio is safe here.
    final response = await dio.post<Map<String, dynamic>>(
      '/auth/session/refresh',
      data: RefreshSessionRequest(refreshToken: refreshToken).toJson(),
    );
    final parsed = RefreshSessionResponse.fromJson(response.data!);
    await store.save(
      accessToken: parsed.accessToken,
      refreshToken: parsed.refreshToken,
      accountId: parsed.account.id,
      accountEmail: parsed.account.email,
    );
    return parsed;
  }

  @override
  Future<SignInOwnerResponse> signIn(String email, String providerAccessToken) {
    return _guard(() async {
      final response = await dio.post<Map<String, dynamic>>(
        '/auth/sign-in',
        data: SignInOwnerRequest(
          email: email,
          providerAccessToken: providerAccessToken,
        ).toJson(),
      );
      final parsed = SignInOwnerResponse.fromJson(response.data!);
      await store.save(
        accessToken: parsed.accessToken,
        refreshToken: parsed.refreshToken,
        accountId: parsed.account.id,
        accountEmail: parsed.account.email,
      );
      return parsed;
    });
  }

  @override
  Future<RefreshSessionResponse> refreshSession(String refreshToken) {
    return _guard(() => _refreshRaw(refreshToken));
  }

  @override
  Future<void> signOut() async {
    try {
      await dio.post<void>('/auth/sign-out');
    } finally {
      await store.clear();
    }
  }

  @override
  Future<GetCurrentAccountResponse> getMe() {
    return _guard(() async {
      final response = await dio.get<Map<String, dynamic>>('/me');
      final parsed = GetCurrentAccountResponse.fromJson(response.data!);
      store.accountId = parsed.id;
      store.accountEmail = parsed.email;
      return parsed;
    });
  }

  @override
  Future<PersonalAgent> provisionPersonalAgent() {
    // C-006 is idempotent: a repeat returns the existing agent and
    // never creates a second one (FEAT-001).
    return _guard(() async {
      final response = await dio.post<Map<String, dynamic>>(
        '/me/personal-agent',
      );
      return PersonalAgent.fromJson(response.data!);
    });
  }

  @override
  Future<PersonalAgent> getPersonalAgent() {
    return _guard(() async {
      final response = await dio.get<Map<String, dynamic>>(
        '/me/personal-agent',
      );
      return PersonalAgent.fromJson(response.data!);
    });
  }

  @override
  Future<List<ListFriendshipsResponseItem>> listFriendships() {
    return _guard(() async {
      final response = await dio.get<List<dynamic>>('/friendships');
      return response.data!
          .map(
            (item) => ListFriendshipsResponseItem.fromJson(
              item as Map<String, dynamic>,
            ),
          )
          .toList();
    });
  }

  @override
  Future<InviteFriendshipResponse> inviteFriendship(String email) {
    return _guard(() async {
      final response = await dio.post<Map<String, dynamic>>(
        '/friendships',
        data: InviteFriendshipRequest(email: email).toJson(),
      );
      return InviteFriendshipResponse.fromJson(response.data!);
    });
  }

  @override
  Future<GetFriendshipResponse> getFriendship(String friendshipId) {
    return _guard(() async {
      final response = await dio.get<Map<String, dynamic>>(
        '/friendships/$friendshipId',
      );
      return GetFriendshipResponse.fromJson(response.data!);
    });
  }

  @override
  Future<RespondToFriendshipConsentResponse> respondToConsent(
    String friendshipId,
    FriendshipAccountAConsentStatus consentStatus,
  ) {
    return _guard(() async {
      final response = await dio.post<Map<String, dynamic>>(
        '/friendships/$friendshipId/consent-response',
        data: RespondToFriendshipConsentRequest(consentStatus: consentStatus)
            .toJson(),
      );
      return RespondToFriendshipConsentResponse.fromJson(response.data!);
    });
  }

  @override
  Future<BlockFriendshipResponse> blockFriendship(String friendshipId) {
    return _guard(() async {
      final response = await dio.post<Map<String, dynamic>>(
        '/friendships/$friendshipId/block',
      );
      return BlockFriendshipResponse.fromJson(response.data!);
    });
  }

  @override
  Future<List<ListFriendGroupsResponseItem>> listFriendGroups() {
    return _guard(() async {
      final response = await dio.get<List<dynamic>>('/friend-groups');
      return response.data!
          .map(
            (item) => ListFriendGroupsResponseItem.fromJson(
              item as Map<String, dynamic>,
            ),
          )
          .toList();
    });
  }

  @override
  Future<CreateFriendGroupResponse> createFriendGroup(
    CreateFriendGroupRequest request,
  ) {
    return _guard(() async {
      final response = await dio.post<Map<String, dynamic>>(
        '/friend-groups',
        data: request.toJson(),
      );
      return CreateFriendGroupResponse.fromJson(response.data!);
    });
  }

  @override
  Future<GetFriendGroupResponse> getFriendGroup(String friendGroupId) {
    return _guard(() async {
      final response = await dio.get<Map<String, dynamic>>(
        '/friend-groups/$friendGroupId',
      );
      return GetFriendGroupResponse.fromJson(response.data!);
    });
  }

  @override
  Future<UpdateFriendGroupResponse> updateFriendGroup(
    String friendGroupId,
    UpdateFriendGroupRequest request,
  ) {
    return _guard(() async {
      final response = await dio.patch<Map<String, dynamic>>(
        '/friend-groups/$friendGroupId',
        data: request.toJson(),
      );
      return UpdateFriendGroupResponse.fromJson(response.data!);
    });
  }

  @override
  Future<SafetyReport> createSafetyReport(CreateSafetyReportRequest request) {
    return _guard(() async {
      final response = await dio.post<Map<String, dynamic>>(
        '/safety-reports',
        data: request.toJson(),
      );
      return SafetyReport.fromJson(response.data!);
    });
  }
}

/// Bearer injection plus one C-002 refresh-and-retry on 401. Sign-in
/// and refresh paths never carry (or retry with) a stale token. A
/// rejected refresh clears the secure-backed session and surfaces
/// the original 401 to the caller.
class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this._api);

  final DioEnvoyApi _api;

  static bool _isPublicPath(String path) =>
      path.endsWith('/auth/sign-in') || path.endsWith('/auth/session/refresh');

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final token = _api.store.accessToken;
    if (token != null && !_isPublicPath(options.path)) {
      options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final isAuthFailure = err.response?.statusCode == 401;
    final alreadyRetried = err.requestOptions.extra['retried'] == true;
    final refreshToken = _api.store.refreshToken;
    if (!isAuthFailure ||
        alreadyRetried ||
        refreshToken == null ||
        _isPublicPath(err.requestOptions.path)) {
      handler.next(err);
      return;
    }
    try {
      await _api._refreshRaw(refreshToken);
    } catch (_) {
      await _api.store.clear();
      handler.next(err);
      return;
    }
    final options = err.requestOptions;
    options.headers['Authorization'] = 'Bearer ${_api.store.accessToken}';
    options.extra['retried'] = true;
    try {
      final response = await _api.dio.fetch<dynamic>(options);
      handler.resolve(response);
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }
}
