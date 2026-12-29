// Contract transport tests for the Dio Core Service client
// (issue #26, ADR-004): paths, bearer injection, one-shot C-002
// refresh on 401, contract Error-shape mapping onto ApiError
// fields, secure-storage persistence, and offline mapping.

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/client/dio_envoy_api.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/client/session_store.dart';
import 'package:mobile/data/envoy_models.dart';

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
      options.headers.isEmpty
          ? Headers.fromMap({})
          : Headers.fromMap(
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

ResponseBody _json(int status, Object? data) {
  return ResponseBody.fromString(
    jsonEncode(data),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

Map<String, Object?> _account() => {
  'id': 'me-1',
  'email': 'me@example.com',
  'displayName': 'Me',
  'status': 'active',
  'locale': 'en-US',
  'createdAt': '2026-12-20T00:00:00.000Z',
  'updatedAt': '2026-12-20T00:00:00.000Z',
};

Map<String, Object?> _approval({
  required String id,
  String? approvalReason,
  String requesterDisplayName = 'Elena Vance',
}) => {
  'id': id,
  'accountId': 'me-1',
  'personalAgentId': 'agent-1',
  'actionCategory': 'purchases',
  'actionType': 'purchase',
  'actionSummary': 'Pay deposit',
  'counterpartyLabel': 'Riverside Hall',
  'amountMinor': 4000,
  'amountCurrency': 'USD',
  if (approvalReason != null) 'approvalReason': approvalReason,
  'status': 'pending',
  'createdAt': '2026-12-20T10:00:00.000Z',
  'requesterDisplayName': requesterDisplayName,
};

Map<String, Object?> _personalAgent() => {
  'id': 'agent-1',
  'accountId': 'me-1',
  'status': 'active',
  'createdAt': '2026-12-20T00:00:00.000Z',
  'updatedAt': '2026-12-20T00:00:00.000Z',
};

Map<String, Object?> _ownerSession() => {
  'id': 'session-1',
  'accountId': 'me-1',
  'personalAgentId': 'agent-1',
  'status': 'active',
  'createdAt': '2026-12-20T00:00:00.000Z',
  'updatedAt': '2026-12-20T00:00:00.000Z',
};

Map<String, Object?> _friendship() => {
  'id': 'fs-1',
  'accountAId': 'me-1',
  'accountBId': 'acct-2',
  'accountAConsentStatus': 'consented',
  'accountBConsentStatus': 'pending',
  'status': 'pending',
  'createdAt': '2026-12-20T00:00:00.000Z',
  'updatedAt': '2026-12-20T00:00:00.000Z',
  'counterpartDisplayName': 'Jordan Kim',
};

DioEnvoyApi _client(_FakeAdapter adapter, SessionStore store) {
  final dio = Dio()..httpClientAdapter = adapter;
  return DioEnvoyApi(sessionStore: store, dio: dio, baseUrl: 'http://t');
}

Future<SessionStore> _signedInStore(InMemoryTokenStorage storage) async {
  final store = SessionStore(storage: storage);
  await store.save(accessToken: 'access-1', accountId: 'me-1');
  return store;
}

void main() {
  group('DioEnvoyApi', () {
    test('C-001 sign-in posts credentials and persists session', () async {
      final storage = InMemoryTokenStorage();
      final adapter = _FakeAdapter((req) async {
        expect(req.path, '/auth/sign-in');
        return _json(200, {
          'accessToken': 'access-1',
          'refreshToken': 'refresh-1',
          'account': _account(),
        });
      });
      final store = SessionStore(storage: storage);
      final client = _client(adapter, store);

      final response = await client.signIn('me@example.com', 'tok');

      expect(adapter.requests.single.method, 'POST');
      expect(adapter.requests.single.body, {
        'email': 'me@example.com',
        'providerAccessToken': 'tok',
      });
      expect(response.account.id, 'me-1');
      expect(store.isSignedIn, isTrue);
      expect(storage.values['envoy_access_token'], 'access-1');
      expect(storage.values['envoy_refresh_token'], 'refresh-1');
    });

    test(
      'C-006 provisioning posts an empty JSON object and parses 200/201',
      () async {
        for (final status in [200, 201]) {
          final store = await _signedInStore(InMemoryTokenStorage());
          final adapter = _FakeAdapter((req) async {
            expect(req.method, 'POST');
            expect(req.path, '/me/personal-agent');
            expect(
              req.headers.value(Headers.contentTypeHeader),
              Headers.jsonContentType,
            );
            expect(req.body, <String, dynamic>{});
            return _json(status, _personalAgent());
          });
          final client = _client(adapter, store);

          final agent = await client.provisionPersonalAgent();

          expect(agent.id, 'agent-1');
          expect(agent.accountId, 'me-1');
          expect(agent.status, PersonalAgentStatus.active);
        }
      },
    );

    test(
      'C-003, C-012, C-018 bodyless POSTs send an empty JSON object',
      () async {
        final store = await _signedInStore(InMemoryTokenStorage());
        final adapter = _FakeAdapter((req) async {
          expect(req.method, 'POST');
          expect(
            req.headers.value(Headers.contentTypeHeader),
            Headers.jsonContentType,
          );
          expect(req.body, <String, dynamic>{});
          switch (req.path) {
            case '/auth/sign-out':
              return ResponseBody.fromString('', 204);
            case '/friendships/fs-1/block':
              return _json(200, {
                ..._friendship(),
                'status': 'blocked',
                'blockedByAccountId': 'me-1',
              });
            case '/owner-sessions':
              return _json(201, _ownerSession());
            default:
              fail('unexpected path ${req.path}');
          }
        });
        final client = _client(adapter, store);

        final session = await client.createOwnerSession();
        final blocked = await client.blockFriendship('fs-1');
        await client.signOut();

        expect(session.id, 'session-1');
        expect(blocked.status, FriendshipStatus.blocked);
        expect(adapter.requests.map((r) => r.path), [
          '/owner-sessions',
          '/friendships/fs-1/block',
          '/auth/sign-out',
        ]);
      },
    );

    test('saved session restores from secure storage on load', () async {
      final storage = InMemoryTokenStorage();
      await _signedInStore(storage);
      final restored = SessionStore(storage: storage);
      await restored.load();
      expect(restored.isSignedIn, isTrue);
      expect(restored.accountId, 'me-1');
    });

    test('C-008 list attaches bearer and parses friendships', () async {
      final store = await _signedInStore(InMemoryTokenStorage());
      final adapter = _FakeAdapter((req) async {
        expect(req.headers.value('Authorization'), 'Bearer access-1');
        return _json(200, [_friendship()]);
      });
      final client = _client(adapter, store);

      final friendships = await client.listFriendships();

      expect(adapter.requests.single.path, '/friendships');
      expect(friendships.single.accountBId, 'acct-2');
      expect(friendships.single.counterpartDisplayName, 'Jordan Kim');
      expect(
        friendships.single.accountAConsentStatus,
        FriendshipAccountAConsentStatus.consented,
      );
    });

    test(
      'C-041 projects requesterDisplayName and optional approvalReason',
      () async {
        final store = await _signedInStore(InMemoryTokenStorage());
        final adapter = _FakeAdapter((req) async {
          expect(req.headers.value('Authorization'), 'Bearer access-1');
          return _json(200, [
            _approval(id: 'appr-reason', approvalReason: 'overSpendLimit'),
            _approval(id: 'appr-no-reason'),
          ]);
        });
        final client = _client(adapter, store);

        final approvals = await client.listApprovalRequests();

        expect(adapter.requests.single.path, '/approval-requests');
        expect(approvals.first.requesterDisplayName, 'Elena Vance');
        expect(
          approvals.first.approvalReason,
          ApprovalRequestApprovalReason.overSpendLimit,
        );
        expect(approvals.last.approvalReason, isNull);
      },
    );

    test('C-042 and C-043 parse the projected approval response', () async {
      final store = await _signedInStore(InMemoryTokenStorage());
      final adapter = _FakeAdapter((req) async {
        if (req.path == '/approval-requests/appr-1') {
          expect(req.method, 'GET');
          return _json(
            200,
            _approval(id: 'appr-1', approvalReason: 'highRisk'),
          );
        }
        expect(req.method, 'POST');
        return _json(200, _approval(id: 'appr-1', approvalReason: 'contract'));
      });
      final client = _client(adapter, store);

      final fresh = await client.getApprovalRequest('appr-1');
      final decided = await client.recordApprovalDecision(
        'appr-1',
        ApprovalRequestStatus.denied,
      );

      expect(fresh.requesterDisplayName, 'Elena Vance');
      expect(fresh.approvalReason, ApprovalRequestApprovalReason.highRisk);
      expect(decided.requesterDisplayName, 'Elena Vance');
      expect(decided.approvalReason, ApprovalRequestApprovalReason.contract);
    });

    test('401 refreshes once via C-002 and retries with new token', () async {
      final storage = InMemoryTokenStorage();
      final store = SessionStore(storage: storage);
      await store.save(
        accessToken: 'stale',
        refreshToken: 'refresh-1',
        accountId: 'me-1',
      );
      var listAttempts = 0;
      final adapter = _FakeAdapter((req) async {
        if (req.path == '/auth/session/refresh') {
          expect(req.body, {'refreshToken': 'refresh-1'});
          return _json(200, {
            'accessToken': 'access-2',
            'refreshToken': 'refresh-2',
            'account': _account(),
          });
        }
        listAttempts++;
        if (listAttempts == 1) {
          return _json(401, {'code': 'unauthorized', 'message': 'expired'});
        }
        expect(req.headers.value('Authorization'), 'Bearer access-2');
        return _json(200, []);
      });
      final client = _client(adapter, store);

      await client.listFriendships();

      expect(adapter.requests.map((r) => r.path), [
        '/friendships',
        '/auth/session/refresh',
        '/friendships',
      ]);
      expect(store.accessToken, 'access-2');
      expect(storage.values['envoy_access_token'], 'access-2');
    });

    test('rejected refresh clears the session and surfaces 401', () async {
      final storage = InMemoryTokenStorage();
      final store = SessionStore(storage: storage);
      await store.save(
        accessToken: 'stale',
        refreshToken: 'refresh-1',
        accountId: 'me-1',
      );
      final adapter = _FakeAdapter((req) async {
        return _json(401, {'code': 'unauthorized', 'message': 'revoked'});
      });
      final client = _client(adapter, store);

      await expectLater(
        client.listFriendships(),
        throwsA(
          isA<EnvoyApiException>().having(
            (e) => e.isUnauthorized,
            'isUnauthorized',
            isTrue,
          ),
        ),
      );
      expect(store.isSignedIn, isFalse);
      expect(storage.values.containsKey('envoy_access_token'), isFalse);
    });

    test('C-009 error envelope maps onto ApiError fields', () async {
      final store = await _signedInStore(InMemoryTokenStorage());
      final adapter = _FakeAdapter((req) async {
        return _json(404, {'code': 'account_not_found', 'message': 'nope'});
      });
      final client = _client(adapter, store);

      await expectLater(
        client.inviteFriendship('nobody@example.com'),
        throwsA(
          isA<EnvoyApiException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.code, 'code', 'account_not_found')
              .having((e) => e.message, 'message', 'nope'),
        ),
      );
    });

    test('connection failure maps to EnvoyOfflineException', () async {
      final store = await _signedInStore(InMemoryTokenStorage());
      final adapter = _FakeAdapter((req) async {
        throw DioException(
          requestOptions: RequestOptions(path: req.path),
          type: DioExceptionType.connectionError,
        );
      });
      final client = _client(adapter, store);

      await expectLater(
        client.listFriendships(),
        throwsA(isA<EnvoyOfflineException>()),
      );
    });

    test(
      'C-045 connect posts authorization code, PKCE verifier, and redirect URI',
      () async {
        final store = await _signedInStore(InMemoryTokenStorage());
        final adapter = _FakeAdapter((req) async {
          expect(req.headers.value('Authorization'), 'Bearer access-1');
          expect(req.method, 'POST');
          expect(req.path, '/connected-accounts');
          expect(req.body, {
            'provider': 'google',
            'authorizationCode': 'auth-code-1',
            'codeVerifier': 'pkce-verifier-1',
            'redirectUri': 'com.example.mobile:/oauthredirect',
          });
          return _json(201, {
            'id': 'conn-1',
            'accountId': 'me-1',
            'provider': 'google',
            'providerAccountLabel': 'me@gmail.com',
            'status': 'connected',
            'connectedAt': '2026-12-25T10:00:00.000Z',
            'updatedAt': '2026-12-25T10:00:00.000Z',
          });
        });
        final client = _client(adapter, store);

        final response = await client.connectConnectedAccount(
          const ConnectConnectedAccountRequest(
            provider: ConnectedAccountProvider.google,
            authorizationCode: 'auth-code-1',
            codeVerifier: 'pkce-verifier-1',
            redirectUri: 'com.example.mobile:/oauthredirect',
          ),
        );

        expect(response.id, 'conn-1');
        expect(response.providerAccountLabel, 'me@gmail.com');
        expect(response.status, ConnectedAccountStatus.connected);
      },
    );

    test('C-011 consent response posts the wire status', () async {
      final store = await _signedInStore(InMemoryTokenStorage());
      final adapter = _FakeAdapter((req) async {
        expect(req.path, '/friendships/fs-1/consent-response');
        expect(req.body, {'consentStatus': 'declined'});
        return _json(200, _friendship());
      });
      final client = _client(adapter, store);

      final response = await client.respondToConsent(
        'fs-1',
        FriendshipAccountAConsentStatus.declined,
      );
      expect(response.counterpartDisplayName, 'Jordan Kim');
    });
  });
}
