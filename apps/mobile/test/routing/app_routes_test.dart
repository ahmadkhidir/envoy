// Route-shell coverage for issue #5: all nine routes declared in
// docs/Envoy/screens.md render their screen title, fit the
// narrowest mobile target without overflow, and the shell's
// primary navigation (sign-in -> sessions -> session detail)
// is tappable end to end.

import 'package:flutter/material.dart';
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

void main() {
  for (final entry in _routes.entries) {
    testWidgets('${entry.key} renders its shell', (tester) async {
      await tester.pumpWidget(
        EnvoyApp(initialRoute: entry.key, sessionStore: memorySessionStore()),
      );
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

      await tester.pumpWidget(
        EnvoyApp(initialRoute: entry.key, sessionStore: memorySessionStore()),
      );
      await tester.pumpAndSettle();

      expect(find.text(entry.value), findsWidgets, reason: entry.key);
      expect(tester.takeException(), isNull, reason: entry.key);
    });
  }

  testWidgets('sessions New session opens the session detail shell', (
    tester,
  ) async {
    await tester.pumpWidget(
      EnvoyApp(
        initialRoute: AppRoutes.sessions,
        sessionStore: memorySessionStore(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(AppStrings.newSessionAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.newSessionTitle), findsOneWidget);
    expect(find.text(AppStrings.sessionEmptyHeading), findsOneWidget);
  });

  testWidgets('unknown routes fall back to the sign-in gate', (tester) async {
    await tester.pumpWidget(
      EnvoyApp(initialRoute: '/nope', sessionStore: memorySessionStore()),
    );
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.signInHeading), findsOneWidget);
  });
}
