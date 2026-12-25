// Action-log and connected-action transport surface for Screens 08
// and 09 (C-048..C-051, FEAT-008/FEAT-009). The shared [EnvoyApi]
// client in lib/data/client covers C-044..C-047 but not the later
// action-log operations yet; this adapter uses the authenticated Dio
// instance of [DioEnvoyApi] when it is the active client. Test fakes
// implement [ActionLogApi] directly. Errors map to the same
// [EnvoyOfflineException] / [EnvoyApiException] types screens render.

import 'package:dio/dio.dart';

import '../../data/client/dio_envoy_api.dart';
import '../../data/client/envoy_api.dart';
import '../../data/envoy_models.dart';

/// Operations C-048..C-051 used by the approval and action-log flows.
abstract class ActionLogApi {
  /// C-048: read one connected action.
  Future<GetConnectedActionResponse> getConnectedAction(
    String connectedActionId,
  );

  /// C-049 rev1: list the acting owner's action log, newest first,
  /// with optional actorDisplayName projection on each entry.
  Future<List<ListActionLogResponseItem>> listActionLog();

  /// C-050 rev1: read one action log entry with its optional
  /// actorDisplayName projection.
  Future<GetActionLogEntryResponse> getActionLogEntry(String actionLogEntryId);

  /// C-051: append an undo entry for an eligible logged action.
  Future<ActionLogEntry> undoActionLogEntry(String actionLogEntryId);
}

/// Adapts the authenticated [DioEnvoyApi] instance to C-048..C-051.
class DioActionLogApi implements ActionLogApi {
  DioActionLogApi(this._client);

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
  Future<GetConnectedActionResponse> getConnectedAction(
    String connectedActionId,
  ) {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/connected-actions/$connectedActionId',
      );
      return GetConnectedActionResponse.fromJson(response.data!);
    });
  }

  @override
  Future<List<ListActionLogResponseItem>> listActionLog() {
    return _guard(() async {
      final response = await _dio.get<List<dynamic>>('/action-log');
      return response.data!
          .map(
            (item) => ListActionLogResponseItem.fromJson(
              item as Map<String, dynamic>,
            ),
          )
          .toList();
    });
  }

  @override
  Future<GetActionLogEntryResponse> getActionLogEntry(String actionLogEntryId) {
    return _guard(() async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/action-log/$actionLogEntryId',
      );
      return GetActionLogEntryResponse.fromJson(response.data!);
    });
  }

  @override
  Future<ActionLogEntry> undoActionLogEntry(String actionLogEntryId) {
    return _guard(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/action-log/$actionLogEntryId/undo',
      );
      return ActionLogEntry.fromJson(response.data!);
    });
  }
}
