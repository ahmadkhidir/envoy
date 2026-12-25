// Connected-account OAuth authorization-code seam (FEAT-008, C-045,
// ADR-007). The app runs the system-browser authorization-code + PKCE
// flow through flutter_appauth's authorization-only API and returns
// the transport-only authorization code, PKCE verifier, and redirect
// URI to C-045; provider tokens and secrets never reach the device.
// Tests implement [OAuthAuthorizer] directly; production uses the real
// AppAuth adapter with no mock fallback, surfacing missing build
// configuration as an explicit setup error.

import 'package:flutter/services.dart';
import 'package:flutter_appauth/flutter_appauth.dart';

import '../../data/envoy_models.dart';

/// Public client configuration resolved from build-time defines.
class OAuthConfig {
  const OAuthConfig({
    this.googleClientId = const String.fromEnvironment(
      'ENVOY_GOOGLE_OAUTH_CLIENT_ID',
    ),
    this.microsoftClientId = const String.fromEnvironment(
      'ENVOY_MICROSOFT_OAUTH_CLIENT_ID',
    ),
    this.redirectUri = const String.fromEnvironment('ENVOY_OAUTH_REDIRECT_URI'),
  });

  final String googleClientId;
  final String microsoftClientId;
  final String redirectUri;

  String get _clientIdGoogle => googleClientId.trim();
  String get _clientIdMicrosoft => microsoftClientId.trim();
  String get _redirect => redirectUri.trim();

  String clientIdFor(ConnectedAccountProvider provider) =>
      provider == ConnectedAccountProvider.google
      ? _clientIdGoogle
      : _clientIdMicrosoft;

  String clientIdVariable(ConnectedAccountProvider provider) =>
      provider == ConnectedAccountProvider.google
      ? 'ENVOY_GOOGLE_OAUTH_CLIENT_ID'
      : 'ENVOY_MICROSOFT_OAUTH_CLIENT_ID';

  /// Build configuration variables missing for [provider].
  List<String> missingFor(ConnectedAccountProvider provider) => [
    if (clientIdFor(provider).isEmpty) clientIdVariable(provider),
    if (_redirect.isEmpty) 'ENVOY_OAUTH_REDIRECT_URI',
  ];
}

/// The selected provider is not configured in this build. The screen
/// renders an explicit setup-error state and makes no wire call.
class OAuthProviderNotConfiguredException implements Exception {
  const OAuthProviderNotConfiguredException({
    required this.provider,
    required this.missingVariables,
  });

  final ConnectedAccountProvider provider;
  final List<String> missingVariables;

  @override
  String toString() =>
      'OAuthProviderNotConfiguredException(${provider.wireValue}, '
      '$missingVariables)';
}

/// The system-browser authorization failed or returned no code.
class OAuthAuthorizationException implements Exception {
  const OAuthAuthorizationException(this.message);

  final String message;

  @override
  String toString() => 'OAuthAuthorizationException($message)';
}

/// Transport-only OAuth grant fields handed to C-045 (never stored on
/// the device): authorization code, PKCE verifier, and the exact
/// redirect URI used for the authorization request.
class OAuthAuthorizationResult {
  const OAuthAuthorizationResult({
    required this.authorizationCode,
    required this.codeVerifier,
    required this.redirectUri,
  });

  final String authorizationCode;
  final String codeVerifier;
  final String redirectUri;
}

/// Returns the authorization-code PKCE handoff for [provider], or null
/// when the owner closed the browser without authorizing.
abstract class OAuthAuthorizer {
  Future<OAuthAuthorizationResult?> authorize(
    ConnectedAccountProvider provider,
  );
}

/// Real AppAuth adapter using the authorization-code-only method so
/// no token exchange happens on the device (NFR-015, ADR-007).
class FlutterAppAuthOAuthAuthorizer implements OAuthAuthorizer {
  FlutterAppAuthOAuthAuthorizer({
    this.config = const OAuthConfig(),
    FlutterAppAuth? appAuth,
  }) : appAuth = appAuth ?? const FlutterAppAuth();

  final OAuthConfig config;
  final FlutterAppAuth appAuth;

  /// Builds the system-browser request for [provider] after checking
  /// the public client configuration. AppAuth adds PKCE itself.
  AuthorizationRequest buildRequest(ConnectedAccountProvider provider) {
    final missing = config.missingFor(provider);
    if (missing.isNotEmpty) {
      throw OAuthProviderNotConfiguredException(
        provider: provider,
        missingVariables: missing,
      );
    }
    if (provider == ConnectedAccountProvider.google) {
      return AuthorizationRequest(
        config.clientIdFor(provider),
        config.redirectUri.trim(),
        issuer: 'https://accounts.google.com',
        scopes: const [
          'openid',
          'email',
          'profile',
          'https://www.googleapis.com/auth/gmail.send',
          'https://www.googleapis.com/auth/calendar.events',
        ],
        additionalParameters: const {'access_type': 'offline'},
        promptValues: const ['consent'],
      );
    }
    return AuthorizationRequest(
      config.clientIdFor(provider),
      config.redirectUri.trim(),
      issuer: 'https://login.microsoftonline.com/common/v2.0',
      scopes: const [
        'openid',
        'profile',
        'email',
        'offline_access',
        'https://graph.microsoft.com/Mail.Send',
        'https://graph.microsoft.com/Calendars.ReadWrite',
      ],
    );
  }

  @override
  Future<OAuthAuthorizationResult?> authorize(
    ConnectedAccountProvider provider,
  ) async {
    final request = buildRequest(provider);
    try {
      final response = await appAuth.authorize(request);
      final code = response.authorizationCode?.trim();
      if (code == null || code.isEmpty) {
        throw const OAuthAuthorizationException(
          'The provider returned no authorization code.',
        );
      }
      final codeVerifier = response.codeVerifier?.trim();
      if (codeVerifier == null || codeVerifier.isEmpty) {
        throw const OAuthAuthorizationException(
          'The provider returned no PKCE verifier.',
        );
      }
      return OAuthAuthorizationResult(
        authorizationCode: code,
        codeVerifier: codeVerifier,
        redirectUri: request.redirectUrl.trim(),
      );
    } on FlutterAppAuthUserCancelledException {
      return null;
    } on FlutterAppAuthPlatformException {
      throw const OAuthAuthorizationException(
        'The provider sign-in did not finish.',
      );
    } on PlatformException {
      throw const OAuthAuthorizationException(
        'The provider sign-in did not finish.',
      );
    }
  }
}
