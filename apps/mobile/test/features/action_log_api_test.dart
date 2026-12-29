// Contract transport tests for the action-log adapter (C-048..C-051,
// FEAT-008/FEAT-009): paths, methods, bearer injection, and mapping
// of the contract error envelope.

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/client/dio_envoy_api.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/client/session_store.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/features/action_log/action_log_api.dart';

class _Recorded {
  _Recorded(this.method, this.path, this.headers, this.body);
  final String method;
  final String path;
  final Headers headers;
  final Object? body;
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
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
      Headers.fromMap(
        options.headers.map((k, v) => MapEntry(k, [v.toString()])),
      ),
      body,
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

Map<String, Object?> _entry({
  required String id,
  String? relatedEntryId,
  String actorKind = 'personalAgent',
  String? actorDisplayName = 'Elena Vance',
  String outcome = 'completed',
  String undo = 'available',
}) => {
  'id': id,
  'accountId': 'me-1',
  if (actorKind == 'personalAgent') 'personalAgentId': 'agent-1',
  'actorKind': actorKind,
  'summary': 'Sent Friday dinner plan.',
  'outcome': outcome,
  'undoStatus': undo,
  if (relatedEntryId != null) 'relatedEntryId': relatedEntryId,
  'createdAt': '2026-12-20T10:00:00.000Z',
  if (actorDisplayName != null) 'actorDisplayName': actorDisplayName,
};

Future<DioActionLogApi> _api(_FakeAdapter adapter) async {
  final store = SessionStore(storage: InMemoryTokenStorage());
  await store.save(accessToken: 'access-1', accountId: 'me-1');
  final dio = Dio()..httpClientAdapter = adapter;
  return DioActionLogApi(
    DioEnvoyApi(sessionStore: store, dio: dio, baseUrl: 'http://t'),
  );
}

void main() {
  test('C-049 lists action log with bearer', () async {
    final adapter = _FakeAdapter((req) async {
      expect(req.method, 'GET');
      expect(req.headers.value('Authorization'), 'Bearer access-1');
      return _json(200, [_entry(id: 'log-1')]);
    });
    final api = await _api(adapter);

    final entries = await api.listActionLog();

    expect(adapter.requests.single.path, '/action-log');
    expect(entries.single.id, 'log-1');
    expect(entries.single.undoStatus, ActionLogEntryUndoStatus.available);
    expect(entries.single.actorDisplayName, 'Elena Vance');
  });

  test('C-049 parses system entry without actorDisplayName', () async {
    final adapter = _FakeAdapter((req) async {
      return _json(200, [
        _entry(id: 'log-system', actorKind: 'system', actorDisplayName: null),
      ]);
    });
    final api = await _api(adapter);

    final entries = await api.listActionLog();

    expect(entries.single.actorKind, ActionLogEntryActorKind.system);
    expect(entries.single.actorDisplayName, isNull);
  });

  test('C-050 reads one action log entry', () async {
    final adapter = _FakeAdapter((req) async {
      expect(req.method, 'GET');
      return _json(200, _entry(id: 'log-2'));
    });
    final api = await _api(adapter);

    final entry = await api.getActionLogEntry('log-2');

    expect(adapter.requests.single.path, '/action-log/log-2');
    expect(entry.id, 'log-2');
    expect(entry.actorDisplayName, 'Elena Vance');
  });

  test('C-051 posts undo with an empty JSON object', () async {
    final adapter = _FakeAdapter((req) async {
      expect(req.method, 'POST');
      expect(
        req.headers.value(Headers.contentTypeHeader),
        Headers.jsonContentType,
      );
      expect(req.body, <String, dynamic>{});
      return _json(
        200,
        _entry(
          id: 'log-undo',
          relatedEntryId: 'log-1',
          outcome: 'undone',
          undo: 'undone',
        ),
      );
    });
    final api = await _api(adapter);

    final appended = await api.undoActionLogEntry('log-1');

    expect(adapter.requests.single.path, '/action-log/log-1/undo');
    expect(appended.relatedEntryId, 'log-1');
    expect(appended.outcome, ActionLogEntryOutcome.undone);
  });

  test('C-048 reads one connected action', () async {
    final adapter = _FakeAdapter((req) async {
      expect(req.method, 'GET');
      return _json(200, {
        'id': 'ca-1',
        'connectedAccountId': 'acct-1',
        'personalAgentId': 'agent-1',
        'actionType': 'emailSend',
        'targetSummary': 'Friday dinner plan to Maya',
        'status': 'executed',
        'createdAt': '2026-12-20T10:00:00.000Z',
      });
    });
    final api = await _api(adapter);

    final action = await api.getConnectedAction('ca-1');

    expect(adapter.requests.single.path, '/connected-actions/ca-1');
    expect(action.status, ConnectedActionStatus.executed);
  });

  test('maps contract error envelope to EnvoyApiException', () async {
    final adapter = _FakeAdapter((req) async {
      return _json(404, {'code': 'not_found', 'message': 'Missing.'});
    });
    final api = await _api(adapter);

    await expectLater(
      api.getActionLogEntry('missing'),
      throwsA(
        isA<EnvoyApiException>()
            .having((e) => e.statusCode, 'status', 404)
            .having((e) => e.code, 'code', 'not_found'),
      ),
    );
  });
}
