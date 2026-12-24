// Friend-thread transport surface for Screen 04 and Screen 05
// (C-024..C-031, FEAT-004/FEAT-005). The shared [EnvoyApi] client
// surface in lib/data/client covers only the earlier operations, so
// the thread operations live here and adapt the authenticated Dio
// instance of [DioEnvoyApi] when it is the active client. Test fakes
// implement [FriendThreadApi] directly. Errors map to the same
// [EnvoyOfflineException] / [EnvoyApiException] types the screens
// already render.

import 'package:dio/dio.dart';

import '../../data/client/dio_envoy_api.dart';
import '../../data/client/envoy_api.dart';
import '../../data/envoy_models.dart';

/// Operations C-024..C-031 used by the friend-thread flows.
abstract class FriendThreadApi {
  /// C-024: list friend threads the acting owner's agent is invited to
  /// or joined.
  Future<List<FriendThread>> listFriendThreads();

  /// C-025: read one friend thread.
  Future<FriendThread> getFriendThread(String friendThreadId);

  /// C-026: list participants of a thread.
  Future<List<ThreadParticipant>> listThreadParticipants(String friendThreadId);

  /// C-027: list messages visible to the acting owner.
  Future<List<ThreadMessage>> listThreadMessages(String friendThreadId);

  /// C-028: confirm or decline only the acting owner's agent joining.
  Future<ThreadParticipant> recordJoiningDecision(
    String friendThreadId,
    ThreadParticipantJoiningStatus joiningStatus,
  );

  /// C-029: send the owner's takeover message.
  Future<ThreadMessage> sendThreadMessage(String friendThreadId, String body);

  /// C-030: take over a thread or return control to the agent.
  Future<ThreadParticipant> setThreadControlMode(
    String friendThreadId,
    ThreadParticipantControlMode controlMode,
  );

  /// C-031: confirm adding a participant to a thread.
  Future<ThreadParticipant> addThreadParticipant(
    String friendThreadId,
    String accountId,
  );
}

/// Adapts the authenticated [DioEnvoyApi] instance to the thread
/// operations whose methods are not on the generated [EnvoyApi]
/// interface yet.
class DioFriendThreadApi implements FriendThreadApi {
  DioFriendThreadApi(this._client);

  final DioEnvoyApi _client;

  Dio get _dio => _client.dio;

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

  @override
  Future<List<FriendThread>> listFriendThreads() {
    return _guard(() async {
      final response = await _dio.get<List<dynamic>>('/friend-threads');
      return response.data!
          .map((item) => FriendThread.fromJson(item as Map<String, dynamic>))
          .toList();
    });
  }

  @override
  Future<FriendThread> getFriendThread(String friendThreadId) {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/friend-threads/$friendThreadId',
      );
      return FriendThread.fromJson(response.data!);
    });
  }

  @override
  Future<List<ThreadParticipant>> listThreadParticipants(
    String friendThreadId,
  ) {
    return _guard(() async {
      final response = await _dio.get<List<dynamic>>(
        '/friend-threads/$friendThreadId/participants',
      );
      return response.data!
          .map(
            (item) => ThreadParticipant.fromJson(item as Map<String, dynamic>),
          )
          .toList();
    });
  }

  @override
  Future<List<ThreadMessage>> listThreadMessages(String friendThreadId) {
    return _guard(() async {
      final response = await _dio.get<List<dynamic>>(
        '/friend-threads/$friendThreadId/messages',
      );
      return response.data!
          .map((item) => ThreadMessage.fromJson(item as Map<String, dynamic>))
          .toList();
    });
  }

  @override
  Future<ThreadParticipant> recordJoiningDecision(
    String friendThreadId,
    ThreadParticipantJoiningStatus joiningStatus,
  ) {
    return _guard(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/friend-threads/$friendThreadId/joining-decision',
        data: RecordJoiningDecisionRequest(joiningStatus: joiningStatus)
            .toJson(),
      );
      return ThreadParticipant.fromJson(response.data!);
    });
  }

  @override
  Future<ThreadMessage> sendThreadMessage(String friendThreadId, String body) {
    return _guard(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/friend-threads/$friendThreadId/messages',
        data: SendThreadMessageRequest(body: body).toJson(),
      );
      return ThreadMessage.fromJson(response.data!);
    });
  }

  @override
  Future<ThreadParticipant> setThreadControlMode(
    String friendThreadId,
    ThreadParticipantControlMode controlMode,
  ) {
    return _guard(() async {
      final response = await _dio.patch<Map<String, dynamic>>(
        '/friend-threads/$friendThreadId/participants/me/control-mode',
        data: SetThreadControlModeRequest(controlMode: controlMode).toJson(),
      );
      return ThreadParticipant.fromJson(response.data!);
    });
  }

  @override
  Future<ThreadParticipant> addThreadParticipant(
    String friendThreadId,
    String accountId,
  ) {
    return _guard(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/friend-threads/$friendThreadId/participants',
        data: AddThreadParticipantRequest(accountId: accountId).toJson(),
      );
      return ThreadParticipant.fromJson(response.data!);
    });
  }
}
