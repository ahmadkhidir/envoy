// App root: ProviderScope, theme application, and go_router hosting
// (see apps/mobile/AGENTS.md: main.dart is bootstrap only, ADR-004).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';

import 'data/client/envoy_api.dart';
import 'data/client/providers.dart';
import 'data/client/session_store.dart';
import 'data/connectivity.dart';
import 'l10n/app_strings.dart';
import 'routing/app_routes.dart';
import 'theme/envoy_theme.dart';

class EnvoyApp extends StatefulWidget {
  const EnvoyApp({
    super.key,
    this.initialRoute,
    this.api,
    this.tokenProvider,
    this.connectivity,
    this.sessionStore,
  });

  /// Entry route; defaults to the sign-in gate. Injectable so widget
  /// tests can render a single shell at its declared route.
  final String? initialRoute;

  /// Overrides for tests/previews; production uses the providers'
  /// defaults (Dio client, secure-backed session, real Firebase
  /// Auth token provider per ADR-005).
  final EnvoyApi? api;
  final ProviderAccessTokenProvider? tokenProvider;
  final ConnectivityChecker? connectivity;
  final SessionStore? sessionStore;

  @override
  State<EnvoyApp> createState() => _EnvoyAppState();
}

class _EnvoyAppState extends State<EnvoyApp> {
  late final GoRouter _router;
  late final List<Override> _overrides;

  @override
  void initState() {
    super.initState();
    _router = AppRoutes.createRouter(
      initialLocation: widget.initialRoute ?? AppRoutes.signIn,
    );
    _overrides = [
      if (widget.api != null) apiProvider.overrideWithValue(widget.api!),
      if (widget.tokenProvider != null)
        tokenProviderProvider.overrideWithValue(widget.tokenProvider!),
      if (widget.connectivity != null)
        connectivityProvider.overrideWithValue(widget.connectivity!),
      if (widget.sessionStore != null)
        sessionStoreProvider.overrideWithValue(widget.sessionStore!),
    ];
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: _overrides,
      child: MaterialApp.router(
        title: AppStrings.appTitle,
        debugShowCheckedModeBanner: false,
        theme: EnvoyTheme.light(),
        darkTheme: EnvoyTheme.dark(),
        themeMode: ThemeMode.system,
        routerConfig: _router,
      ),
    );
  }
}
