// ADR-007 / C-045 OAuth adapter tests: PKCE authorization-code
// configuration, missing-config setup error, cancellation, and
// provider failure mapping. The real plugin transport boundary is
// stubbed; no token exchange happens on the device.

import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/features/agent_controls/oauth_authorizer.dart';

class _FakeAppAuth extends FlutterAppAuth {
  const _FakeAppAuth(this.onAuthorize);

  final Future<AuthorizationResponse> Function(AuthorizationRequest request)
  onAuthorize;

  @override
  Future<AuthorizationResponse> authorize(AuthorizationRequest request) =>
      onAuthorize(request);
}

const _configured = OAuthConfig(
  googleClientId: 'google-client-id',
  microsoftClientId: 'microsoft-client-id',
  redirectUri: 'com.envoy.mobile:/oauthredirect',
);

void main() {
  test('unconfigured Google names both missing public variables', () {
    final authorizer = FlutterAppAuthOAuthAuthorizer(
      config: const OAuthConfig(),
    );

    expect(
      () => authorizer.buildRequest(ConnectedAccountProvider.google),
      throwsA(
        isA<OAuthProviderNotConfiguredException>().having(
          (e) => e.missingVariables,
          'missingVariables',
          ['ENVOY_GOOGLE_OAUTH_CLIENT_ID', 'ENVOY_OAUTH_REDIRECT_URI'],
        ),
      ),
    );
  });

  test('unconfigured Microsoft only names its client id', () {
    final authorizer = FlutterAppAuthOAuthAuthorizer(
      config: const OAuthConfig(
        googleClientId: 'google-client-id',
        redirectUri: 'com.envoy.mobile:/oauthredirect',
      ),
    );

    expect(
      () => authorizer.buildRequest(ConnectedAccountProvider.microsoft),
      throwsA(
        isA<OAuthProviderNotConfiguredException>().having(
          (e) => e.missingVariables,
          'missingVariables',
          ['ENVOY_MICROSOFT_OAUTH_CLIENT_ID'],
        ),
      ),
    );
  });

  test('Google request targets accounts.google.com with offline access', () {
    final authorizer = FlutterAppAuthOAuthAuthorizer(config: _configured);

    final request = authorizer.buildRequest(ConnectedAccountProvider.google);

    expect(request.clientId, 'google-client-id');
    expect(request.redirectUrl, 'com.envoy.mobile:/oauthredirect');
    expect(request.issuer, 'https://accounts.google.com');
    expect(
      request.scopes,
      contains('https://www.googleapis.com/auth/gmail.send'),
    );
    expect(
      request.scopes,
      contains('https://www.googleapis.com/auth/calendar.events'),
    );
    expect(request.additionalParameters, {'access_type': 'offline'});
    expect(request.promptValues, ['consent']);
  });

  test('Microsoft request uses the common v2 issuer and Graph scopes', () {
    final authorizer = FlutterAppAuthOAuthAuthorizer(config: _configured);

    final request = authorizer.buildRequest(ConnectedAccountProvider.microsoft);

    expect(request.clientId, 'microsoft-client-id');
    expect(request.issuer, 'https://login.microsoftonline.com/common/v2.0');
    expect(request.scopes, contains('offline_access'));
    expect(request.scopes, contains('https://graph.microsoft.com/Mail.Send'));
    expect(
      request.scopes,
      contains('https://graph.microsoft.com/Calendars.ReadWrite'),
    );
  });

  test('authorize returns only the authorization code', () async {
    AuthorizationRequest? seen;
    final authorizer = FlutterAppAuthOAuthAuthorizer(
      config: _configured,
      appAuth: _FakeAppAuth((request) async {
        seen = request;
        return const AuthorizationResponse(
          authorizationCode: '  auth-code  ',
          codeVerifier: 'verifier-never-leaves-device',
        );
      }),
    );

    final code = await authorizer.authorize(ConnectedAccountProvider.google);

    expect(seen, isNotNull);
    expect(code, 'auth-code');
  });

  test('browser cancellation returns null', () async {
    final authorizer = FlutterAppAuthOAuthAuthorizer(
      config: _configured,
      appAuth: _FakeAppAuth((request) async {
        throw FlutterAppAuthUserCancelledException(
          code: 'cancelled',
          platformErrorDetails: FlutterAppAuthPlatformErrorDetails(),
        );
      }),
    );

    expect(await authorizer.authorize(ConnectedAccountProvider.google), isNull);
  });

  test('provider platform error maps to OAuthAuthorizationException', () {
    final authorizer = FlutterAppAuthOAuthAuthorizer(
      config: _configured,
      appAuth: _FakeAppAuth((request) async {
        throw FlutterAppAuthPlatformException(
          code: 'error',
          platformErrorDetails: FlutterAppAuthPlatformErrorDetails(
            error: 'access_denied',
          ),
        );
      }),
    );

    expect(
      authorizer.authorize(ConnectedAccountProvider.microsoft),
      throwsA(isA<OAuthAuthorizationException>()),
    );
  });
}
