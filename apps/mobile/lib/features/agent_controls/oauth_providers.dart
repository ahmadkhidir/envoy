// Provider seam for connected-account OAuth (FEAT-008, ADR-007).
// Test fakes implement OAuthAuthorizer directly; production uses the
// real flutter_appauth adapter with no mock fallback.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/client/providers.dart';
import 'oauth_authorizer.dart';

final oauthAuthorizerProvider = Provider<OAuthAuthorizer>((ref) {
  final api = ref.watch(apiProvider);
  if (api is OAuthAuthorizer) return api as OAuthAuthorizer;
  return FlutterAppAuthOAuthAuthorizer();
});
