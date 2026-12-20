// Route-shell coverage for issue #5: all nine routes declared in
// docs/Envoy/screens.md render their screen title, fit the
// narrowest mobile target without overflow, and the shell's
// primary navigation (sign-in -> sessions -> session detail)
// is tappable end to end.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';

import '../support/fake_envoy_api.dart';

/// Route -> screen title expected in the AppBar.
const _routes = <String, String>{
  // Screen 01 carries no AppBar title (Stitch 01 header instead);
  // its sign-in card heading is the rendered marker.
  AppRoutes.signIn: AppStrings.signInCardTitle,
  AppRoutes.sessions: AppStrings.sessionsTitle,
  '/sessions/goal-1': AppStrings.sessionTitle,
  AppRoutes.friends: AppStrings.friendsTitle,
  '/threads/goal-1': AppStrings.threadTitle,
  AppRoutes.agentControls: AppStrings.agentControlsTitle,
  AppRoutes.memory: AppStrings.memoryTitle,
  AppRoutes.approvals: AppStrings.approvalsTitle,
  AppRoutes.actionLog: AppStrings.actionLogTitle,
};

/// Seeded fake api so every route renders its real (empty) states
/// instead of transport errors (#46: screens 02/03/06/07/08 are
/// wired; the goal-1 detail route needs a session row).
FakeEnvoyApi _seededApi() {
  final api = FakeEnvoyApi();
  api.ownerSessions = [FakeEnvoyApi.ownerSession(id: 'goal-1')];
  api.sessionMessages['goal-1'] = [];
  return api;
}

Widget _app(String route) => EnvoyApp(
  initialRoute: route,
  api: _seededApi(),
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  sessionStore: memorySessionStore(),
);

/// Load the embedded brand fonts so narrow-target layout asserts
/// measure real glyph widths (Ahem overstates width; gate #27).
Future<void> _loadRealFonts() async {
  for (final entry in const {
    'assets/fonts/ClashDisplay-SemiBold.ttf': 'Clash Display',
    'assets/fonts/ClashDisplay-Bold.ttf': 'Clash Display',
    'assets/fonts/Satoshi-Regular.ttf': 'Satoshi',
    'assets/fonts/Satoshi-Medium.ttf': 'Satoshi',
    'assets/fonts/Satoshi-Bold.ttf': 'Satoshi',
  }.entries) {
    final loader = FontLoader(entry.value)..addFont(rootBundle.load(entry.key));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadRealFonts);
  for (final entry in _routes.entries) {
    testWidgets('${entry.key} renders its shell', (tester) async {
      await tester.pumpWidget(_app(entry.key));
      await tester.pumpAndSettle();

      expect(find.text(entry.value), findsWidgets, reason: entry.key);
      expect(tester.takeException(), isNull, reason: entry.key);
    });

    testWidgets('${entry.key} fits the narrowest target (320px)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_app(entry.key));
      await tester.pumpAndSettle();

      expect(find.text(entry.value), findsWidgets, reason: entry.key);
      expect(tester.takeException(), isNull, reason: entry.key);
    });
  }

  testWidgets('sessions New session opens the session detail shell', (
    tester,
  ) async {
    await tester.pumpWidget(_app(AppRoutes.sessions));
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.newSessionAction));
    await tester.pumpAndSettle();

    // A fresh session is created (C-018) and opened at its detail.
    expect(find.text(AppStrings.sessionTitle), findsWidgets);
    expect(find.text(AppStrings.sessionEmptyHeading), findsOneWidget);
  });

  testWidgets('unknown routes fall back to the sign-in gate', (tester) async {
    await tester.pumpWidget(_app('/nope'));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.signInHeading), findsOneWidget);
  });
}
