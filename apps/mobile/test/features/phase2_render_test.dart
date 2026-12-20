// Phase 2 rendered-state matrix (issue #46): screens 02, 03, 06,
// 07, 08 in their empty/populated states at the 390px and 320px
// targets in light and dark, judged against each screen
// document's Visual Focus and the Stitch composition. Like the
// Phase 1 gate (#27), these assert state presence and absence of
// layout exceptions; appearance is verified by rendering and
// viewing the screenshot set (phase2_screenshots_test.dart),
// never by golden assertions alone.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';

import '../support/fake_envoy_api.dart';

void _setSurface(WidgetTester tester, double width, Brightness brightness) {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
  });
}

FakeEnvoyApi _populatedApi() {
  final api = FakeEnvoyApi()
    ..ownerSessions = [FakeEnvoyApi.ownerSession(id: 'session-a')]
    ..memories = [FakeEnvoyApi.memory(id: 'mem-1', label: 'Picnic day')]
    ..approvals = [FakeEnvoyApi.approval(id: 'appr-1')];
  api.sessionMessages['session-a'] = [
    FakeEnvoyApi.sessionMessage(
      id: 'm1',
      sessionId: 'session-a',
      senderKind: 'personalAgent',
      body: 'I can help with the picnic.',
      createdAt: DateTime.utc(2026, 12, 20, 10, 1),
    ),
  ];
  return api;
}

Widget _app(FakeEnvoyApi api, String route) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  tokenProvider: FakeProviderAccessTokenProvider(),
  initialRoute: route,
  sessionStore: memorySessionStore(),
);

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

  final cases = <(String, String, String)>[
    (AppRoutes.sessions, 'populated', AppStrings.sessionActive),
    ('/sessions/session-a', 'populated', 'I can help with the picnic.'),
    (AppRoutes.agentControls, 'empty', AppStrings.policyRulesHeading),
    (AppRoutes.memory, 'populated', 'Picnic day'),
    (AppRoutes.approvals, 'populated', 'Book the venue'),
  ];

  for (final (route, kind, marker) in cases) {
    for (final width in [390.0, 320.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        testWidgets('$route $kind ${width.toInt()}px ${brightness.name}', (
          tester,
        ) async {
          _setSurface(tester, width, brightness);
          await tester.pumpWidget(_app(_populatedApi(), route));
          await tester.pumpAndSettle();

          expect(find.textContaining(marker), findsWidgets, reason: route);
          expect(tester.takeException(), isNull, reason: route);
        });
      }
    }
  }

  for (final (route, marker) in [
    (AppRoutes.sessions, AppStrings.sessionsEmptyHeading),
    (AppRoutes.memory, AppStrings.memoryEmptyHeading),
    (AppRoutes.approvals, AppStrings.approvalsEmptyHeading),
  ]) {
    for (final width in [390.0, 320.0]) {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        testWidgets('$route empty ${width.toInt()}px ${brightness.name}', (
          tester,
        ) async {
          _setSurface(tester, width, brightness);
          await tester.pumpWidget(_app(FakeEnvoyApi(), route));
          await tester.pumpAndSettle();

          expect(find.text(marker), findsOneWidget, reason: route);
          expect(tester.takeException(), isNull, reason: route);
        });
      }
    }
  }
}
