// Envoy session tokens (C-001..C-003, NFR-015, NFR-017) persisted
// only through flutter_secure_storage. The in-memory fields are the
// synchronous view the Dio auth interceptor reads; every change is
// mirrored to secure storage, and `load()` restores a returning
// session at startup. Storage failures never break sign-in: memory
// stays authoritative for the running process.

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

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

/// Firebase is not configured in this build: the owner has not yet
/// created the Firebase project / run `flutterfire configure`
/// (ADR-005), so no project configuration files exist for the
/// platform. Sign-in surfaces this as a setup-error state; it never
/// falls back to a local or fake credential.
class FirebaseNotConfiguredException implements Exception {
  const FirebaseNotConfiguredException();
}

/// Result of a successful identity-provider sign-in: the verified
/// email and the Firebase ID token exchanged on C-001 as
/// `providerAccessToken` (ADR-005).
class ProviderSignIn {
  const ProviderSignIn({required this.email, required this.idToken});

  final String email;
  final String idToken;
}

/// Seam over the Firebase Auth SDKs (firebase_auth + google_sign_in,
/// ADR-005). Production uses [PluginFirebaseAuthGateway]; tests
/// inject a fake at this boundary. No production code path accepts
/// a locally invented token.
abstract class FirebaseAuthGateway {
  /// True once Firebase.initializeApp found project configuration.
  bool get isConfigured;

  Future<ProviderSignIn> signInWithEmail(String email, String password);

  /// Returns null when the owner cancels the Google account picker.
  Future<ProviderSignIn?> signInWithGoogle();
}

/// Real Firebase Auth gateway: email/password via
/// [FirebaseAuth.signInWithEmailAndPassword] and Google via
/// `google_sign_in` + [GoogleAuthProvider.credential]; both resolve
/// to a Firebase ID token for C-001 (ADR-005, FEAT-001).
class PluginFirebaseAuthGateway implements FirebaseAuthGateway {
  PluginFirebaseAuthGateway({
    FirebaseAuth? auth,
    GoogleSignIn? googleSignIn,
    String? googleServerClientId,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _google = googleSignIn ?? GoogleSignIn.instance,
       _googleServerClientId =
           googleServerClientId ??
           const String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

  final FirebaseAuth _auth;
  final GoogleSignIn _google;
  final String? _googleServerClientId;

  @override
  bool get isConfigured => Firebase.apps.isNotEmpty;

  void _requireConfigured() {
    if (!isConfigured) throw const FirebaseNotConfiguredException();
  }

  @override
  Future<ProviderSignIn> signInWithEmail(String email, String password) async {
    _requireConfigured();
    final credential = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    final user = credential.user;
    final idToken = await user?.getIdToken();
    if (user == null || idToken == null) {
      throw const FirebaseNotConfiguredException();
    }
    return ProviderSignIn(email: user.email ?? email, idToken: idToken);
  }

  @override
  Future<ProviderSignIn?> signInWithGoogle() async {
    _requireConfigured();
    await _google.initialize(
      serverClientId: _googleServerClientId?.isEmpty ?? true
          ? null
          : _googleServerClientId,
    );
    GoogleSignInAccount account;
    try {
      account = await _google.authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      rethrow;
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) return null;
    final credential = await _auth.signInWithCredential(
      GoogleAuthProvider.credential(idToken: idToken),
    );
    final user = credential.user;
    final firebaseIdToken = await user?.getIdToken(true);
    if (user == null || firebaseIdToken == null) {
      throw const FirebaseNotConfiguredException();
    }
    return ProviderSignIn(
      email: user.email ?? account.email,
      idToken: firebaseIdToken,
    );
  }
}

/// Supplies the Firebase ID token that C-001 exchanges for an Envoy
/// session (ADR-005). The production implementation delegates to
/// [FirebaseAuthGateway]; the earlier defined-token dev seam is
/// deleted — there is no mock acceptance path in app code.
abstract class ProviderAccessTokenProvider {
  bool get isConfigured;

  Future<ProviderSignIn?> signInWithEmail(String email, String password);

  /// Returns null when the owner cancels the provider picker.
  Future<ProviderSignIn?> signInWithGoogle();
}

/// Production [ProviderAccessTokenProvider] over a
/// [FirebaseAuthGateway].
class FirebaseProviderAccessTokenProvider
    implements ProviderAccessTokenProvider {
  FirebaseProviderAccessTokenProvider(this.gateway);

  final FirebaseAuthGateway gateway;

  @override
  bool get isConfigured => gateway.isConfigured;

  @override
  Future<ProviderSignIn?> signInWithEmail(String email, String password) =>
      gateway.signInWithEmail(email, password);

  @override
  Future<ProviderSignIn?> signInWithGoogle() => gateway.signInWithGoogle();
}
