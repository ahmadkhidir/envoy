// Dio wiring tests for the friend-thread operations (C-024..C-031,
// FEAT-004/FEAT-005): paths, methods, request payloads, bearer
// injection, and offline/contract error mapping.

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/client/dio_envoy_api.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/client/session_store.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/features/friend_thread/thread_api.dart';

class _Recorded {
  _Recorded(this.method, this.path, this.body, this.auth);

  final String method;
  final String path;
  final Object? body;
  final String? auth;
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final Future<ResponseBody> Function(_Recorded request) handler;
  final List<_Recorded> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object? body;
    if (requestStream != null) {
      final bytes = await requestStream.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
      if (bytes.isNotEmpty) body = jsonDecode(utf8.decode(bytes));
    }
    final recorded = _Recorded(
      options.method,
      options.path,
      body,
      options.headers['Authorization'] as String?,
    );
    requests.add(recorded);
    return handler(recorded);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object? data) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

Map<String, Object?> _threadJson() => {
  'id': 'thread-1',
  'purpose': 'Friday dinner',
  'status': 'active',
  'negotiationStatus': 'proposed',
  'createdAt': '2026-12-20T00:00:00.000Z',
  'updatedAt': '2026-12-20T00:00:00.000Z',
};

Map<String, Object?> _participantJson({
  String joiningStatus = 'confirmed',
  String controlMode = 'agentActive',
}) => {
  'id': 'participant-me',
  'friendThreadId': 'thread-1',
  'accountId': 'me-1',
  'personalAgentId': 'agent-1',
  'joiningStatus': joiningStatus,
  'controlMode': controlMode,
  'confirmedAt': joiningStatus == 'confirmed'
      ? '2026-12-20T00:00:00.000Z'
      : null,
  'createdAt': '2026-12-20T00:00:00.000Z',
  'updatedAt': '2026-12-20T00:00:00.000Z',
};

Map<String, Object?> _messageJson() => {
  'id': 'msg-1',
  'friendThreadId': 'thread-1',
  'senderKind': 'owner',
  'senderAccountId': 'me-1',
  'body': 'Table for three',
  'createdAt': '2026-12-20T00:00:00.000Z',
};

DioFriendThreadApi _api(_Adapter adapter) {
  final store = SessionStore(storage: InMemoryTokenStorage());
  // The interceptor reads the in-memory fields synchronously; tests
  // don't need the secure-storage write to complete.
  store.accessToken = 'access-1';
  store.accountId = 'me-1';
  final dio = Dio()..httpClientAdapter = adapter;
  final client = DioEnvoyApi(
    sessionStore: store,
    dio: dio,
    baseUrl: 'http://t',
  );
  return DioFriendThreadApi(client);
}

void main() {
  group('DioFriendThreadApi', () {
    test('C-024..C-027 read paths attach bearer and parse models', () async {
      final adapter = _Adapter((req) async {
        expect(req.auth, 'Bearer access-1');
        if (req.path == '/friend-threads') return _json(200, [_threadJson()]);
        if (req.path == '/friend-threads/thread-1') {
          return _json(200, _threadJson());
        }
        if (req.path == '/friend-threads/thread-1/participants') {
          return _json(200, [_participantJson()]);
        }
        if (req.path == '/friend-threads/thread-1/messages') {
          return _json(200, [_messageJson()]);
        }
        throw StateError('unexpected path ${req.path}');
      });
      final api = _api(adapter);

      final list = await api.listFriendThreads();
      final thread = await api.getFriendThread('thread-1');
      final participants = await api.listThreadParticipants('thread-1');
      final messages = await api.listThreadMessages('thread-1');

      expect(list.single.purpose, 'Friday dinner');
      expect(thread.id, 'thread-1');
      expect(
        participants.single.joiningStatus,
        ThreadParticipantJoiningStatus.confirmed,
      );
      expect(messages.single.body, 'Table for three');
      expect(adapter.requests.map((r) => '${r.method} ${r.path}').toList(), [
        'GET /friend-threads',
        'GET /friend-threads/thread-1',
        'GET /friend-threads/thread-1/participants',
        'GET /friend-threads/thread-1/messages',
      ]);
    });

    test('C-028..C-031 send contract methods, paths, and payloads', () async {
      final adapter = _Adapter((req) async {
        expect(req.auth, 'Bearer access-1');
        if (req.path == '/friend-threads/thread-1/joining-decision') {
          return _json(200, _participantJson(controlMode: 'agentActive'));
        }
        if (req.path == '/friend-threads/thread-1/messages') {
          return _json(201, _messageJson());
        }
        if (req.path ==
            '/friend-threads/thread-1/participants/me/control-mode') {
          return _json(200, _participantJson(controlMode: 'ownerTakeover'));
        }
        if (req.path == '/friend-threads/thread-1/participants') {
          return _json(
            201,
            _participantJson(
              joiningStatus: 'invited',
              controlMode: 'agentActive',
            ),
          );
        }
        throw StateError('unexpected path ${req.path}');
      });
      final api = _api(adapter);

      await api.recordJoiningDecision(
        'thread-1',
        ThreadParticipantJoiningStatus.confirmed,
      );
      await api.sendThreadMessage('thread-1', 'Table for three');
      await api.setThreadControlMode(
        'thread-1',
        ThreadParticipantControlMode.ownerTakeover,
      );
      await api.addThreadParticipant('thread-1', 'acct-maya');

      expect(adapter.requests.map((r) => '${r.method} ${r.path}').toList(), [
        'POST /friend-threads/thread-1/joining-decision',
        'POST /friend-threads/thread-1/messages',
        'PATCH /friend-threads/thread-1/participants/me/control-mode',
        'POST /friend-threads/thread-1/participants',
      ]);
      expect(adapter.requests[0].body, {'joiningStatus': 'confirmed'});
      expect(adapter.requests[1].body, {'body': 'Table for three'});
      expect(adapter.requests[2].body, {'controlMode': 'ownerTakeover'});
      expect(adapter.requests[3].body, {'accountId': 'acct-maya'});
    });

    test(
      'offline and contract errors map to screen-facing exceptions',
      () async {
        var call = 0;
        final adapter = _Adapter((req) async {
          call++;
          if (call == 1) {
            throw DioException(
              requestOptions: RequestOptions(path: req.path),
              type: DioExceptionType.connectionError,
            );
          }
          return _json(409, {'code': 'conflict', 'message': 'Already joined.'});
        });
        final api = _api(adapter);

        await expectLater(
          () => api.getFriendThread('thread-1'),
          throwsA(isA<EnvoyOfflineException>()),
        );
        await expectLater(
          () => api.recordJoiningDecision(
            'thread-1',
            ThreadParticipantJoiningStatus.confirmed,
          ),
          throwsA(
            isA<EnvoyApiException>()
                .having((e) => e.statusCode, 'statusCode', 409)
                .having((e) => e.code, 'code', 'conflict'),
          ),
        );
      },
    );
  });
}
