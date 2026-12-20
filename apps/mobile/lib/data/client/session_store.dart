// Envoy session tokens (C-001..C-003, NFR-015, NFR-017) persisted
// only through flutter_secure_storage. The in-memory fields are the
// synchronous view the Dio auth interceptor reads; every change is
// mirrored to secure storage, and `load()` restores a returning
// session at startup. Storage failures never break sign-in: memory
// stays authoritative for the running process.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Key-value seam over secure storage, so tests inject an in-memory
/// store and production injects [FlutterSecureTokenStorage].
abstract class TokenStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// flutter_secure_storage-backed [TokenStorage] (the only token
/// persistence the app uses — never SharedPreferences or plain files).
class FlutterSecureTokenStorage implements TokenStorage {
  FlutterSecureTokenStorage([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory [TokenStorage] for tests and widget previews.
class InMemoryTokenStorage implements TokenStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

/// Holds the transport-only Envoy session material issued by C-001 /
/// C-002: memory-first for the interceptor, secure-storage-backed
/// across process restarts.
class SessionStore {
  SessionStore({TokenStorage? storage})
    : _storage = storage ?? FlutterSecureTokenStorage();

  final TokenStorage _storage;

  static const String _accessKey = 'envoy_access_token';
  static const String _refreshKey = 'envoy_refresh_token';
  static const String _accountIdKey = 'envoy_account_id';
  static const String _emailKey = 'envoy_account_email';

  String? accessToken;
  String? refreshToken;
  String? accountId;
  String? accountEmail;

  bool get isSignedIn => accessToken != null && accountId != null;

  /// Restores a persisted session; storage errors read as signed out.
  Future<void> load() async {
    try {
      accessToken = await _storage.read(_accessKey);
      refreshToken = await _storage.read(_refreshKey);
      accountId = await _storage.read(_accountIdKey);
      accountEmail = await _storage.read(_emailKey);
    } catch (_) {
      accessToken = null;
      refreshToken = null;
      accountId = null;
      accountEmail = null;
    }
  }

  Future<void> save({
    required String accessToken,
    String? refreshToken,
    required String accountId,
    String? accountEmail,
  }) async {
    this.accessToken = accessToken;
    this.refreshToken = refreshToken ?? this.refreshToken;
    this.accountId = accountId;
    this.accountEmail = accountEmail ?? this.accountEmail;
    await _persist();
  }

  Future<void> clear() async {
    accessToken = null;
    refreshToken = null;
    accountId = null;
    accountEmail = null;
    try {
      await Future.wait([
        _storage.delete(_accessKey),
        _storage.delete(_refreshKey),
        _storage.delete(_accountIdKey),
        _storage.delete(_emailKey),
      ]);
    } catch (_) {
      // Best effort: memory is already cleared for this process.
    }
  }

  Future<void> _persist() async {
    try {
      final writes = <Future<void>>[
        _storage.write(_accessKey, accessToken ?? ''),
        _storage.write(_accountIdKey, accountId ?? ''),
      ];
      if (refreshToken != null) {
        writes.add(_storage.write(_refreshKey, refreshToken!));
      }
      if (accountEmail != null) {
        writes.add(_storage.write(_emailKey, accountEmail!));
      }
      await Future.wait(writes);
    } catch (_) {
      // Memory stays authoritative; a later save retries persistence.
    }
  }
}

/// Supplies the deferred identity provider's access token that C-001
/// exchanges for an Envoy session. The auth provider pin is deferred
/// (ADR-001), so production wiring lands when that ADR pins a
/// provider; until then the defined-token provider below serves
/// local development against the server's explicitly opted-in mock
/// verifier (AUTH_MOCK_PROVIDER, dev/test only on the server).
abstract class ProviderAccessTokenProvider {
  Future<String> accessTokenFor(String email);
}

/// Dev/test provider: reads `ENVOY_PROVIDER_ACCESS_TOKEN` from the
/// build defines. The default placeholder is accepted only by the
/// server's mock verifier in development/test; a real deployment
/// rejects it and the pinned provider replaces this class.
class DefinedProviderAccessTokenProvider
    implements ProviderAccessTokenProvider {
  const DefinedProviderAccessTokenProvider({
    this.token = const String.fromEnvironment(
      'ENVOY_PROVIDER_ACCESS_TOKEN',
      defaultValue: 'dev-provider-token',
    ),
  });

  final String token;

  @override
  Future<String> accessTokenFor(String email) async => token;
}
